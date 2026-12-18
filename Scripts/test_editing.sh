#!/usr/bin/env bash
# Focused editing regression run. The shipping gate remains ios-test.sh.
set -euo pipefail
: "${GALA_BUILD_DIR:?Gala build directory is required}"
: "${GALA_ARTIFACT_DIR:?Gala artifact directory is required}"
xcodegen generate --quiet
# Xcode can leave an old copy of a changed package resource bundle inside
# the XCTest product. Relink that generated product; retain compiled caches.
rm -rf "$GALA_BUILD_DIR/TestDerivedData/Build/Products/Release-iphonesimulator/NoteEngineTests.xctest"
editing_evidence="$GALA_ARTIFACT_DIR/EditingEvidence-$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$editing_evidence"
xcrun simctl list runtimes -j | python3 Scripts/gate_simulators.py > "$editing_evidence/devices.json"
editing_sim=""
editing_server=""
editing_failed=0
editing_bundles=("")
capture_recognition_images() {
  # Read only the simulator created by this recipe; test-opted recognition
  # captures survive app relaunches and must be copied before device deletion.
  python3 Scripts/capture_recognition_images.py "$editing_sim" "$editing_evidence/${editing_family:-unknown}/RecognitionImages"
}
cleanup_editing() {
  editing_status=$?
  trap - EXIT
  if [[ -n "$editing_server" ]]; then kill "$editing_server" >/dev/null 2>&1 || true; fi
  if [[ -n "$editing_sim" ]]; then
    capture_recognition_images || editing_status=1
    xcrun simctl shutdown "$editing_sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$editing_sim" >/dev/null 2>&1 || true
  fi
  for editing_bundle in "${editing_bundles[@]}"; do
    if [[ -d "$editing_bundle" ]]; then
      xcrun xcresulttool export attachments --path "$editing_bundle" --output-path "$(dirname "$editing_bundle")/Screenshots" > "$(dirname "$editing_bundle")/attachments-export.log" 2>&1 || editing_status=1
      xcrun xcresulttool get test-results summary --path "$editing_bundle" > "$(dirname "$editing_bundle")/test-summary.json" || editing_status=1
    fi
  done
  echo "Focused editing evidence: $editing_evidence"
  exit "$editing_status"
}
trap cleanup_editing EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
python3 Scripts/test_ai_server.py --report-directory "$editing_evidence/Reports" > "$editing_evidence/ai-fixture.log" 2>&1 &
editing_server=$!
python3 - <<'PY'
import time
from urllib.request import urlopen
for attempt in range(100):
    try:
        with urlopen('http://127.0.0.1:8765/health', timeout=.2) as response:
            assert response.read() == b'report-receiver-ready'
        break
    except OSError:
        time.sleep(.1)
else:
    raise SystemExit('Editing capture receiver did not start')
PY
editing_filters=()
if [[ "$#" -gt 0 ]]; then
  for editing_filter in "$@"; do editing_filters+=("-only-testing:$editing_filter"); done
else
  for editing_suite in RichTextInteractionTests DocumentEditingInteractionTests EditingObjectInteractionTests ObjectGestureInteractionTests DiagramConnectionInteractionTests ReusableElementInteractionTests WritingToolsInteractionTests WritingColorInteractionTests CanvasSelectionInteractionTests WhiteboardEditingInteractionTests EyedropperInteractionTests SavedElementFailureInteractionTests InkEditingSafetyInteractionTests; do
    editing_filters+=("-only-testing:MBNotesUITests/$editing_suite")
  done
  for editing_suite in WritingToolsModelTests CanvasModalFocusTests CanvasSelectionModelTests CanvasSelectionPublicationTests CanvasSelectionReceiptTests CanvasPixelSamplerTests \
    WhiteboardElementPersistenceTests WhiteboardUpdateTests ImportedResourceHistoryTests SavedElementStoreTests \
    ClipboardValidationTests NoteRecognitionCacheTests EditorInkRecoveryTests EditorCanvasTests \
    PageDiagramDuplicationTests InkHistoryResponderTests TextListInputTests InkEditingSafetyTests; do
    editing_filters+=("-only-testing:MBNotesTests/$editing_suite")
  done
  editing_filters+=("-only-testing:NoteEngineTests")
fi
read -r -a editing_families <<< "${MBNOTES_EDITING_FAMILIES:-phone ipad}"
for editing_family in "${editing_families[@]}"; do
  case "$editing_family" in phone|ipad) ;; *) echo "Unknown editing device family: $editing_family" >&2; exit 1 ;; esac
  read -r editing_type editing_runtime < <(python3 - "$editing_evidence/devices.json" "$editing_family" <<'PY'
import json,sys
with open(sys.argv[1]) as stream:
    device=json.load(stream)[sys.argv[2]]
print(device['type'],device['runtime'])
PY
)
  editing_sim="$(xcrun simctl create "Gala Editing $editing_family $$" "$editing_type" "$editing_runtime")"
  mkdir -p "$editing_evidence/$editing_family"
  editing_bundle="$editing_evidence/$editing_family/Tests.xcresult"
  editing_bundles+=("$editing_bundle")
  if xcodebuild -quiet -project MBNotes.xcodeproj -scheme MBNotes -configuration Release \
    -destination "platform=iOS Simulator,id=$editing_sim" \
    -derivedDataPath "$GALA_BUILD_DIR/TestDerivedData" -packageCachePath "$GALA_BUILD_DIR/SwiftPM" \
    -skipMacroValidation -skipPackagePluginValidation -jobs 2 -parallel-testing-enabled NO \
    -resultBundlePath "$editing_bundle" \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 600 \
    COMPILATION_CACHE_ENABLE_CACHING=NO ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES \
    MBNOTES_UI_AUTOMATION=YES MBNOTES_REPORT_URL=http://127.0.0.1:8765/report \
    "${editing_filters[@]}" test 2>&1 | tee "$editing_evidence/$editing_family/xcode-test.log"; then
    :
  else
    editing_failed=1
  fi
  xcrun xcresulttool get test-results summary --path "$editing_bundle" > "$editing_evidence/$editing_family/test-summary.json"
  python3 - "$editing_evidence/$editing_family/test-summary.json" <<'PY'
import json,sys
with open(sys.argv[1]) as stream:
    summary=json.load(stream)
assert summary.get('totalTestCount',0)>0,'No completed editing tests'
print('Editing tests:',summary['totalTestCount'],'failures:',summary.get('failedTests',0))
PY
  capture_recognition_images
  xcrun simctl shutdown "$editing_sim" >/dev/null 2>&1 || true
  xcrun simctl delete "$editing_sim"
  editing_sim=""
done
exit "$editing_failed"
