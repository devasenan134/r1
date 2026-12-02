# R1

R1 is a low-distraction digital desk cat. It is not an assistant that talks at you. It is a recognizable pet that sits near you, dozes through quiet stretches, and has a few small moments of give-and-take. Behavior is designed first; the technology follows it.

**Status:** Phase 1 (the character) is built in the phone app (v0.1.0) and the browser face. It has been checked headless and on an emulator. It has not yet been tried on a real phone or in a real work session. See [docs/progress.md](docs/progress.md).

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
| 1. The character | blinks, naps, taps, drag-a-dot hunt | built in the Godot app (v0.1.0); needs a phone trial |
| 2. Shared routines | focus timer, purr, nap spot, opt-in reminders | next |
| 3. Presence | `/senses` WebSocket on the orchestrator, then low-res camera cues | `/senses` echo in place; cues not started |
| 4. The body | physical gestures on an ESP32 | not started (firmware is a blank stub) |

Full details are in [docs/phases.md](docs/phases.md).

## Layout

```
app/        the phone app: Godot 4.7 project (cat, settings, update check, release.sh)
server/     the orchestrator (Python, FastAPI): browser face, /chat, /senses, /health, /r1.apk
firmware/   the ESP32 body (PlatformIO), still a stub
docs/       the plan and the progress log
scripts/    dev tooling (face_shot.py renders the browser face in each state headlessly)
```

The phone app's own docs are in [app/README.md](app/README.md).

R1 has a dumb body and a private brain. The phone captures and displays; the orchestrator decides. The brain is any Ollama-compatible `/api/generate` endpoint you run yourself.

## Run the orchestrator

Requires [uv](https://docs.astral.sh/uv/) and the Python version in `server/.python-version`. Configure it with environment variables, for example in `server/.env`:

| Variable | Purpose |
|---|---|
| `BRAIN_URL` | base URL of the Ollama-compatible server |
| `BRAIN_KEY` | bearer token sent to the brain |
| `BRAIN_MODEL` | model name to request |
| `APP_TOKEN` | optional: token the browser face sends as a bearer token |

```sh
cd server
uv run uvicorn main:app --host 0.0.0.0 --port 8000
curl -s localhost:8000/health
```

Open `http://<laptop>:8000/` to try the browser face. The phone app's Settings panel points at the same orchestrator URL.

## Build and release the phone app

The phone app is `app/`, a Godot 4.7 project. Its own README covers the editor, the tests and the debug build. Release builds go through `app/release.sh`:

```sh
app/release.sh 0.2.0                 # runs the tests, then a signed build/r1-0.2.0.apk in app/
gh release create v0.2.0 app/build/r1-0.2.0.apk --title "R1 0.2.0" --notes "..."
```

Requirements for a release build: the Godot 4.7 CLI on `PATH`, the release keystore at `~/.android/r1-release.keystore`, and its password in the macOS Keychain (service `r1-android-release`, account `r1`). Back up the keystore; without it, phones cannot update in place.

The phone app's **Check for updates** reads the latest GitHub release of this repo and opens its APK.

To install the APK on a phone on the same LAN, open `http://<laptop>:8000/r1.apk` on the phone. The orchestrator redirects it to the latest GitHub release APK.

## Headless face checks

```sh
uv run --with playwright python scripts/face_shot.py <name> [state ...]
```

States: `awake hunting crouch settled dozing thinking talking listening`. Screenshots go to `.shots/`, which is not tracked.

## License

Apache License 2.0. See [LICENSE](LICENSE).
