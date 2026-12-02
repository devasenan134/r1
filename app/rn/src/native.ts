/**
 * Typed doors into the native side (android/app/src/main/java/cc/craftingtable/r1).
 * The token never crosses this boundary in the native → JS direction.
 */
import { NativeEventEmitter, NativeModules, requireNativeComponent, ViewProps } from 'react-native';

export type Mood = '' | 'listening' | 'thinking' | 'talking';

export type ListenResult = { text: string; reason: 'heard' | 'silence' | 'cancelled' };
export type SttStatus = 'ok' | 'no-api' | 'no-service' | 'no-language' | 'downloadable' | 'pending' | 'unknown';
export type TtsStatus = 'ok' | 'none' | 'init-failed' | 'pending' | 'idle';
export type VoiceStatus = { stt: SttStatus; tts: TtsStatus; ttsVoice: string; sdk: number; micGranted: boolean };

export type Settings = {
  brain: string;
  hasToken: boolean;
  fast: number;
  legacy: '' | 'none' | 'imported';
  trusted: boolean;
  trustReason: string;
};

type FaceNative = {
  setMood(mood: Mood, turn: number): void;
  configure(fast: number): void;
  quiet(): void;
  slowBlink(): void;
};
type VoiceNative = {
  status(): Promise<VoiceStatus>;
  listen(): Promise<ListenResult>;
  stopListening(): void;
  speak(text: string): Promise<'done' | 'stopped' | 'error'>;
  stopSpeaking(): void;
  downloadSpeechModel(): Promise<boolean>;
};
type SettingsNative = {
  load(): Promise<Settings>;
  save(brain: string, token: string | null, fast: number): Promise<Settings>;
  setFast(fast: number): Promise<Settings>;
};
type NetNative = {
  chat(requestId: string, prompt: string): Promise<string>;
  health(requestId: string): Promise<boolean>;
  cancel(requestId: string): void;
};

const M = NativeModules as {
  R1Face: FaceNative;
  R1Voice: VoiceNative;
  R1Settings: SettingsNative;
  R1Net: NetNative;
};

export const Face = M.R1Face;
export const Voice = M.R1Voice;
export const SettingsStore = M.R1Settings;
export const Net = M.R1Net;

export type FaceEvent = { type: 'interrupt'; turn?: number } | { type: 'state'; state: string };

export function onFaceEvent(fn: (e: FaceEvent) => void): () => void {
  const sub = new NativeEventEmitter(NativeModules.R1Face).addListener('R1FaceEvent', fn as (e: unknown) => void);
  return () => sub.remove();
}

/** The cat itself: a Flutter view. Touches on it never reach JS directly. */
export const R1FaceView = requireNativeComponent<ViewProps>('R1FaceView');

/** Rejections from native promises carry a short `code`. */
export function codeOf(e: unknown): string {
  const c = (e as { code?: unknown } | null)?.code;
  return typeof c === 'string' ? c : 'error';
}
