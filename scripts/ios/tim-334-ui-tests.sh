#!/usr/bin/env bash
# Throwaway (TIM-334). Every listed test must have the result "Passed" in the result bundle.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IOS_DIR="$ROOT_DIR/apps/ios"
OUT_DIR="${OUT_DIR:?Set OUT_DIR}"
DERIVED_DATA="$OUT_DIR/../derived-data"
mkdir -p "$OUT_DIR"

TESTS=(
  ChaosEdgeCaseUITests/testWeightEntryRejectsInvalidAndOutOfRangeValues
  ChaosEdgeCaseUITests/testRapidDoubleTapSaveCreatesOneEntry
  ChaosEdgeCaseUITests/testBackgroundingDuringSaveThenForegroundingPreservesState
  ChaosEdgeCaseUITests/testWeightKeyboardControlsMeetMinimumHitTarget
  ChaosMonkeyUITests/testActiveSessionsScreenShowsCurrentDeviceWithoutRevoke
  LogYourBodyUITests/testPaidMVPWeightEntrySavesWithKeyboardOpen
  LogYourBodyUITests/testPaidMVPWeightEntryRejectsImplausibleWeight
  LogYourBodyUITests/testSubscribedMVPSettingsExposeSubscriptionEscapePaths
  LogYourBodyUITests/testProfileLogoutCancelStaysOnProfile
  LogYourBodyUITests/testProfileEditorProvidesAnEscapeRoute
  LogYourBodyUITests/testSubscribedMVPSettingsWeightGoalUsesNativeValidatedEditor
  LogYourBodyUITests/testPaidMVPFixtureRoutesToDefaultTimelineSurface
  LogYourBodyUITests/testPhotoHUDFixtureRoutesToIntendedPostMVPDashboard
  LogYourBodyUITests/testPhotoHUDFixtureShowsFocusedNoPhotoTimelineWhenNoPhotoExists
  LogYourBodyUITests/testBulkPhotoImportHiddenByDefaultInIntegrations
  LogYourBodyUITests/testBulkPhotoImportActivationOpensScannerEntry
  LogYourBodyUITestsLaunchTests/testWeightGoalCancelMeetsMinimumHitTarget
  LogYourBodyUITestsLaunchTests/testDexaPDFCloseMeetsMinimumHitTarget
  LogYourBodyUITestsLaunchTests/testSyncDetailsCloseMeetsMinimumHitTarget
  LogYourBodyUITestsLaunchTests/testExportCancelMeetsMinimumHitTarget
  OnboardingGoldenPathUITests/testBugReportFormOpensAndCancelDismissesIt
)

bash "$ROOT_DIR/scripts/ios/bootstrap-local-config.sh"
RUNTIME="$(xcrun simctl list runtimes --json | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | max_by(.version | split(".") | map(tonumber)) | .identifier')"
UDID="$(xcrun simctl create 'TIM-334 iPhone 16' 'iPhone 16' "$RUNTIME")"
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl ui "$UDID" appearance dark

SETTINGS=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO)
COMMON=(-project "$IOS_DIR/LogYourBody.xcodeproj" -scheme LogYourBody -configuration Debug
  -destination "id=$UDID" -derivedDataPath "$DERIVED_DATA")
xcodebuild "${COMMON[@]}" "${SETTINGS[@]}" build-for-testing

selectors=()
for test in "${TESTS[@]}"; do selectors+=("-only-testing:LogYourBodyUITests/$test"); done
status=0
xcodebuild "${COMMON[@]}" -resultBundlePath "$OUT_DIR/ui.xcresult" -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 90 \
  -maximum-test-execution-time-allowance 180 \
  "${selectors[@]}" "${SETTINGS[@]}" test-without-building || status=$?

xcrun xcresulttool get test-results tests --path "$OUT_DIR/ui.xcresult" > "$OUT_DIR/tests.json"
echo "SOURCE $(git -C "$ROOT_DIR" rev-parse HEAD) RUNTIME $RUNTIME"
python3 -I - "$OUT_DIR/tests.json" "${TESTS[@]}" <<'PY' | tee "$OUT_DIR/results.txt"
import json, sys

cases = {}
def texts(node):
    for child in node.get("children", []):
        if child.get("nodeType") == "Failure Message":
            yield child.get("name", "")
        yield from texts(child)
def walk(node):
    if node.get("nodeType") == "Test Case":
        key = node.get("nodeIdentifier", "").replace("()", "")
        cases[key] = (node.get("result"), node.get("duration"), list(texts(node)))
    for child in node.get("children", []):
        walk(child)
for root in json.load(open(sys.argv[1]))["testNodes"]:
    walk(root)
wanted = sys.argv[2:]
bad = 0
for name in wanted:
    result, duration, messages = cases.get(name, ("MISSING", "", []))
    bad += result != "Passed"
    print(f"RESULT {result} {name} {duration}")
    for message in messages:
        print(f"  MESSAGE {message}")
extra = sorted(set(cases) - set(wanted))
print(f"SUMMARY {len(wanted) - bad}/{len(wanted)} passed; unexpected cases: {extra}")
sys.exit(1 if bad or extra else 0)
PY
exit "$status"
