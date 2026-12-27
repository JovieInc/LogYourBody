#!/usr/bin/env bash
# Captures app screens from an unsigned simulator build at App Store sizes.
# Launch screens come from fixture arguments. Screens behind a tap come from the
# screenshots existing UI tests attach. Never signs or uploads to Apple.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS_DIR="$ROOT_DIR/apps/ios"
OUT_DIR="${OUT_DIR:?Set OUT_DIR to an empty directory}"
DERIVED_DATA="${DERIVED_DATA:-$OUT_DIR/../derived-data}"
SETTLE_LIMIT_SECONDS=60

# name|simulator device type|expected pixels
DEVICES=(
  "iphone-6.9|iPhone 17 Pro Max|1320x2868"
)

# name|launch arguments
SCREENS=(
  "cold-launch|"
  "home-today|-lybUITestPhotoTimelineHUDFixture -lybUITestHomeV2Fixture"
  "home-first-check-in|-lybUITestPhotoTimelineHUDFixture -lybUITestHomeV2EmptyFixture"
  "home-photo|-lybUITestPhotoTimelineHUDFixture -lybUITestHomeV2PhotoFixture"
  "daily-reminder|-lybUITestDailyReminderPromptFixture"
  "paywall-plans|-lybUITestPaywallPlansFixture"
  "paywall-unavailable|-lybUITestPaywallFixture"
  "onboarding-start|-lybUITestBodyScoreOnboardingFixture"
  "sign-in|-lybUITestSignedOutFixture"
)

# UI test|screenshots it attaches
WALKS=(
  "ProgressCaptureTests/testnormalweight|progress-weight-normal"
  "ProgressCaptureTests/testnormalffmi|progress-ffmi-normal"
  "ProgressCaptureTests/testnormalsteps|progress-steps-normal"
  "ProgressCaptureTests/testnormalbodyFat|progress-bodyFat-normal"
  "ProgressCaptureTests/testnormalsparse|progress-sparse-normal"
  "ProgressCaptureTests/testnormalempty|progress-empty-normal"
  "ProgressCaptureTests/testnormalselected|progress-selected-normal"
  "ProgressCaptureTests/testnormalloading|progress-loading-normal"
  "ProgressCaptureTests/testnormalerror|progress-error-normal"
  "ProgressCaptureTests/testlargestweight|progress-weight-largest"
  "ProgressCaptureTests/testlargestffmi|progress-ffmi-largest"
  "ProgressCaptureTests/testlargeststeps|progress-steps-largest"
  "ProgressCaptureTests/testlargestbodyFat|progress-bodyFat-largest"
  "ProgressCaptureTests/testlargestsparse|progress-sparse-largest"
  "ProgressCaptureTests/testlargestempty|progress-empty-largest"
  "ProgressCaptureTests/testlargestselected|progress-selected-largest"
  "ProgressCaptureTests/testlargestloading|progress-loading-largest"
  "ProgressCaptureTests/testlargesterror|progress-error-largest"
  "LogYourBodyUITests/testHomeV2YouPageOpensSettingsAndReminders|home-v2-you home-v2-reminders home-v2-you-scrolled"
  "LogYourBodyUITests/testHomeV2ProgressIsOneMetricWorkspace|home-v2-progress-weight home-v2-progress-body-fat"
  "LogYourBodyUITests/testHomeV2EntriesListsTheMonthAndOpensADay|home-v2-entries"
  "LogYourBodyUITests/testHomeV2AskOpensFromTheComposerWithTheKeyboardUp|home-v2-ask"
  "HomeV2LayoutUITests/testLogSheetHasOneHeadingAndKeepsEntryControls|single-log-weight-heading"
  "ChaosEdgeCaseUITests/testRotatingThroughMainScreensDoesNotCrash|rotate-settings"
)

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
[[ -z "$(ls -A "$OUT_DIR")" ]] || { echo "Refusing nonempty output: $OUT_DIR" >&2; exit 65; }
SOURCE_SHA="$(git -C "$ROOT_DIR" rev-parse HEAD)"
APP_TREE="$(git -C "$ROOT_DIR" rev-parse HEAD:apps/ios)"

bash "$ROOT_DIR/scripts/ios/bootstrap-local-config.sh"
xcodebuild -project "$IOS_DIR/LogYourBody.xcodeproj" -scheme LogYourBody \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$DERIVED_DATA" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO build-for-testing

APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/LogYourBody.app"
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")"
RUNTIME="$(xcrun simctl list runtimes --json | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | max_by(.version | split(".") | map(tonumber)) | .identifier')"
printf 'screen\tdevice\tpixels\tcaptured_at\tsource_sha\tapps_ios_tree\truntime\tfixture\tsha256\n' > "$OUT_DIR/index.tsv"

FAILURES=0
fail() { echo "::error::$1" >&2; FAILURES=$((FAILURES + 1)); }

record() { # screen, device type, file, expected pixels, fixture
  local pixels hash
  pixels="$(sips -g pixelWidth -g pixelHeight "$3" | awk '/pixel/ {print $2}' | paste -sd x -)"
  [[ "$pixels" == "$4" ]] || fail "$3 is $pixels, expected $4"
  hash="$(shasum -a 256 "$3" | cut -d' ' -f1)"
  # A fixture that did not open its screen repeats another one. A healthy cold launch repeats sign-in.
  [[ "$1" == sign-in ]] || ! grep -q "$hash" "$OUT_DIR/index.tsv" || fail "$1 on $2 repeats another screen"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$pixels" \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$SOURCE_SHA" "$APP_TREE" "$RUNTIME" "$5" "$hash" \
    >> "$OUT_DIR/index.tsv"
}

for device in "${DEVICES[@]}"; do
  IFS='|' read -r device_name device_type expected <<< "$device"
  udid="$(xcrun simctl create "LYB capture $device_name" "$device_type" "$RUNTIME")"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl ui "$udid" appearance dark
  xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active \
    --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100
  xcrun simctl install "$udid" "$APP"

  # Also exercise real Progress entry, sharing, provenance and scrolling on the standard launch device.
  xcodebuild -project "$IOS_DIR/LogYourBody.xcodeproj" -scheme LogYourBody \
    -destination "platform=iOS Simulator,name=iPhone 16" -derivedDataPath "$DERIVED_DATA" \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    -only-testing:LogYourBodyTests/HomeV2ProgressPolicyTests \
    -only-testing:LogYourBodyUITests/LogYourBodyUITests/testProgressShareKeepsSelectedMetricAndVisibleValue \
    -only-testing:LogYourBodyUITests/LogYourBodyUITests/testHomeV2SparseProgressKeepsRangesAndNamesEachMetric \
    -only-testing:LogYourBodyUITests/LogYourBodyUITests/testHomeV2SparseProgressAtLargestTextKeepsRangeAndLogActionsReachable \
    -only-testing:LogYourBodyUITests/LogYourBodyUITests/testHomeV2EmptyProgressKeepsMetricRangesAndLoggingReachable \
    test-without-building 2>&1 | tee "$OUT_DIR/progress-tests.log" || fail "Progress simulator tests failed"
  grep -E 'Test Case .* (passed|failed) |: error:' "$OUT_DIR/progress-tests.log" | tail -35
  for screen in "${SCREENS[@]}"; do
    IFS='|' read -r screen_name arguments <<< "$screen"
    file="$OUT_DIR/$device_name-$screen_name.png"
    read -r -a argument_list <<< "$arguments -lybUITestSuppressWhatsNew"
    xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" \
      "${argument_list[@]}" -lybUITestDisableBiometricLock
    sleep 12
    previous=''
    started="$(date +%s)"
    while true; do
      xcrun simctl io "$udid" screenshot --type=png --mask=ignored "$file"
      current="$(shasum -a 256 "$file" | cut -d' ' -f1)"
      [[ "$current" == "$previous" ]] && break
      if (( $(date +%s) - started > SETTLE_LIMIT_SECONDS )); then
        fail "$device_name $screen_name never settled"
        break
      fi
      previous="$current"
      sleep 3
    done
    record "$screen_name" "$device_type" "$file" "$expected" "${arguments:-none}"
  done

  selectors=()
  for walk in "${WALKS[@]}"; do
    selectors+=("-only-testing:LogYourBodyUITests/${walk%%|*}")
  done
  results="$DERIVED_DATA/$device_name.xcresult"
  attachments="$DERIVED_DATA/$device_name-attachments"
  xcodebuild -project "$IOS_DIR/LogYourBody.xcodeproj" -scheme LogYourBody \
    -destination "id=$udid" -derivedDataPath "$DERIVED_DATA" -resultBundlePath "$results" \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO "${selectors[@]}" test-without-building \
    || echo "::warning::$device_name UI walk had a failing test; every listed screen must still be attached" >&2
  xcrun xcresulttool export attachments --path "$results" --output-path "$attachments"
  for walk in "${WALKS[@]}"; do
    IFS='|' read -r test_name names <<< "$walk"
    for name in $names; do
      exported="$(jq -r --arg name "$name" '[.[].attachments[] | select(.suggestedHumanReadableName | startswith($name + "_"))][0].exportedFileName // empty' "$attachments/manifest.json")"
      if [[ -z "$exported" ]]; then
        fail "$device_name $test_name did not attach $name"
        continue
      fi
      file="$OUT_DIR/$device_name-$name.png"
      sips -s format png "$attachments/$exported" --out "$file" >/dev/null
      record "$name" "$device_type" "$file" "$expected" "ui-test:$test_name"
    done
  done
  xcrun simctl shutdown "$udid"
done
(( FAILURES == 0 )) || { echo "::error::$FAILURES capture problem(s)" >&2; exit 1; }
