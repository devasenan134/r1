/** What R1 shows (never says) when something is missing or refused. */
import type { SttStatus } from './native';

export const IDLE_HINT = 'tap 🎤 and talk to me';
export const SETUP_HINT = 'tap ⚙ to set your orchestrator URL';

export function chatError(code: string): string {
  switch (code) {
    case 'not-set':
      return SETUP_HINT;
    case 'untrusted':
      return 'R1 only talks to an orchestrator on your local network. Check ⚙';
    case 'unreachable':
      return "can't reach your orchestrator. Is the laptop awake and on this Wi-Fi?";
    case 'timeout':
      return 'the orchestrator took too long';
    case 'auth':
      return 'the orchestrator refused the app token. Check ⚙';
    case 'redirect':
      return 'the orchestrator tried to redirect R1 elsewhere, so R1 refused';
    case 'bad-reply':
      return "the orchestrator's reply didn't make sense";
    case 'http':
      return 'the orchestrator had a problem';
    default:
      return 'something went wrong talking to the orchestrator';
  }
}

/** Why the mic can't be used, or null if it can. */
export function sttBlocker(stt: SttStatus): string | null {
  switch (stt) {
    case 'ok':
    case 'unknown': // the service couldn't say; listening reports a missing model itself
      return null;
    case 'no-api':
      return 'private voice needs Android 12 or newer. You can type instead';
    case 'no-service':
      return 'this phone has no on-device speech recognizer. You can type instead';
    case 'downloadable':
      return "the on-device English speech model isn't installed. Get it in ⚙";
    case 'pending':
      return 'the on-device English speech model is still downloading';
    case 'no-language':
      return "this phone's on-device recognizer has no English. You can type instead";
    default:
      return 'private voice is unavailable. You can type instead';
  }
}

export function listenError(code: string): string {
  switch (code) {
    case 'perm':
      return '🎤 mic permission denied. You can type instead';
    case 'unavailable':
      return "on-device speech isn't available right now. You can type instead";
    case 'busy':
      return 'the speech recognizer is busy. Tap 🎤 to try again';
    default:
      return 'listening stopped. Tap 🎤 to try again';
  }
}
