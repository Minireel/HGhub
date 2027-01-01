#!/usr/bin/env bash
set -euo pipefail
args=(--no-pub -t tools/apple/smoke.dart
  "--dart-define=EXAMPLE=$(base64 < examples/plugin-hello.js | tr -d '\n')"
  "--dart-define=VIDEO=https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4")
log="$RUNNER_TEMP/player.log"
result="$log"
if [[ "$1" == ios ]]; then
  flutter build ios --simulator --debug "${args[@]}"
  device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print(next(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"].startswith("iPhone")))')
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" build/ios/iphonesimulator/Runner.app
  container=$(xcrun simctl get_app_container "$device" com.hghub.flutter.hghub data)
  result="$container/tmp/hghub-smoke.log"
  rm -f "$result"
  xcrun simctl launch --console "$device" com.hghub.flutter.hghub >"$log" 2>&1 &
else
  flutter build macos --release "${args[@]}"
  build/macos/Build/Products/Release/HGhub.app/Contents/MacOS/HGhub >"$log" 2>&1 &
fi
pid=$!
trap 'cat "$log"; if [[ "$result" != "$log" && -f "$result" ]]; then cat "$result"; fi; kill "$pid" 2>/dev/null || true' EXIT
for i in {1..120}; do
  sleep 1
  if [[ -f "$result" ]]; then
    if grep -q HGHUB_SMOKE_OK "$result"; then exit 0; fi
    if grep -q HGHUB_SMOKE_FAIL "$result"; then break; fi
  fi
  if ! kill -0 "$pid"; then break; fi
done
exit 1
