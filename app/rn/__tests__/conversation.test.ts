/**
 * The interruption cases from docs/research/behavior-architecture.md §4, run
 * against the real controller with fake face/voice/chat.
 */
import { Conversation, MAX_SILENT_LISTENS, sentences } from '../src/conversation';
import type { ListenResult, Mood } from '../src/native';

type Deferred<T> = { promise: Promise<T>; resolve(v: T): void; reject(e: unknown): void };
function deferred<T>(): Deferred<T> {
  let resolve!: (v: T) => void, reject!: (e: unknown) => void;
  const promise = new Promise<T>((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}
const flush = () => new Promise<void>(r => setImmediate(() => r()));
const err = (code: string) => Object.assign(new Error(code), { code });

function rig() {
  const moods: Array<[Mood, number]> = [];
  const captions: string[] = [];
  const spoken: string[] = [];
  const chats: Array<{ id: string; prompt: string; d: Deferred<string> }> = [];
  const listens: Array<Deferred<ListenResult>> = [];
  const cancelled: string[] = [];
  const calls = { stopListening: 0, stopSpeaking: 0, setup: 0 };
  let mic = false;
  const c = new Conversation(
    { setMood: (m, t) => moods.push([m, t]) },
    {
      listen: () => { const d = deferred<ListenResult>(); listens.push(d); return d.promise; },
      stopListening: () => {
        calls.stopListening++;
        listens.forEach(l => l.resolve({ text: '', reason: 'cancelled' }));
      },
      speak: async s => { spoken.push(s); return 'done'; },
      stopSpeaking: () => { calls.stopSpeaking++; },
    },
    {
      send: (id, prompt) => { const d = deferred<string>(); chats.push({ id, prompt, d }); return d.promise; },
      cancel: id => cancelled.push(id),
    },
    { caption: t => captions.push(t), micOn: on => { mic = on; }, needsSetup: () => { calls.setup++; } },
    async () => {},
  );
  return { c, moods, captions, spoken, chats, listens, cancelled, calls, mic: () => mic };
}

test('sentences split on end punctuation and drop emoji', () => {
  expect(sentences('Hi there! I am R1. 🐈 Nice')).toEqual(['Hi there!', 'I am R1.', 'Nice']);
  expect(sentences('')).toEqual([]);
});

test('a typed turn thinks, then talks the reply, then clears the mood', async () => {
  const r = rig();
  const done = r.c.say('hello');
  expect(r.moods.at(-1)?.[0]).toBe('thinking');
  r.chats[0].d.resolve('Hello. Nice to see you.');
  await done;
  expect(r.spoken).toEqual(['Hello.', 'Nice to see you.']);
  expect(r.moods.map(m => m[0])).toEqual(['thinking', 'talking', '']);
  expect(r.captions.at(-1)).toBe('Hello. Nice to see you.');
});

test('quiet during a pending reply: the late reply never moves the face or speaks', async () => {
  const r = rig();
  const done = r.c.say('hello');
  r.c.quiet('tap');
  expect(r.cancelled).toEqual([r.chats[0].id]);
  const before = r.moods.length;
  r.chats[0].d.resolve('Too late.');
  await done;
  expect(r.spoken).toEqual([]);
  expect(r.moods.length).toBe(before);       // nothing after the quiet
  expect(r.moods.at(-1)?.[0]).toBe('');
});

test('quiet while talking: the next sentence stays silent', async () => {
  const r = rig();
  let release!: () => void;
  const c = r.c as unknown as { voice: { speak(s: string): Promise<string> } };
  const gate = new Promise<void>(res => { release = res; });
  c.voice.speak = async s => { r.spoken.push(s); await gate; return 'stopped'; };
  const done = r.c.say('tell me two things');
  r.chats[0].d.resolve('First thing. Second thing.');
  await flush();
  expect(r.spoken).toEqual(['First thing.']);
  r.c.quiet('tap');
  release();
  await done;
  expect(r.spoken).toEqual(['First thing.']);
  expect(r.calls.stopSpeaking).toBeGreaterThan(0);
});

test('a new turn supersedes the old one; the old reply is dropped', async () => {
  const r = rig();
  const first = r.c.say('one');
  const second = r.c.say('two');
  expect(r.cancelled).toContain(r.chats[0].id);
  r.chats[1].d.resolve('Two.');
  r.chats[0].d.resolve('One.');
  await Promise.all([first, second]);
  expect(r.spoken).toEqual(['Two.']);
});

test('hands-free: quiet closes the mic and nothing reopens it', async () => {
  const r = rig();
  r.c.startHandsFree();
  expect(r.mic()).toBe(true);
  expect(r.moods.at(-1)?.[0]).toBe('listening');
  r.listens[0].resolve({ text: 'hi', reason: 'heard' });
  await flush();
  r.c.quiet('tap');
  r.chats[0].d.resolve('Hello.');
  await flush(); await flush();
  expect(r.mic()).toBe(false);
  expect(r.listens.length).toBe(1);           // never listened again
  expect(r.spoken).toEqual([]);
});

test('hands-free gives up after repeated silence', async () => {
  const r = rig();
  r.c.startHandsFree();
  for (let i = 0; i < MAX_SILENT_LISTENS; i++) {
    await flush();
    r.listens[i].resolve({ text: '', reason: 'silence' });
  }
  await flush(); await flush();
  expect(r.listens.length).toBe(MAX_SILENT_LISTENS);
  expect(r.mic()).toBe(false);
  expect(r.c.listening).toBe(false);
});

test('mic permission revoked mid-loop stops hands-free with a message', async () => {
  const r = rig();
  r.c.startHandsFree();
  r.listens[0].reject(err('perm'));
  await flush();
  expect(r.c.listening).toBe(false);
  expect(r.captions.at(-1)).toMatch(/permission/);
});

test('no offline voice: captions only, no further speak attempts', async () => {
  const r = rig();
  const c = r.c as unknown as { voice: { speak(s: string): Promise<string> } };
  let attempts = 0;
  c.voice.speak = async () => { attempts++; throw err('no-voice'); };
  const done = r.c.say('hi');
  r.chats[0].d.resolve('One. Two.');
  await done;
  expect(attempts).toBe(1);
  expect(r.c.canSpeak).toBe(false);
  expect(r.captions).toContain('One. Two.');
});

test('unreachable orchestrator degrades to a caption; untrusted one asks for setup', async () => {
  const r = rig();
  const a = r.c.say('hi');
  r.chats[0].d.reject(err('unreachable'));
  await a;
  expect(r.captions.at(-1)).toMatch(/can't reach/);
  expect(r.moods.at(-1)?.[0]).toBe('');
  const b = r.c.say('hi again');
  r.chats[1].d.reject(err('untrusted'));
  await b;
  expect(r.calls.setup).toBe(1);
});
