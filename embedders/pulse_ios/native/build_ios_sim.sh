#!/usr/bin/env bash
# T-031: build the pulse_embedder_abi staticlib for the iOS Simulator with
# Blood, compile PulseIosViewController.m + the smoke app against the generated
# header, link an .app bundle and (with --run) boot a simulator, install,
# launch with -PulseSmokeTest and take a screenshot.
# Usage (from repo root): bash embedders/pulse_ios/native/build_ios_sim.sh [--run [DEVICE_NAME]]
set -euo pipefail

export PATH="$HOME/.blood/bin:$PATH"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
out="${PULSE_IOS_OUT:-/tmp/pulse_ios_sim}"
app="$out/PulseIosSmoke.app"
sim_sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
export BLOOD_IOS_SIMULATOR_SDK="$sim_sdk"
min_ios="${PULSE_IOS_MIN:-17.0}"
target="arm64-apple-ios${min_ios}-simulator"

mkdir -p "$out"
rm -rf "$app"

echo "== blood build pulse_embedder_abi (ios-sim-arm64 staticlib + header)"
(cd "$root" && blood build pulse_embedder_abi --emit staticlib --target ios-sim-arm64 \
    --emit-header "$out/pulse_embedder_abi.h" -o "$out/libpulse_embedder_abi.a")

echo "== clang (iOS Simulator SDK, -Wall -Wextra -Werror)"
cflags=(-target "$target" -isysroot "$sim_sdk" -fobjc-arc -fmodules -O1
        -Wall -Wextra -Werror -Wno-unused-parameter -I"$out" -I"$here")
xcrun --sdk iphonesimulator clang "${cflags[@]}" -c "$here/PulseIosViewController.m" -o "$out/PulseIosViewController.o"
xcrun --sdk iphonesimulator clang "${cflags[@]}" -c "$here/PulseIosSmokeApp.m" -o "$out/PulseIosSmokeApp.o"

echo "== link"
mkdir -p "$app"
xcrun --sdk iphonesimulator clang -target "$target" -isysroot "$sim_sdk" \
    "$out/PulseIosViewController.o" "$out/PulseIosSmokeApp.o" "$out/libpulse_embedder_abi.a" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -o "$app/PulseIosSmoke"
cp "$here/Info.plist" "$app/Info.plist"
codesign --force --sign - "$app" >/dev/null
echo "built $app"

if [[ "${1:-}" != "--run" ]]; then
  exit 0
fi
device="${2:-iPhone 15}"
udid="$(xcrun simctl list devices available | grep -F "    $device (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')"
if [[ -z "$udid" ]]; then
  echo "no simulator named '$device'" >&2
  exit 2
fi
echo "== simulator $device ($udid)"
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$app"
log="$out/smoke.log"
xcrun simctl launch --console-pty --terminate-running-process "$udid" dev.pulse.ios.smoke -PulseSmokeTest >"$log" 2>&1 &
launcher=$!
for _ in $(seq 1 60); do
  if grep -q "PULSE_SMOKE" "$log" 2>/dev/null; then break; fi
  sleep 0.5
done
sleep 0.5
xcrun simctl io "$udid" screenshot "$out/smoke.png" >/dev/null 2>&1 || true
xcrun simctl terminate "$udid" dev.pulse.ios.smoke >/dev/null 2>&1 || true
kill "$launcher" 2>/dev/null || true
wait "$launcher" 2>/dev/null || true
grep -E "PULSE_SMOKE|\[pulse\]" "$log" || true
echo "screenshot: $out/smoke.png"
grep -q "PULSE_SMOKE.*result=PASS" "$log"
