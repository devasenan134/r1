# R1 — the cat, in phases

**R1 is a low-distraction digital cat that keeps me company at my desk.** Not an assistant that talks at me: a recognizable pet that sits near me, dozes through quiet stretches, and has a few small moments of give-and-take. Behavior is settled first; tech follows it. For the *why* of the body/brain split, see [architecture.md](architecture.md); for what's done, see [progress.md](progress.md).

## The character

Quiet companionship, small reciprocity:

- **settles nearby** and **dozes** during quiet stretches
- **greets me with a slow blink** when I come back after being away
- **responds to a tap**; **purrs** when a finger rests on its face
- **stalks and pounces** on a dot I drag across the screen (briefly)
- a small **care ritual**, such as choosing where it naps
- during a **focus timer** it's a cat sitting with me, and it **stretches** when the timer ends
- **water / stretch reminders** are **opt-in**, never on by default

## The rules (these win over any behavior)

1. **Focus mode takes priority.** Greetings and routine nudges wait until it's over.
2. **Repeated cues get no repeated reaction.** Habituation: the 3rd tap in a row, or constant motion, fades into the background.
3. **One tap quiets it.** Whatever it's doing, a tap settles it.
4. **Small, consistent expression set.** It should read as the same cat every time.
5. **It never speaks on its own.** Speech only happens in a conversation I start.

## Phases

Each phase gets tried in a **real work session** before the next one starts. That's how I find out which behaviors earn their place.

### Phase 1: the character on the phone ✅ built, needs a real-session trial
All on the phone face, no server needed.
- slit pupils that dilate when hunting; idle blinks, glances, and a spontaneous **slow blink**
- **nap clock:** awake → *settled* (half-lidded) after 3 min idle → *dozing* (eyes shut, breathing, zzz) after 8 min
- **tap:** awake → looks at the tap and squints; settled → greets with a slow blink; dozing → one eye cracks open toward you (a second tap within 5 s wakes it with a stretch, plus a slow blink after a nap of 20 min or more)
- **hunt:** drag a finger and a dot appears; the cat tracks it with wide pupils, crouches and wiggles when the dot stops, then pounces. After 3 pounces in a minute it gets bored and looks away (1 min cooldown). A hunt also ends on its own after 20 s or when the dot goes quiet. A tap during a hunt quiets it (30 s cooldown).
- conversations (listening/thinking/talking) override the cat; it resumes afterwards
- test fast with `?fast=20`, which runs the idle clocks 20× faster and shows the state

### Phase 2: shared routines
- **focus timer:** the cat sits with me (no greetings, no nudges, no hunts), then stretches at the end
- **purr:** finger resting on its face → content eyes + optional purr sound/haptic
- **nap spot:** a small care ritual; I choose where it naps
- **opt-in** water / stretch reminders, which respect focus mode

### Phase 3: presence (the orchestrator's senses)
- `/senses` WebSocket **echo** on the orchestrator, then measure Wi-Fi latency with synthetic ~18 KB frames (the phone side already exists: 📡)
- then **low-res camera cues** → "you came back" → the return greeting slow blink, driven from Python
- the orchestrator drives the same verbs the phone exposes (`cat.slowBlink()`, `cat.doze()`, `cat.wake()`, `cat.quiet()`)

### Phase 4: the body (ESP32)
- explore **physical gestures** (a head turn toward me, a stretch) once I know from phases 1–3 which ones are worth it
