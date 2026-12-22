#!/usr/bin/env bash
# Captures fixture screens from an unsigned simulator build at App Store sizes.
# Never signs, uploads to Apple or contacts production services.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS_DIR="$ROOT_DIR/apps/ios"
OUT_DIR="${OUT_DIR:?Set OUT_DIR to an empty directory}"
DERIVED_DATA="${DERIVED_DATA:-$OUT_DIR/../derived-data}"
SETTLE_LIMIT_SECONDS=60

# name|simulator device type|expected pixels
DEVICES=(
  "iphone-6.9|iPhone 17 Pro Max|1320x2868"
  "ipad-13|iPad Pro 13-inch (M5)|2064x2752"
)

# name|launch arguments
SCREENS=(
  "home-today|-lybUITestPhotoTimelineHUDFixture -lybUITestHomeV2Fixture"
  "home-first-check-in|-lybUITestPhotoTimelineHUDFixture -lybUITestHomeV2EmptyFixture"
  "chat|-lybUITestPhotoTimelineHUDFixture -lybUITestChatFirstFixture"
  "paywall-plans|-lybUITestPaywallPlansFixture"
  "onboarding-start|-lybUITestBodyScoreOnboardingFixture"
  "sign-in|-lybUITestSignedOutFixture"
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
  CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO build

APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/LogYourBody.app"
BUNDLE_ID="$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist")"
RUNTIME="$(xcrun simctl list runtimes --json | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | max_by(.version | split(".") | map(tonumber)) | .identifier')"
printf 'screen\tdevice\tpixels\tcaptured_at\tsource_sha\tapps_ios_tree\truntime\tfixture\tsha256\n' > "$OUT_DIR/index.tsv"

for device in "${DEVICES[@]}"; do
  IFS='|' read -r device_name device_type expected <<< "$device"
  udid="$(xcrun simctl create "LYB capture $device_name" "$device_type" "$RUNTIME")"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl ui "$udid" appearance dark
  xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active \
    --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  xcrun simctl install "$udid" "$APP"

  for screen in "${SCREENS[@]}"; do
    IFS='|' read -r screen_name arguments <<< "$screen"
    file="$OUT_DIR/$device_name-$screen_name.png"
    read -r -a argument_list <<< "$arguments"
    xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" \
      "${argument_list[@]}" -lybUITestSuppressWhatsNew -lybUITestDisableBiometricLock
    sleep 12
    previous=''
    started="$(date +%s)"
    while true; do
      xcrun simctl io "$udid" screenshot --type=png --mask=ignored "$file"
      current="$(shasum -a 256 "$file" | cut -d' ' -f1)"
      [[ "$current" == "$previous" ]] && break
      if (( $(date +%s) - started > SETTLE_LIMIT_SECONDS )); then
        echo "::error::$device_name $screen_name never settled" >&2
        exit 1
      fi
      previous="$current"
      sleep 3
    done
    pixels="$(sips -g pixelWidth -g pixelHeight "$file" | awk '/pixel/ {print $2}' | paste -sd x -)"
    [[ "$pixels" == "$expected" ]] || { echo "::error::$file is $pixels, expected $expected" >&2; exit 1; }
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$screen_name" "$device_type" "$pixels" \
      "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$SOURCE_SHA" "$APP_TREE" "$RUNTIME" "$arguments" "$current" \
      >> "$OUT_DIR/index.tsv"
  done
  xcrun simctl shutdown "$udid"
done
