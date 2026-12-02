/**
 * R1's conversation loop: only ever started by the user (🎤 or typing), and
 * stoppable by one tap on the face.
 *
 * Two counters make interruption airtight:
 *   turn    — every listen and every prompt→reply exchange gets a new number.
 *             Work from an older turn may not move the face, change the caption,
 *             speak, or reopen the mic. Quieting bumps it, so a late reply is dropped.
 *   session — one hands-free stretch. Quieting bumps it, so the loop never
 *             reopens the mic after the user has withdrawn attention.
 *
 * Platform pieces are injected so this runs unchanged under Jest.
 */
import type { ListenResult, Mood } from './native';
import { chatError, IDLE_HINT, listenError } from './messages';

export interface FacePort {
  setMood(mood: Mood, turn: number): void;
}
export interface VoicePort {
  listen(): Promise<ListenResult>;
  stopListening(): void;
  speak(text: string): Promise<string>;
  stopSpeaking(): void;
}
export interface ChatPort {
  send(requestId: string, prompt: string): Promise<string>;
  cancel(requestId: string): void;
}
export interface UiPort {
  caption(text: string): void;
  micOn(on: boolean): void;
  needsSetup?(): void;
}

export type QuietReason = 'tap' | 'mic' | 'background' | 'settings';

/** Silent listens in a row before hands-free gives up and closes the mic. */
export const MAX_SILENT_LISTENS = 3;

export function sentences(text: string): string[] {
  const clean = text.replace(/\p{Extended_Pictographic}/gu, '').trim();
  return (clean.match(/[^.!?\n]+[.!?\n]*/g) || []).map(s => s.trim()).filter(Boolean);
}

export class Conversation {
  private turn = 0;
  private session = 0;
  private handsFree = false;
  private request: string | null = null;
  /** false once the phone turns out to have no offline voice: captions only. */
  canSpeak = true;

  constructor(
    private face: FacePort,
    private voice: VoicePort,
    private chat: ChatPort,
    private ui: UiPort,
    private wait: (ms: number) => Promise<void> = ms => new Promise(r => setTimeout(r, ms)),
  ) {}

  get listening(): boolean {
    return this.handsFree;
  }

  get currentTurn(): number {
    return this.turn;
  }

  /** A typed message. Pauses hands-free for this turn, then resumes it. */
  async say(text: string): Promise<void> {
    const prompt = text.trim();
    if (!prompt) return;
    const resume = this.handsFree;
    if (resume) this.pauseHandsFree();
    const finished = await this.exchange(prompt);
    if (resume && finished) this.startHandsFree();
  }

  /** Hands-free: listen → reply → listen … until quieted or silence. Caller checks permission first. */
  startHandsFree(): void {
    if (this.handsFree) return;
    this.handsFree = true;
    const s = ++this.session;
    this.ui.micOn(true);
    void this.loop(s);
  }

  /**
   * Stop everything, right now: mic, voice, pending reply, face mood. Used for
   * a tap on the face, the mic button, the app going to the background, or settings.
   */
  quiet(reason: QuietReason): void {
    const t = ++this.turn;
    this.session++;
    this.handsFree = false;
    if (this.request) this.chat.cancel(this.request);
    this.request = null;
    this.voice.stopListening();
    this.voice.stopSpeaking();
    this.face.setMood('', t);
    this.ui.micOn(false);
    this.ui.caption(reason === 'tap' || reason === 'background' ? '' : IDLE_HINT);
  }

  // ------------------------------------------------------------------ internals
  private pauseHandsFree(): void {
    this.handsFree = false;
    this.session++;
    this.voice.stopListening();
    this.ui.micOn(false);
  }

  private stopHandsFree(message: string): void {
    const t = ++this.turn;
    this.pauseHandsFree();
    this.face.setMood('', t);
    this.ui.caption(message);
  }

  private async loop(s: number): Promise<void> {
    let silent = 0;
    while (this.handsFree && s === this.session) {
      const t = ++this.turn;
      this.face.setMood('listening', t);
      this.ui.caption('listening…');
      let heard: ListenResult;
      try {
        heard = await this.voice.listen();
      } catch (e) {
        if (s === this.session) this.stopHandsFree(listenError(codeOf(e)));
        return;
      }
      if (s !== this.session) return;
      if (heard.reason === 'heard' && heard.text) {
        silent = 0;
        const finished = await this.exchange(heard.text);
        if (!finished || s !== this.session) return;
        await this.wait(300); // let the speaker's tail die away before the mic reopens
      } else if (heard.reason === 'silence') {
        if (++silent >= MAX_SILENT_LISTENS) {
          this.stopHandsFree("I'll stop listening now. Tap 🎤 to talk again");
          return;
        }
      } else {
        return; // cancelled from elsewhere
      }
    }
  }

  /** One prompt → reply. Returns true if it ran to the end without being superseded. */
  private async exchange(prompt: string): Promise<boolean> {
    const t = ++this.turn;
    if (this.request) this.chat.cancel(this.request);
    this.voice.stopSpeaking(); // an older turn's voice must not talk over this one
    const id = `turn-${t}`;
    this.request = id;
    this.face.setMood('thinking', t);
    this.ui.caption('…');

    let reply: string;
    try {
      reply = await this.chat.send(id, prompt);
    } catch (e) {
      if (t !== this.turn) return false;
      this.request = null;
      const code = codeOf(e);
      this.face.setMood('', t);
      this.ui.caption('⚠️ ' + chatError(code));
      if (code === 'not-set' || code === 'untrusted') this.ui.needsSetup?.();
      return code !== 'cancelled' && code !== 'not-set' && code !== 'untrusted';
    }
    if (t !== this.turn) return false; // quieted or superseded while waiting: drop it
    this.request = null;

    this.face.setMood('talking', t);
    this.ui.caption(reply || '…');
    if (this.canSpeak) {
      for (const sentence of sentences(reply)) {
        if (t !== this.turn) return false;
        try {
          await this.voice.speak(sentence);
        } catch (e) {
          if (codeOf(e) === 'no-voice') this.canSpeak = false; // captions only from now on
          break;
        }
      }
    }
    if (t !== this.turn) return false;
    this.face.setMood('', t);
    return true;
  }
}

function codeOf(e: unknown): string {
  const c = (e as { code?: unknown } | null)?.code;
  return typeof c === 'string' ? c : 'error';
}
