# R1

R1 is a low-distraction digital desk cat. It is not an assistant that talks at you. It is a recognizable pet that sits near you, dozes through quiet stretches, and has a few small moments of give-and-take. Behavior is designed first; the technology follows it.

**Status:** Phase 1 (the character on the phone) is built and has been checked headless. It has not yet been tried on a phone or in a real work session. See [docs/progress.md](docs/progress.md).

## The character

- settles nearby and dozes during quiet stretches
- greets you with a slow blink when you come back after being away
- responds to a tap, and purrs when a finger rests on its face
- stalks and pounces on a dot you drag across the screen
- during a focus timer it sits with you, and stretches when the timer ends
- water and stretch reminders are opt-in, never on by default

The rules that win over any behavior:

1. Focus mode takes priority. Greetings and routine nudges wait until it is over.
2. Repeated cues get no repeated reaction. The third tap in a row fades into the background.
3. One tap quiets it, whatever it is doing.
4. A small, consistent set of expressions, so it reads as the same cat every time.
5. It never speaks on its own. Speech only happens in a conversation you start.

## Phases

Each phase is tried in a real work session before the next one starts.

| Phase | What | State |
|---|---|---|
| 1. The character on the phone | blinks, glances, nap clock, tap reactions, drag-a-dot hunt | built, needs a real-session trial |
| 2. Shared routines | focus timer, purr, nap spot, opt-in reminders | next |
| 3. Presence | a `/senses` WebSocket on the orchestrator, then low-res camera cues | not started |
| 4. The body | physical gestures on an ESP32 | not started (firmware is a blank stub) |

Full details are in [docs/phases.md](docs/phases.md).

## How it is built

R1 has a dumb body and a private brain. The body captures and displays; the orchestrator decides.

```
app/        the phone: a Capacitor (Android) shell around the face
app/rn/     a React Native host app with Android native modules (in progress)
server/     the orchestrator (Python, FastAPI): serves the face and APK, proxies chat to the brain
firmware/   the ESP32 body (PlatformIO), still a stub
docs/       the plan and progress
scripts/    dev tooling (face_shot.py renders the face in each state headlessly)
```

The brain is any Ollama-compatible `/api/generate` endpoint you run yourself. The orchestrator is configured with environment variables, which you can put in `server/.env`:

| Variable | Purpose |
|---|---|
| `BRAIN_URL` | base URL of the Ollama-compatible server |
| `BRAIN_KEY` | bearer token sent to the brain |
| `BRAIN_MODEL` | model name to request |
| `APP_TOKEN` | optional: token the face sends as a bearer token |

## Running the orchestrator

Requires [uv](https://docs.astral.sh/uv/) and the Python version in `server/.python-version`.

```sh
cd server
uv run uvicorn main:app --host 0.0.0.0 --port 8000
curl -s localhost:8000/health
```

Open `http://<your-laptop>:8000/` in a browser to try the face. On the phone, set the orchestrator URL (and token, if you use one) in the app's Settings panel.

Add `?fast=20` to the face's URL to run its idle clocks 20× faster and show the current state.

## Building the Android app

```sh
cd app
npx cap sync android
cd android
./gradlew assembleDebug
```

The debug APK is at `app/android/app/build/outputs/apk/debug/app-debug.apk`. The orchestrator serves `server/static/r1.apk` at `/r1.apk`, so the phone can install it over the LAN.

## Headless face checks

```sh
uv run --with playwright python scripts/face_shot.py <name> [state ...]
```

States: `awake hunting crouch settled dozing thinking talking listening`. Screenshots go to `.shots/`, which is not tracked.

## License

Apache License 2.0. See [LICENSE](LICENSE).
