#!/usr/bin/env bash
# Gala gate: optimized app, reporter enabled, model tests and real UI interactions.
set -euo pipefail

: "${GALA_BUILD_DIR:?Gala build directory is required}"
: "${GALA_ARTIFACT_DIR:?Gala artifact directory is required}"
command -v xcodegen >/dev/null
command -v maestro >/dev/null
xcodegen generate --quiet
DERIVED_DATA="$GALA_BUILD_DIR/TestDerivedData"
# Refresh the package test product's embedded resources after fixture changes.
# App, dependency and object-file caches remain available for the build.
rm -rf "$DERIVED_DATA/Build/Products/Release-iphonesimulator/NoteEngineTests.xctest"
EVIDENCE="$GALA_ARTIFACT_DIR/UIEvidence-$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$EVIDENCE"
xcrun simctl list runtimes -j | python3 Scripts/gate_simulators.py > "$EVIDENCE/devices.json"
SIMULATOR_ID=""
AI_FIXTURE_PID=""
# A sentinel also supports older macOS bash with nounset and an empty array.
RESULT_BUNDLES=("")
GATE_FAILED=0
: > "$EVIDENCE/failed-stages.txt"
record_failure() {
  GATE_FAILED=1
  printf '%s\n' "$1" | tee -a "$EVIDENCE/failed-stages.txt"
}
cleanup() {
  status=$?
  trap - EXIT
  if [[ -n "$AI_FIXTURE_PID" ]]; then kill "$AI_FIXTURE_PID" >/dev/null 2>&1 || true; fi
  if [[ -n "$SIMULATOR_ID" ]]; then
    python3 Scripts/capture_recognition_images.py "$SIMULATOR_ID" "$EVIDENCE/${family:-unknown}/RecognitionImages" || status=1
    xcrun simctl shutdown "$SIMULATOR_ID" >/dev/null 2>&1 || true
    xcrun simctl delete "$SIMULATOR_ID" >/dev/null 2>&1 || true
  fi
  # Export screenshots even when a test fails so the client can inspect the failure.
  for bundle in "${RESULT_BUNDLES[@]}"; do
    if [[ -d "$bundle" ]]; then
      destination="$(dirname "$bundle")"
      xcrun xcresulttool export attachments --path "$bundle" --output-path "$destination/Screenshots" \
        > "$destination/attachments-export.log" 2>&1 || status=1
      xcrun xcresulttool get test-results summary --path "$bundle" \
        > "$destination/test-summary.json" 2> "$destination/summary-export.log" || status=1
    fi
  done
  python3 - "$EVIDENCE" "$status" <<'PYGATE'
import json, sys
from pathlib import Path
directory = Path(sys.argv[1])
stages = directory.joinpath('failed-stages.txt').read_text().splitlines()
directory.joinpath('gate-summary.json').write_text(json.dumps({
    'passed': int(sys.argv[2]) == 0,
    'exitStatus': int(sys.argv[2]),
    'failedStages': stages,
}, indent=2) + '\n')
PYGATE
  echo "UI evidence: $EVIDENCE"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Engine tests finish before Xcode or Maestro starts on the shared build Mac.
if swift test --package-path Packages/NoteEngine \
  --scratch-path "$GALA_BUILD_DIR/NoteEngineTests" --jobs 2 \
  2>&1 | tee "$EVIDENCE/engine-test.log"; then
  :
else
  record_failure "NoteEngine"
  exit 1
fi

python3 Scripts/test_ai_server.py --report-directory "$EVIDENCE/Reports" > "$EVIDENCE/ai-fixture.log" 2>&1 &
AI_FIXTURE_PID=$!
# A fixture startup failure must fail the gate, not produce an unrelated AI UI error.
python3 - "$AI_FIXTURE_PID" <<'PYREADY'
import os, sys, time
from urllib.request import urlopen
pid = int(sys.argv[1])
for _ in range(100):
    try:
        os.kill(pid, 0)
        for port, expected in [(18766, b'ai-fixture-ready'), (8765, b'report-receiver-ready')]:
            with urlopen(f"http://127.0.0.1:{port}/health", timeout=0.2) as response:
                if response.read() != expected:
                    sys.exit(f"Unexpected fixture on port {port}. See ai-fixture.log.")
        break
    except ProcessLookupError:
        sys.exit("AI fixture exited during startup. See ai-fixture.log.")
    except OSError:
        time.sleep(0.1)
else:
    sys.exit("AI fixture did not start within 10 seconds. See ai-fixture.log.")
PYREADY

create_simulator() {
  family="$1"
  read -r simulator_type simulator_runtime < <(python3 - "$EVIDENCE/devices.json" "$family" <<'PYDEVICE'
import json, sys
with open(sys.argv[1]) as stream:
    device = json.load(stream)[sys.argv[2]]
print(device["type"], device["runtime"])
PYDEVICE
)
  SIMULATOR_ID="$(xcrun simctl create "Gala MB-Notes $family $$" "$simulator_type" "$simulator_runtime")"
  mkdir -p "$EVIDENCE/$family"
}

finish_simulator() {
  python3 Scripts/capture_recognition_images.py "$SIMULATOR_ID" "$EVIDENCE/$family/RecognitionImages"
  xcrun simctl shutdown "$SIMULATOR_ID" >/dev/null 2>&1 || true
  xcrun simctl delete "$SIMULATOR_ID"
  SIMULATOR_ID=""
}

verify_share_export() {
  family="$1"
  # XCTest may shut down its simulator after the suite. Container lookup requires boot.
  xcrun simctl boot "$SIMULATOR_ID" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$SIMULATOR_ID" -b || return $?
  app_container="$(xcrun simctl get_app_container "$SIMULATOR_ID" com.marginallybetter.notes data)" || return $?
  # Run only after XCTest ends. Read the actual export before Maestro resets the library.
  swift Scripts/verify_shared_pdf.swift "$app_container" "$EVIDENCE/$family/SharedPDF" \
    2>&1 | tee "$EVIDENCE/$family/shared-pdf-verification.log" || return $?
}

require_completed_tests() {
  family="$1"
  # A failed UI assertion still yields a completed result. A compilation or
  # test-runner startup failure must abort before reusing any old test products.
  xcrun xcresulttool get test-results summary --path "$EVIDENCE/$family/Tests.xcresult" \
    > "$EVIDENCE/$family/test-summary.json" 2> "$EVIDENCE/$family/summary-export.log" || return $?
  python3 - "$EVIDENCE/$family/test-summary.json" <<'PYCOMPLETED'
import json, sys
with open(sys.argv[1]) as stream:
    summary = json.load(stream)
if summary.get('totalTestCount', 0) <= 0:
    sys.exit('No completed tests; aborting rather than reusing stale build products.')
print('Completed XCTest:', summary['totalTestCount'], 'tests,', summary.get('failedTests', 0), 'failures')
PYCOMPLETED
}

create_simulator phone
RESULT_BUNDLES+=("$EVIDENCE/phone/Tests.xcresult")
if xcodebuild -quiet \
  -project MBNotes.xcodeproj -scheme MBNotes -configuration Release \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -derivedDataPath "$DERIVED_DATA" -packageCachePath "$GALA_BUILD_DIR/SwiftPM" \
  -skipMacroValidation -skipPackagePluginValidation \
  -resultBundlePath "$EVIDENCE/phone/Tests.xcresult" \
  -jobs 2 -parallel-testing-enabled NO ONLY_ACTIVE_ARCH=YES \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 600 \
  COMPILATION_CACHE_ENABLE_CACHING=NO ENABLE_TESTABILITY=YES \
  MBNOTES_UI_AUTOMATION=YES \
  MBNOTES_REPORT_URL=http://127.0.0.1:8765/report \
  test 2>&1 | tee "$EVIDENCE/phone/xcode-test.log"; then
  require_completed_tests phone
else
  record_failure "phone/XCTest"
  require_completed_tests phone || exit 1
fi

# Fail if Xcode ignored the custom settings. The reporter must be active during tests.
python3 - "$DERIVED_DATA/Build/Products/Release-iphonesimulator/MBNotes.app/Info.plist" <<'PYINFO'
import plistlib, sys
with open(sys.argv[1], "rb") as stream:
    info = plistlib.load(stream)
assert info.get("MBNotesUIAutomation") == "YES", "UI automation was not enabled"
assert info.get("GalaReportURL") == "http://127.0.0.1:8765/report", "Gala capture was not enabled"
PYINFO
if ! verify_share_export phone; then record_failure "phone/SharedPDF"; fi

# XCTest finishes before Maestro starts its own driver. Never overlap them.
# The shared 8 GB Mac can need more than Maestro's 120 s default to bootstrap
# its prebuilt XCTest runner. This changes startup only; failed flows still fail.
export MAESTRO_DRIVER_STARTUP_TIMEOUT="${MAESTRO_DRIVER_STARTUP_TIMEOUT-300000}"
xcrun simctl boot "$SIMULATOR_ID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$SIMULATOR_ID" -b
xcrun simctl install "$SIMULATOR_ID" "$DERIVED_DATA/Build/Products/Release-iphonesimulator/MBNotes.app"
if ! maestro --device "$SIMULATOR_ID" test \
  --config .maestro/config.yaml \
  --test-output-dir "$EVIDENCE/phone/Maestro" .maestro; then
  record_failure "phone/Maestro"
fi
finish_simulator

# Reuse the universal simulator app and XCTest binaries. iPad adds portrait,
# landscape and large-text UX checks without recompiling the model/package suite.
create_simulator ipad
RESULT_BUNDLES+=("$EVIDENCE/ipad/Tests.xcresult")
if xcodebuild -quiet \
  -project MBNotes.xcodeproj -scheme MBNotes -configuration Release \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -derivedDataPath "$DERIVED_DATA" -packageCachePath "$GALA_BUILD_DIR/SwiftPM" \
  -skipMacroValidation -skipPackagePluginValidation \
  -resultBundlePath "$EVIDENCE/ipad/Tests.xcresult" \
  -parallel-testing-enabled NO -only-testing:MBNotesUITests/UXOverhaulTests \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 600 \
  -only-testing:MBNotesUITests/UXFeatureInteractionTests \
  -only-testing:MBNotesUITests/EditorDismissalTests \
  -only-testing:MBNotesUITests/CanvasFirstUseTests \
  -only-testing:MBNotesUITests/EditorMenuFocusTests \
  -only-testing:MBNotesUITests/WhiteboardPreferencesTests \
  -only-testing:MBNotesUITests/RemoteAIRequestLifecycleTests \
  -only-testing:MBNotesUITests/RichTextInteractionTests \
  -only-testing:MBNotesUITests/DocumentEditingInteractionTests \
  -only-testing:MBNotesUITests/EditingObjectInteractionTests \
  -only-testing:MBNotesUITests/ObjectGestureInteractionTests \
  -only-testing:MBNotesUITests/DiagramConnectionInteractionTests \
  -only-testing:MBNotesUITests/ReusableElementInteractionTests \
  -only-testing:MBNotesUITests/WritingToolsInteractionTests \
  -only-testing:MBNotesUITests/WritingColorInteractionTests \
  -only-testing:MBNotesUITests/CanvasSelectionInteractionTests \
  -only-testing:MBNotesUITests/WhiteboardEditingInteractionTests \
  -only-testing:MBNotesUITests/EyedropperInteractionTests \
  -only-testing:MBNotesUITests/SavedElementFailureInteractionTests \
  -only-testing:MBNotesUITests/InkEditingSafetyInteractionTests \
  -only-testing:MBNotesUITests/LibraryInteractionTests/testEmptySpaceCreationMenuAndFolderTitleMenu \
  -only-testing:MBNotesUITests/LibraryInteractionTests/testBlankSpaceMenuKeepsItemsStillAndDoubleTapCreatesNote \
  -only-testing:MBNotesUITests/LibraryInteractionTests/testBackgroundCommandsOpenTheirCorrectEditors \
  test-without-building 2>&1 | tee "$EVIDENCE/ipad/xcode-test.log"; then
  require_completed_tests ipad
else
  record_failure "ipad/XCTest"
  require_completed_tests ipad || exit 1
fi
if ! verify_share_export ipad; then record_failure "ipad/SharedPDF"; fi
xcrun simctl boot "$SIMULATOR_ID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$SIMULATOR_ID" -b
xcrun simctl install "$SIMULATOR_ID" "$DERIVED_DATA/Build/Products/Release-iphonesimulator/MBNotes.app"
if ! maestro --device "$SIMULATOR_ID" test \
  --config .maestro/config.yaml \
  --test-output-dir "$EVIDENCE/ipad/Maestro" .maestro/ux-overhaul.yaml; then
  record_failure "ipad/Maestro"
fi
finish_simulator

# The optimized app must have actually uploaded output and screenshots.
if python3 - "$EVIDENCE/Reports" <<'PYREPORTS'
import json, sys
from pathlib import Path
directory = Path(sys.argv[1])
screenshots = list(directory.glob('*-screenshot-*.png'))
logs = list(directory.glob('*-log-*.log'))
assert screenshots, "The optimized app did not upload a Gala screenshot"
assert logs, "The optimized app did not upload captured Gala output"
assert not list(directory.glob('*-crash-*')), "The optimized app uploaded a crash diagnostic"
assert not (directory / 'attribute-cycle.log').exists(), "Captured output contains a repeated UI update cycle"
assert not (directory / 'capture-overflow.json').exists(), "Captured output exceeded the gate limit; inspect its logs"
summary = {"screenshots": len(screenshots), "logs": len(logs), "logBytes": sum(path.stat().st_size for path in logs), "crashes": len(list(directory.glob('*-crash-*')))}
(directory / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
print('Verified Gala uploads:', summary)
PYREPORTS
then
  echo "Gala capture verified."
else
  record_failure "Gala capture"
fi
exit "$GATE_FAILED"
