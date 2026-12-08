# Past appointments to review

User request: implement the proposed features one at a time in priority order.
This unit closes the first gap: unfinished appointments must remain discoverable
when their scheduled day passes. The supplied request authorizes this feature;
routine UI and implementation choices are settled here using existing patterns.

## Design

Schedule's Scheduled segment includes every appointment without a completed
Visit. Show past dates in a separate “Past appointments to review” section before
upcoming work, oldest first, with the original date and truthful existing state.
Keep service filtering consistent across both groups. Completed stays unchanged.
Refresh on foreground, calendar/time-zone/day changes, and the local midnight.

Appointment detail offers Record Work (existing Start Visit), Resume Visit,
Reschedule (existing editor), and explicitly confirmed Cancel Appointment.
Cancellation removes the scheduling record through the existing photo-aware
record-deletion transaction. Recorded Visit/work/photo/invoice history remains;
there is no retained cancellation status or automatic no-show classification.
The ordinary editor retains its explicit date/time selection and cancellation.

A new persisted status would require migration, sync and backend changes without
improving this requested recovery path. A third status segment would obscure the
review queue when opening Schedule. Reuse the current segment and transactions.

## Implementation and validation

1. Add regression coverage that fails when an unfinished appointment disappears
   at the local midnight, including daylight-saving boundaries.
2. Load all incomplete appointments, partition their sections into review and
   upcoming work, and add native review actions to Appointment Detail.
3. Cover service filtering, completion, rescheduling, explicit removal and fresh
   context reads; exercise actions and persistent relaunch in UI tests.
4. Run focused tests serially on iOS26.5, minimum-OS focused checks, catalog
   compilation, then review the complete diff. Record evidence below.

No schema, backend, dependency, billing, app-version, Git publication, or other
recommended feature changes belong to this unit.

## Results

Baseline: clean `main` at `0cdb612a839adfd4dc1ea1b8aa02ab1c08e72d66`.
The active repository is `/Users/prometheus/Desktop/Folders/FarrierFlow`.

- RED: the original query failed both past-appointment regressions; one existing
  Schedule test passed. The failures specifically showed the missing rows after
  the local midnight.
- Focused iOS26.5: 74 tests in five suites passed (106 expanded parameterized
  executions), zero failures, exit0. Covers Schedule, Appointment Detail and
  Editor, Today, and user-controlled deletion with preserved work/photos/invoices.
- Schedule UI: the initial run was interrupted after diagnosing a Section
  identifier inherited by every review row. Removed that identifier. A missed
  segment tap was independently checked with native simulator interactions;
  tests now verify selection using the existing bounded press/wait pattern.
- The next 12-case Schedule run passed all nine existing cases and the new AX
  layout case. Two new cancellation tests reached the confirmation but failed
  on nested native alert-button wrappers. Their selectors now use the existing
  first-match pattern. That run exited65; its simulator diagnostic collection
  was stopped after the tests completed and their failures were understood.
- Final iOS26.5 gate: 928 passed, zero failed, one skipped, exit0: 925 unit tests
  plus all three recovery UI cases. The skipped unit test is
  `restoredPhotoUsesCompleteProtectionOnPhysicalDevice`, which requires an iPhone.
- Final iOS18 gate: 928 passed, zero failed, one physical-device-only test skipped,
  exit0, with the same full unit suite and three recovery UI cases.
- Final iOS26.5 layout gate, using the final compiled app without rebuilding:
  largest-text Dark Mode recovery test passed, exit0. Screenshots confirm a
  complete one-line Reschedule label and the existing destructive color for
  Cancel Appointment; all recovery actions meet the 44pt minimum.
- Manual iOS26.5 check, isolated test store: opened a past Oct22 appointment with
  app clock Oct23; chose Reschedule, selected Oct24 in the native calendar and
  saved. Once native sheet dismissal settled, detail showed Oct24, ordinary
  Start Visit, and no review actions. Relaunched the same store, filtered Trim,
  and verified the appointment under the future “Saturday, October 24, 2026”
  section while the two remaining past appointments stayed in review.
- Catalog strict JSON/duplicate-key validation and xcstringstool dry-run passed.
  Final diff audit and `git diff --check` passed. No schema, cloud contract,
  dependencies, version, pricing or billing changed.
- Task app stopped and task simulator shut down after manual verification.
  No task-owned build, test, watcher, log stream or development server remains.

Tests run serially, one simulator destination and one worker, using the installed
`iPhoneSimulator27.0` SDK and iOS26.5/iOS18.0 runtimes. Test compilation builds the
app and both test targets; no duplicate clean/build or package installation is
needed. Existing AppWorkflowActions closure-comparison and App Intents extraction
warnings are outside this change.

Commands use this common prefix, with the explicit destination, selection and
result bundle listed below:

```sh
xcodebuild test -project FarrierFlow.xcodeproj -scheme FarrierFlow \
  -derivedDataPath .derivedData/release-sync \
  -parallel-testing-enabled NO -maximum-parallel-testing-workers 1
```

- Focused: destination `platform=iOS Simulator,id=B0549D0D-FF80-4C6B-BE64-1D66CD676D63`;
  `-only-testing:FarrierFlowTests/ScheduleModelTests`,
  `AppointmentDetailModelTests`, `AppointmentEditorModelTests`, `TodayModelTests`,
  `UserControlledDeletionTests` (each with the same `FarrierFlowTests/` prefix);
  result `output/past-appointments-review/focused.xcresult`.
- Schedule UI: same destination; `-only-testing:FarrierFlowUITests/ScheduleRowUITests`;
  result `output/past-appointments-review/ui26-fixed.xcresult`.
- Final26: same destination; `-collect-test-diagnostics never`;
  `-only-testing:FarrierFlowTests` and the three new ScheduleRowUITests:
  `testPastAppointmentsRemainReviewableAndCancellationPersists`,
  `testPastAppointmentRecordWorkResumesAfterRelaunchAndRemovalKeepsWork`,
  `testPastReviewAtLargestTextInDarkModeKeepsRecoveryActionsReachable`;
  result `output/past-appointments-review/final26.xcresult`.

- Final18: same selections as Final26, destination
  `platform=iOS Simulator,id=11EABFF8-E255-42EE-9CBC-475D2949623C`;
  result `output/past-appointments-review/final18.xcresult`.
- Final layout: `xcodebuild test-without-building` with the same common options,
  iOS26.5 destination, `-collect-test-diagnostics never`, and only
  `FarrierFlowUITests/ScheduleRowUITests/testPastReviewAtLargestTextInDarkModeKeepsRecoveryActionsReachable`;
  result `output/past-appointments-review/layout26.xcresult`.
- Catalog: `xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings
  --dry-run --output-directory "$task_catalog_dir"`, where `task_catalog_dir` is
  a unique temporary directory removed afterward. Python `json.loads` with a
  duplicate-rejecting object-pairs hook also passed.
- Manual check: `simctl launch` with an isolated `FARRIERFLOW_UI_TEST_STORE` and
  fixed `FARRIERFLOW_UI_TEST_NOW`, AXe native control interactions and UI
  hierarchy checks, `simctl terminate`, then `simctl shutdown`. Evidence includes
  `manual-saved-detail-fresh.json` and `manual-after-relaunch-schedule.json/png`.

Generated evidence stays ignored under `output/past-appointments-review/`.
Implementation and validation finished without Git publication. On December 8, the user separately authorized committing and pushing the completed appointment-review work. App-version, backend and release changes remain outside that publication.
