# R1 — progress

Where each part stands, newest first.

## Status at a glance

| Part | What | State |
|------|------|-------|
| **cat — phase 1** | slow blink, nap/wake clock, tap, hunt + pounce, habituation | ✅ built — trial it in a real work session |
| **cat — phase 2** | focus timer, purr, nap spot, opt-in reminders | 🔜 next |
| **app** (phone) | Godot app: 3D cat in a room, phase-1 reflexes, settings button, opt-in camera + mic level to `/senses` | ✅ v0.2.0 built; needs a handset trial |
| **server** (orchestrator) | `/chat` brain proxy, `/health`, `/senses` echo, browser face at `/`, `/r1.apk` redirects to the latest GitHub release | ✅ chat works |
| **senses transport** | `/senses` WebSocket + latency clock | 🚧 echo works with real phone frames; orchestrator still only echoes |
| **saliency map** | motion → sound → face, with habituation + novelty | 🔜 next |
| **firmware** (ESP32) | body / motors | 🪨 still a blank stub |

---

## 2026-12-02: senses to the orchestrator, settings button, smoother motion (v0.2.0)

Started on phase 3's senses ahead of phase 2, at the user's call. The app can now share the camera and the mic's sound level with the orchestrator's `/senses` echo. It is off by default. It asks for the camera and microphone only when sharing is turned on, sends 320 px JPEGs about 3 times a second with one frame in flight, and shows the exact frame it sends. The mic contributes only its level in dBFS, never audio. Going to the background releases both.

Feedback from the first handset install: the cat looked choppy, and there was no way to find updates.

- **Choppy motion:** the dynamic 30 fps cap while the cat rested is gone. A sleep-based 30 fps cap judders on 60, 90 and 120 Hz screens. The app now runs at the display rate, capped at 60.
- **No way to find updates:** a small round button now sits top right and opens the panel (the long press still works). The panel is now two columns, R1 and Senses, sliding in from the button's edge on a critically damped spring.

Verified on the emulator against the orchestrator on this laptop:
- Grant path: camera dialog, mic dialog, then live, at about 5 to 90 ms round trip.
- Denial path: sharing turns off, the panel explains how to allow it, and the camera stays closed.
- Lifecycle: the camera is released in the background and reopened on return.

Still to check on a real phone: frame pacing (the emulator renders in software at about 12 fps with or without sharing), the front camera's orientation in the preview, the mic level with real sound (the emulator mic is silent), and heat and battery while sharing.

---

## 2026-12-02: releases and in-app updates

The app is versioned (`0.1.0`, versionCode 100) and release builds are signed with a dedicated R1 key, so newer releases install over older ones. A long press opens a small panel: version, **Check for updates** (manual only; reads this public repo's latest GitHub release and opens its APK in the browser), and the debug clocks. `app/release.sh X.Y.Z` runs the tests and builds the signed APK; `r1-github` publishes it as a GitHub release.

Verified on the emulator: the release build installs, the panel opens on a long press, the live check reaches GitHub (currently "no releases yet"), and 0.1.1 installed over 0.1.0 in place.

---

## 2026-12-02: first Godot cat (v0.1)

`app/` is now a Godot 4.7 project. A full-body tabby (stand-in rig built from primitives, look from concept B) sits in a simple warm room in landscape. Phase 1 is ported: blinks, glances, spontaneous slow blinks, the nap clock (settled loaf at 3 min, dozing at 8), taps with habituation, a second tap that brings it up to the screen, one tap that quiets any walk or hunt, and the drag-a-dot hunt with crouch, wiggle, pounce and boredom after 3. No sound, no permissions. Resting drops the frame cap to 30 fps.

Verified: 43 headless brain checks pass; pose stills and a 30 s motion capture look right at 1600×720; the debug APK installs and runs on the Android emulator, where taps, quiet and a pounce were exercised. **Not yet tried on a real phone**: frame pacing, heat and battery are unmeasured.

---

## 2026-12-02: the app moves to Godot; old clients cleared

The phone app becomes one Godot project for Android and iOS: a full-body 3D cat (look: concept B, soft and curious) in a simple room, plus the app screens. Camera, sensors and private voice come in through native plugins. Python stays the nervous system. The Capacitor shell, the React Native host (`app/rn`) and the Flutter face (`app/cat_face`) are removed, along with the old Capacitor APK in `server/static/r1.apk`. Their source is archived in the git-ignored `.reference/app-pre-godot/`. The browser face stays as a desktop test surface for phase 1.

---

## 2026-12-02: R1 becomes a cat; phase 1 built

Direction settled: R1 is a **low-distraction digital desk cat**. The behavior design and the four phases are in [phases.md](phases.md).

**Phase 1 (phone-only character), built in `server/static/index.html`:** cat eyes with slit pupils; idle blinks, glances and spontaneous slow blinks; a nap clock (awake → settled at 3 min → dozing at 8 min); tap reactions that habituate; a stir-then-wake flow from naps; and a drag-a-dot hunt (track → crouch/wiggle → pounce → bored after 3). One tap quiets a hunt. Conversation moods override the cat. The verbs are exposed as `window.cat.*` so the orchestrator can drive them in phase 3. `?fast=20` speeds up the idle clocks for testing.

Verified headless: every state transition fires, with no console errors. **Not yet tried on the phone or in a real work session.** That trial decides what phase 2 keeps.

---

## 2026-10-27 — step 1: prove the senses transport, clock the latency

The first real move toward the tiered senses design: get frames flowing phone → orchestrator over a WebSocket and measure the actual round-trip on my LAN, *before* I write a single line of CV. Prove the pipe, then stack perception on it.

**My side (orchestrator) — in progress:** a `/senses` WebSocket route in `server/main.py` that accepts the connection and echoes every message straight back. Zero processing — it just proves the pipe and lets the phone time the round trip. Run with `--host 0.0.0.0` so the phone on the LAN can reach it.

**Phone side — done:** a 📡 probe button and an RTT HUD (last / avg / p95). It streams frame-sized payloads at 5 fps with strict backpressure — one frame in flight, always the latest, never a backlog. For step 1 it sends a synthetic ~18 KB payload so I can measure latency from a browser tab without a camera permission or an APK rebuild.

**The contract both sides build to:**
```
/senses  (WebSocket)
  phone → server :  {"t": <client ms>, "seq": <n>, "frame": "<payload>"}
  server → phone :  the same message, echoed verbatim
  phone          :  RTT = now − t   (one frame in flight at a time)
```

**Next, once the number looks good:** swap the synthetic payload for real camera frames, then start the saliency map — motion first. why: prove the transport + measure latency before stacking CV on top.

---

## Before that — what was already standing

- **The orchestrator talks to the brain.** `server/main.py` proxies `/chat` to my own Qwen over an Ollama-style `/api/generate`, with replies capped short on purpose. `/health` for a liveness check; `/` serves the app and `/r1.apk` serves the installable so the phone can grab it straight off the LAN.
- **The phone has a face.** `server/static/index.html`: animated eyes that blink, think, talk and listen; on-device speech-to-text and text-to-speech; the front camera; a hands-free conversation loop that stays quiet while R1 thinks so it never hears itself; and a settings panel to point the app at whatever orchestrator URL I'm running. The Capacitor shell that built it was replaced by the Godot app in v0.1.0.
- **The ESP32 firmware is initialized but empty** — a PlatformIO project with the default Arduino stub. The body comes after the senses.
- **`.reference/`** is the earlier CLI-shaped design (host-side STT/TTS/skills/awareness/scheduler) from before the pivot to "the phone *is* the body." Kept as reference, not the live path.
