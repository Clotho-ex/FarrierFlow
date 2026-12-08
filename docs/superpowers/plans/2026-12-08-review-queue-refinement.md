# Review queue refinement

User approved the three proposed improvements with “Okay implement this.”
Preserve the previously implemented, uncommitted past-appointment feature.

## Design

- Use a native DisclosureGroup with a localized numeric count. Default collapsed
  when matching upcoming appointments exist and expanded for a past-only list.
  Keep the farrier's explicit expand/collapse choice for the current screen
  session; never persist this UI preference in the business graph.
- Display Needs review for a past appointment without a Visit. Saved in-progress
  and completed Visit truth takes precedence. Other record projections keep
  their existing status contract when no review boundary is supplied.
- Add leading Record Work/Resume Visit and trailing Reschedule swipe actions to
  past rows. Disable full-swipe execution. Cancellation stays in detail with
  explicit confirmation. Native accessibility retains disclosure and actions.
- Carry quick-action intent through Schedule navigation to Appointment Detail.
  Load fresh truth and perform the entry action once, preserving existing editor
  cancellation, errors, completion-to-assistant, and relaunch flows. Never create
  a second Visit from a stale row or reopen completed work for editing.

## Changes and verification

Schedule model/row/route/detail files and their tests, existing deterministic
UI fixtures, string catalog, and the owning architecture paragraph. Reuse
existing SwiftUI components and transaction boundaries; no schema, backend,
dependency, billing or release changes. Git publication was authorized separately on December 8 after implementation and validation.

1. Watch the Needs review regression fail against the existing display.
2. Implement the disclosure, display status and one-shot quick-action routing.
3. Focused unit tests: ScheduleModelTests, AppointmentRowSummaryTests and
   AppointmentDetailModelTests, serially on iOS26.5.
4. Focused UI: mixed/past-only defaults, count/filter and expansion state,
   record/resume/reschedule swipes, safe cancellation, completion handoff,
   relaunch, and largest text in Dark Mode on26.5 plus minimum-OS coverage.
5. At the completed checkpoint, run required broader unit checks, inspect
   screenshots and full diff, validate the catalog and clean task processes.

## Evidence

- Baseline preserved under `output/past-review-refinement/baseline/` and
  `baseline.diff`. The original feature and its implementation record remain.
- Initial regression: the original past row displayed Scheduled instead of
  Needs review; behavioral RED failed once as expected. A test-only invalid
  localized-string overload was corrected before observing that behavioral RED.
- Focused unit run:18 tests in3 suites passed, zero failures, exit0.
- Initial native UI run: Record/Resume, close, completion handoff and relaunch
  passed. Three other tests hit a shared label identifier issue: native
  DisclosureGroup combined the inherited identifiers of separate title/count
  Text views. One localized counted Text label corrected it. The three affected
  UI tests then passed, zero failures, exit0.
- Final iOS26.5:928 unit tests plus5 UI cases passed, one existing physical-only
  test skipped, zero failures, exit0 (933 passed /934 total). Covers earlier
  cancellation/history/relaunch and accessibility detail flows, ordinary
  upcoming/completed Schedule navigation, plus automatic filtered defaults,
  filtered counts and explicit expansion retention.
- All4 new UI cases passed on26.5 across focused/final runs. Screenshots inspected
  for compact Light Mode, expanded Needs review rows, Dark Mode at accessibility
  XXXL, and native swipe controls. Full swipe alone performs no mutation.
- Final iOS18:928 unit tests plus all4 new UI cases passed, one existing
  physical-device-only test skipped, zero failures, exit0 (932 passed /933 total).
  The skipped test on both platforms is
  `restoredPhotoUsesCompleteProtectionOnPhysicalDevice`.
- Simulator/visual verification exercised every recorded path through the actual
  native controls and persistence; screenshots were inspected on both platforms,
  including Dark Mode at accessibility XXXL. Previous cancellation/history and
  ordinary Schedule behaviors remain covered on26.5.
- Final diff audit found no unresolved in-scope findings. Catalog and diff checks
  passed. Task app/test processes exited; task simulators are shut down. No
  watcher, development server or log stream was started.

## Reproduction commands

Common test options, executed serially with one destination/worker:

```sh
xcodebuild test -project FarrierFlow.xcodeproj -scheme FarrierFlow \
  -derivedDataPath .derivedData/release-sync \
  -parallel-testing-enabled NO -maximum-parallel-testing-workers 1 \
  -collect-test-diagnostics never
```

Primary destination: `platform=iOS Simulator,id=B0549D0D-FF80-4C6B-BE64-1D66CD676D63`
(iPhone17e, iOS26.5). Minimum destination:
`platform=iOS Simulator,id=11EABFF8-E255-42EE-9CBC-475D2949623C`
(iPhone16Plus, iOS18.0). Installed compiler SDK is `iPhoneSimulator27.0`.

- Focused: `-only-testing:FarrierFlowTests/ScheduleModelTests`,
  `-only-testing:FarrierFlowTests/AppointmentRowSummaryTests`,
  `-only-testing:FarrierFlowTests/AppointmentDetailModelTests`;
  `-resultBundlePath output/past-review-refinement/focused.xcresult`.
- New UI selections, each under `FarrierFlowUITests/ScheduleRowUITests/`:
  `testReviewSummaryKeepsUpcomingWorkVisibleAndRemembersExpansion`,
  `testReviewSwipeRecordsResumesAndKeepsCompletionHandoff`,
  `testReviewSwipeReschedulesAndCollapsesRemainingBacklogAfterRelaunch`,
  `testCountedReviewAndSwipeAtLargestTextInDarkMode`. Initial result `ui26.xcresult`;
  corrected three-case result `ui26-fixed.xcresult`, under the same output folder.
- Final26: `-only-testing:FarrierFlowTests` plus the summary/defaults UI case and
  `testPastAppointmentsRemainReviewableAndCancellationPersists`,
  `testPastAppointmentRecordWorkResumesAfterRelaunchAndRemovalKeepsWork`,
  `testPastReviewAtLargestTextInDarkModeKeepsRecoveryActionsReachable`,
  `testPopulatedScheduleShowsRealPlansStatesAndOwnersAfterRelaunch`, each under
  the same UI prefix; result `output/past-review-refinement/final26.xcresult`.
- Final18: `-only-testing:FarrierFlowTests` plus all4 new UI cases listed above;
  result `output/past-review-refinement/final18.xcresult`.

Catalog strict JSON/duplicate-key checks passed. `xcrun xcstringstool compile
FarrierFlow/Resources/Localizable.xcstrings --dry-run --output-directory
"$task_catalog_dir"` passed using a unique temporary directory, removed afterward.
`git diff --check` passed. No clean build, dependency install, production action,
commit or push was performed during implementation. The user subsequently authorized committing and pushing this completed work on December 8. Final process and diff audits passed.
