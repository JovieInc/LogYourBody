#!/usr/bin/env bash
# Capture branch only: records the charts being read, on made-up numbers, as sheets of frames.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS_DIR="$ROOT_DIR/apps/ios"
OUT_DIR="${OUT_DIR:?Set OUT_DIR}"
DERIVED_DATA="$OUT_DIR/../derived-data"
mkdir -p "$OUT_DIR"
bash "$ROOT_DIR/scripts/ios/bootstrap-local-config.sh"
settings=(-project "$IOS_DIR/LogYourBody.xcodeproj" -scheme LogYourBody -derivedDataPath "$DERIVED_DATA"
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild "${settings[@]}" -configuration Debug -destination 'generic/platform=iOS Simulator' ARCHS=arm64 build-for-testing
RUNTIME="$(xcrun simctl list runtimes --json | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | max_by(.version | split(".") | map(tonumber)) | .identifier')"
udid="$(xcrun simctl create "LYB recording" "iPhone 17 Pro Max" "$RUNTIME")"
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
xcrun simctl ui "$udid" appearance dark
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState discharging --batteryLevel 100
film="$DERIVED_DATA/charts.mov"
run() {
  xcodebuild "${settings[@]}" -destination "id=$udid" -parallel-testing-enabled NO \
    -only-testing:LogYourBodyUITests/LogYourBodyUITests/testRecordTheCharts test-without-building
}
run || echo "::warning::The practice run failed"  # The first launch is slow, so it isn't the one recorded.
xcrun simctl io "$udid" recordVideo --codec=h264 --force "$film" &
recorder=$!
sleep 2
run || echo "::warning::The recorded run failed"
kill -INT "$recorder"
wait "$recorder" || true
swift "$ROOT_DIR/scripts/ios/film-strips.swift" "$film" "$OUT_DIR"
ls -la "$OUT_DIR"
