# R1 app (Godot)

The phone app for R1: a full-body 3D cat in a small room, built in Godot 4.7
(Compatibility renderer) for Android now, iOS later. Behaviour follows phase 1
in [docs/phases.md](../docs/phases.md).

## Layout

| Path | What |
|------|------|
| `scenes/main.tscn` | room, camera, light, hunt dot, debug HUD |
| `scenes/cat.tscn` | the cat: brain + body |
| `scripts/cat.gd` | brain: nap clock, taps + habituation, approach, hunt/pounce, quiet |
| `scripts/cat_body.gd` | body: stand-in rig built from primitives, eased poses, blinks |
| `scripts/main.gd` | touch input, dot, fps cap |
| `scripts/settings_panel.gd` | long-press panel: version, update check, debug clocks |
| `scripts/updater.gd` | manual check of GitHub releases |
| `release.sh` | versioned, signed release build |
| `shaders/fur.gdshader` | tabby stripes + cream underside, no textures |
| `tests/test_cat.gd` | headless checks of the phase-1 rules |
| `tools/capture.gd` | pose stills and a scripted demo for recordings (not in the APK) |

The body is a stand-in. A Blender model with a skeleton can replace
`cat_body.gd` later behind the same pose fields (`sit`, `loaf`, `crouch`,
`lid`, `pupil`, `look`, ...), without touching the brain.

## Using it

- **Tap:** look and squint. A second tap within 6 s: it walks up to the screen.
  A 3rd tap in the window gets no reaction.
- **Tap while it walks, hunts or pounces:** it stops and sits (quiet, 30 s).
- **Drag:** a dot on the floor. Hold still: crouch, wiggle, pounce.
- **The round button, top right** (or a long press of 1.5 s): the settings
  panel: version, **Check for updates**, fast clocks with a state overlay
  (settles at 3 min, dozes at 8 min of real time otherwise), and **Senses**.
- **Senses:** enter the laptop address the orchestrator prints (the emulator
  uses `10.0.2.2:8000`), then turn on "Share camera and mic with the laptop".
  Android asks for the camera, then the microphone. While sharing, a small
  green dot sits on the button and the panel shows the exact frame sent and the
  round trip. Only the sound *level* goes to the laptop, never audio. Leaving
  the app releases the camera and mic. If either permission is refused,
  sharing turns itself off and the panel says how to allow it.
- No sound. Internet is used only for "Check for updates" and for sharing.
  Camera and microphone are asked for only when you turn sharing on. It
  never speaks.

## Releases and updates

Versions are `X.Y.Z`, set in one place by `release.sh` (`application/config/version`
in `project.godot`); the Android versionCode is `X*10000 + Y*100 + Z`, so each
release installs over the last.

```sh
app/release.sh 0.2.0          # tests, then a signed build/r1-0.2.0.apk
gh release create v0.2.0 app/build/r1-0.2.0.apk --title "R1 0.2.0" --notes "..."   # r1-github
```

The app's **Check for updates** reads `releases/latest` of this public repo,
compares the tag with its own version, and opens the release's `.apk` in the
browser. Android installs it over the current app, keeping its state.

Signing: release builds use `~/.android/r1-release.keystore` (alias `r1`), with
the password in the macOS Keychain (service `r1-android-release`). Back it up:
without it, phones can't update in place and must uninstall first.

First install on a phone: download the APK from the GitHub release, allow your
browser to install unknown apps when asked, and uninstall any earlier R1 build
first (the old Capacitor/React Native builds use a different key).

## Commands

```sh
cd app
godot --headless --path . --import                         # import resources
godot --headless --path . -s res://tests/test_cat.gd        # brain tests (exit code = failures)
godot --headless --path . -s res://tests/test_updater.gd    # update-check tests
godot --path . -- --fast=20                                 # run on the desktop with the HUD
godot --path . --resolution 1600x720 -- --capture=/tmp/r1   # pose stills
godot --path . --resolution 1600x720 --write-movie /tmp/r1.avi --fixed-fps 30 -- --demo --debug
godot --headless --path . --export-debug "Android" build/r1-debug.apk
adb install -r build/r1-debug.apk
```

Export needs the Android export templates for 4.7.2 and, in Godot's editor
settings, the Android SDK path, JDK 17 path and a debug keystore.
