# Polish corrections — December 5, 2026

Status: implementation and local verification complete. Task simulators and build/test processes are cleaned up. No commit, push, upload or release.

## Changes

- VisitEditorView uses the existing primary-text token for Unsaved Changes, retaining the amber background and all draft/save behavior. Calculated contrast is 14.53:1 in Light Mode and 10.99:1 in Dark Mode.
- Optional Pro expands Restore Purchases, Terms and Privacy label content shapes to at least 44 pt. Framing the label itself makes the expanded region tappable. Copy, URLs, purchase/restore logic and layout hierarchy are preserved.
- A native UI regression checks all three controls at default text size and confirms Done returns to Today.

## Validation

- Before the fix, the regression failed once with five expected size assertions. Evidence: output/polish-fixes-2026-12-05/red.log/.xcresult.
- iPhone 17e / iOS 26.5: all 15 SubscriptionFlowUITests passed, including target bounds, purchase/cancel/failure/restore, loading/outage free access, dismissal/relaunch and largest-text Dark Mode invitation. green-ios26.log/.xcresult.
- iPhone 16 Plus / iOS 18.0: 2 focused cases passed, covering default-size footer targets and purchase cancellation/free use. green-ios18.log/.xcresult.
- Every Xcode log starts with its exact invocation. Runs reuse .derivedData/release-sync, Debug, disabled parallel testing, one worker and one ordinary simulator destination at a time.
- Fixed-build visual check confirms the badge now has clearly readable dark text on amber, without layout changes. Evidence: output/polish-fixes-2026-12-05/visit-unsaved-light-fixed.png.
- Fixed-build Pro footer: Restore Purchases 138.7×44 pt; Terms and Privacy 44×44 pt, with balanced layout and no clipping. Done returns to Today. Evidence: output/polish-fixes-2026-12-05/upgrade-normal-footer-fixed.json and .png. Synthetic draft explicitly discarded; app stopped, assigned simulators shut down, no task-owned build/test/log process remains.
- Scoped diff reviewed; non-task historical tracked diffs match the initial baseline byte-for-byte; git diff --check passes. Baseline snapshots and task.diff are retained under output/polish-fixes-2026-12-05/.

No business rules, billing configuration, backend, schema, dependency, authentication or persistence logic changed.
