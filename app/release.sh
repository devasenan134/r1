#!/usr/bin/env bash
# Build a signed release APK of R1 for one version: app/release.sh 0.2.0
#
# - Sets the version in project.godot (the app shows it and compares it with
#   GitHub's latest release) and the Android versionCode in export_presets.cfg.
#   versionCode = major*10000 + minor*100 + patch, so every release installs
#   over the previous one.
# - Runs both headless test suites; any failure stops the release.
# - Signs with the R1 release key: ~/.android/r1-release.keystore, password in
#   the macOS Keychain (service r1-android-release, account r1). Lose that key
#   and phones can't update in place: back it up.
# - Leaves build/r1-<version>.apk. Publishing it as a GitHub release is r1-github's job.
set -euo pipefail

VER="${1:-}"
if [[ ! "$VER" =~ ^([0-9]+)\.([0-9]{1,2})\.([0-9]{1,2})$ ]]; then
  echo "usage: app/release.sh X.Y.Z  (minor and patch below 100)" >&2
  exit 2
fi
CODE=$(( 10#${BASH_REMATCH[1]} * 10000 + 10#${BASH_REMATCH[2]} * 100 + 10#${BASH_REMATCH[3]} ))
cd "$(dirname "$0")"

KEYSTORE="${R1_KEYSTORE:-$HOME/.android/r1-release.keystore}"
[[ -f "$KEYSTORE" ]] || { echo "missing release keystore: $KEYSTORE" >&2; exit 1; }
PASS="$(security find-generic-password -s r1-android-release -a r1 -w)"

sed -i '' -E "s/^config\/version=\".*\"/config\/version=\"$VER\"/" project.godot
sed -i '' -E "s/^version\/code=.*/version\/code=$CODE/" export_presets.cfg
grep -q "config/version=\"$VER\"" project.godot
grep -q "version/code=$CODE" export_presets.cfg

godot --headless --path . --import >/dev/null 2>&1
for t in test_cat test_updater test_senses; do
  godot --headless --path . -s "res://tests/$t.gd" 2>&1 | grep -E 'FAIL|checks'
  godot --headless --path . -s "res://tests/$t.gd" >/dev/null 2>&1 || { echo "tests failed: $t" >&2; exit 1; }
done

mkdir -p build
OUT="build/r1-$VER.apk"
GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$KEYSTORE" \
GODOT_ANDROID_KEYSTORE_RELEASE_USER="r1" \
GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$PASS" \
  godot --headless --path . --export-release "Android" "$OUT" 2>&1 | grep -E 'ERROR|Signed' || true
unset PASS
[[ -f "$OUT" ]] || { echo "export failed" >&2; exit 1; }

BT="$(ls -d "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/build-tools/* | sort -V | tail -1)"
"$BT/apksigner" verify --print-certs "$OUT" | grep -E 'SHA-256' | head -1
"$BT/aapt" dump badging "$OUT" | grep -o "versionCode='[0-9]*' versionName='[^']*'"
shasum -a 256 "$OUT"
echo "built $OUT (versionCode $CODE)"
