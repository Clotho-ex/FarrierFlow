# Follow-up refinement — December 8, 2026

The user approved the recommended first two refinements: compact rows with relative timing, and an explanation when a past follow-up suggestion opens a draft with a new proposed start. Same-barn selection and additional lookahead windows remain deferred. The existing uncommitted follow-up implementation is preserved; this change adds no scheduling/eligibility, persistence-schema, backend, dependency, subscription or release changes.

## Implementation

- Follow-up rows show calendar-relative timing beside the exact suggested date: “Suggested 5 days ago,” “Suggested today,” or “Due in 3 days.” Last service and the saved interval share one secondary line. Existing spacing tokens keep normal-size rows compact, with unrestricted wrapping at accessibility sizes. Dates and day/week plurals use the String Catalog.
- `FollowUpTiming` counts local calendar days instead of elapsed 24-hour periods, so midnight and daylight-saving transitions remain correct. Existing day-boundary and foreground refresh behavior updates the labels.
- The immutable appointment seed retains the original suggested start only when the existing start suggestion replaces a past time. The ordinary appointment form displays that original date/time and asks the farrier to review the new start before saving. The context survives edits/reloads and is removed when its horse/location is no longer selected. It does not depend on when the editor happens to be constructed. Future and ordinary assistant seeds retain their prior presentation.
- The existing fresh booking/service/interval/location save guard and normal editable appointment behavior remain intact.

## Verification

Evidence: `output/follow-up-refinement/`. Used installed SDK27.0, existing DerivedData, one simulator/worker and serial tests with automatic diagnostic dumps disabled.

Behavioral RED on iOS26.5: both new native regressions failed on the old UI, respectively because the original-date explanation and relative timing were absent. No compilation failure was substituted for this behavioral evidence.

Focused iOS26.5 command:

```sh
xcodebuild test -project FarrierFlow.xcodeproj -scheme FarrierFlow \
  -destination 'platform=iOS Simulator,id=B0549D0D-FF80-4C6B-BE64-1D66CD676D63' \
  -derivedDataPath .derivedData/release-sync -parallel-testing-enabled NO \
  -maximum-parallel-testing-workers 1 -collect-test-diagnostics never \
  -only-testing:FarrierFlowTests/FollowUpTimingTests \
  -only-testing:FarrierFlowTests/UnbookedFollowUpsModelTests \
  -only-testing:FarrierFlowTests/AppointmentEditorModelTests \
  -only-testing:FarrierFlowTests/NextAppointmentAssistantModelTests \
  -only-testing:FarrierFlowUITests/UnbookedFollowUpsUITests \
  -resultBundlePath output/follow-up-refinement/focused26.xcresult
```

Exit0: **64 passed, zero failed/skipped** (59 logical model tests, five UI tests). The added coverage checks local midnight, spring/fall DST, singular/plural relative labels, past/today/future seed context, later editor construction, editing/reloading, deselection/reselection, exact dates, the original-date explanation and unchanged future starts. Existing duplicate-booking, cancellation, save/relaunch and empty-schedule checks pass.

Final iOS18.0 command:

```sh
xcodebuild test -project FarrierFlow.xcodeproj -scheme FarrierFlow \
  -destination 'platform=iOS Simulator,id=11EABFF8-E255-42EE-9CBC-475D2949623C' \
  -derivedDataPath .derivedData/release-sync -parallel-testing-enabled NO \
  -maximum-parallel-testing-workers 1 -collect-test-diagnostics never \
  -only-testing:FarrierFlowTests \
  -only-testing:FarrierFlowUITests/UnbookedFollowUpsUITests \
  -resultBundlePath output/follow-up-refinement/final18.xcresult
```

Exit0: **948 passed, zero failed, one existing physical-device-only photo-protection skip**, 949 total (944 logical unit tests including the skip, plus five UI tests). Existing model-checksum diagnostics and the deliberate save-permission failure exercise remain known baseline test output. No introduced test failure occurred in the GREEN runs.

Native iOS26.5 and iOS18.0 Light and largest-text Dark screenshots inspected. All three sample follow-ups and the footer now fit at normal text size; the relative and exact dates remain readable. The past-date draft clearly displays the original date/time and the explanation in ordinary Form rows. Accessibility text wraps naturally and remains scrollable; native button labels retain their complete text.

The String Catalog compiled successfully with `xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings --output-directory output/follow-up-refinement/catalog`. Six new catalog entries were added, with singular/plural handling for days and the combined week interval. Strict JSON/duplicate-key/preserved-entry checks, tracked/untracked whitespace, scoped-path and final diff audits passed. All prior catalog entries and unedited baseline paths are unchanged. Both simulators are shut down; no task-owned app, runner, xctest or xcodebuild process remains.

No commit, push, physical-device run or external service change.

## Publication — December 9, 2026

The user explicitly authorized committing and pushing the completed follow-up feature and refinements before appointment-message implementation. The published unit includes these reviewed source, test and documentation changes; generated evidence and the local workflow ledger remain excluded.
