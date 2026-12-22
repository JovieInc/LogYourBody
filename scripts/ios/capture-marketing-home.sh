#!/usr/bin/env bash
# Take the canonical 1320x2868 Home capture on a simulator (LYB-430).
# Same fixture and steps as #1495: Debug build, no signing, no secrets, no
# account. Writes one opaque PNG to $1 and changes nothing in the repository.
set -euo pipefail

OUTPUT="${1:?Usage: capture-marketing-home.sh OUTPUT.png}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK_DIR="$(mktemp -d)"
BUNDLE_ID=com.logyourbody.app
DEVICE_NAME='iPhone 17 Pro Max'
mkdir -p "$(dirname "$OUTPUT")"
OUTPUT="$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")"

runtime="$(xcrun simctl list runtimes --json | python3 -c '
import json, sys
found = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable")]
print(max(found, key=lambda r: [int(p) for p in r["version"].split(".")])["identifier"])')"
udid="$(xcrun simctl create lyb-marketing-capture "$DEVICE_NAME" "$runtime")"
cleanup() {
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  xcrun simctl delete "$udid" >/dev/null 2>&1 || true
}
trap cleanup EXIT
echo "Capturing on $DEVICE_NAME, $runtime"
xcrun simctl boot "$udid"

"$ROOT_DIR/scripts/ios/bootstrap-local-config.sh"
xcodebuild build \
  -project "$ROOT_DIR/apps/ios/LogYourBody.xcodeproj" -scheme LogYourBody \
  -configuration Debug -destination "id=$udid" -derivedDataPath "$WORK_DIR/derived" \
  CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO \
  > "$WORK_DIR/build.log" 2>&1 || { grep -E 'error:|BUILD' "$WORK_DIR/build.log" | tail -40; exit 1; }

xcrun simctl bootstatus "$udid" -b
xcrun simctl ui "$udid" appearance dark
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --wifiBars 3 --cellularBars 4 --dataNetwork wifi
xcrun simctl install "$udid" "$WORK_DIR/derived/Build/Products/Debug-iphonesimulator/LogYourBody.app"
xcrun simctl launch "$udid" "$BUNDLE_ID" \
  -lybUITestPhotoTimelineHUDFixture -lybUITestHomeV2Fixture -lybUITestSuppressWhatsNew

# Accept a frame only when two in a row match, so a loading or animating Home
# is never published. The review of the PNG is still the content check.
previous=''
for attempt in $(seq 1 12); do
  sleep 10
  xcrun simctl io "$udid" screenshot --type=png "$WORK_DIR/raw.png" >/dev/null
  current="$(shasum -a 256 "$WORK_DIR/raw.png" | cut -d' ' -f1)"
  if [[ "$attempt" -gt 2 && "$current" == "$previous" ]]; then
    running="$(xcrun simctl spawn "$udid" launchctl list)"
    [[ "$running" == *"$BUNDLE_ID"* ]] || { echo '::error::LogYourBody is not running'; exit 1; }
    swift "$ROOT_DIR/scripts/ios/flatten-png.swift" "$WORK_DIR/raw.png" "$OUTPUT"
    echo "Captured $OUTPUT from $(git -C "$ROOT_DIR" rev-parse HEAD)"
    exit 0
  fi
  previous="$current"
done
echo '::error::Home did not settle on one frame'
exit 1
