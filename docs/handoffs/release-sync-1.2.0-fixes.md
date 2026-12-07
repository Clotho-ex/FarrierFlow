# Release deletion fixes — November 27, 2026

Subsequent authorized deployment and build-10 status are recorded in
[`release-sync-1.2.0-deployment.md`](release-sync-1.2.0-deployment.md).
The implementation-only status below describes the checkpoint before deployment.

## Scope and release status

Local, uncommitted changes based on `main` / `72350a9`. No commit, push,
deployment, metadata publication, phone installation, or real cloud-account
deletion was performed. The frozen uploaded build 9 is unchanged. A new binary
will need the next unused build number before upload.

These fixes do not establish real Apple-grant deletion or independent-device
restoration acceptance. Keep the owner's existing Production backup intact.

## Implementation

- `/request-manual` accepts an explicit deletion request from a live authenticated
  solo-owner session when fresh Apple verification is unavailable. Only the
  server can queue the job. It retains the existing receipt identity and sync
  fence. The normal route still verifies fresh Apple identity, nonce and grant.
- A durable `manual_apple_revocation` flag distinguishes manual Apple access
  removal from successful programmatic revocation. Manual jobs complete Storage,
  record and Auth cleanup without falsely setting `apple_revoked`. Existing
  automatic jobs keep their original mode and revocation/retry behavior.
- `ff_deletion_context` resolves or initializes the authenticated owner's
  workspace independently of the local sync journal. It shares bootstrap's owner
  lock and checks the Apple owner identity. It uploads no business records and
  registers no device. A new workspace retains the supplied invoicing device ID
  so cancelling deletion does not break subsequent ordinary bootstrap.
- The client verifies returned account/workspace identity before binding.
  Preliminary lookup leaves synchronization running; actual preparation saves
  its receipt and stops synchronization before submission. Cancellation and SDK
  sign-out invalidate late lookup responses. Ambiguous receipts survive relaunch
  and can retry from a fresh local store without changing their operation ID.
- The native sheet keeps Continue with Apple, adds Apple's subscription manager,
  and offers Delete Using This Session with a separate destructive confirmation.
  Pending/completed states link to Apple access-removal instructions and explain
  processing cadence, local retention and separate Apple billing.
- The app privacy manifest declares linked cloud collection for App
  Functionality, without tracking. Publication candidates are
  `docs/release/privacy-policy.md`, `1.2.0-app-privacy.md`, and
  `1.2.0-submission.md` (release notes, review notes, and support FAQ).

## Deployment order — requires separate authorization

1. Apply `supabase/updates/deletion_manual_revocation.sql` and then
   `supabase/updates/deletion_unbound_context.sql` to the selected backend.
2. Deploy the six-file `delete-cloud-account` function. Recheck installed source,
   RPC grants, owner isolation, leases and the existing private retry scheduler.
   No new secrets, rotation, billing or authentication-provider changes are needed.
3. Publish the revised privacy policy and the support section with the actual
   `backup-sync` anchor; reconcile and publish App Store privacy declarations.
   Check the new age-rating questions in Apple's current questionnaire. The
   prior CLI could not expose those fields and the web privacy session needed 2FA.
4. Create and inspect the replacement Release artifact with a new build number,
   update What's New and App Review notes, and complete disposable-account
   deletion plus fresh-install restoration/photo integrity acceptance before
   public release. Do not use the owner's Production backup for deletion tests.

Old clients' normal Apple request path remains compatible with the additive SQL
and worker flag. Deploy the backend before exposing the new client's manual or
unbound-context paths. A manual request does not downgrade an already queued
automatic-revocation job.

## Validation evidence

- Node deletion suite: 26 passed. New request/worker regressions were observed
  failing before implementation.
- Six candidate SQL suites passed in rollback-only Development transactions:
  worker, deletion readiness, retry leases, scheduler, manual revocation and
  deletion before bootstrap. A final readback confirmed the new functions and
  column were absent afterward. Production was not modified.
- Python Release configuration regressions: four passed.
- Swift regression cycles cover manual-session submission, owner/context
  validation, no-journal deletion, cold receipt retry, cancellation, observed
  sign-out and continued sync after failed preparation. Each changed behavior
  was exercised against its failing predecessor before its fix.
- Full iOS 26.5 unit suite: 925 passed, zero failures, one existing physical-device
  photo-file-protection readback skipped on Simulator.
- Focused iOS 26.5 UI suite: three passed, including manual confirmation in Light
  and Accessibility XXXL Dark. Independent screenshot review found no clipping or
  overlap. Native dialog queries and already-completed job timing were corrected
  after their first automation failures.
- The first full unit run exposed three pre-existing workflow-test failures.
  A clean archive of baseline `72350a9` reproduced all three. Two appointment
  tests now verify preserved/detached visit history; the horse-history fixture
  explicitly records a performed service before completing the visit. No product
  workflow code changed for those test corrections.
- Full iOS 18 unit suite: 925 passed, zero unit failures, the same physical-device
  file-protection check skipped. All three focused UI flows passed. The manual
  flow was rerun after correcting its scroll condition: on iOS 18, a partially
  visible large-text row could report itself hittable while its center was below
  the bottom safe area. The corrected test reveals the complete row before tapping.
  Independent review cleared both iOS 18 Light and Accessibility XXXL Dark images.
- Optimized Release simulator build passed with SDK 27.0. Strict code-signature
  verification and the actual built-bundle Production configuration gate passed.
  The packaged privacy manifest matches source and contains all ten linked cloud
  collection categories. This is a simulator build, not a new distribution IPA.
- String Catalog JSON and privacy plist validation and `git diff --check` passed.
  Xcode's existing `@Entry` closure warning in `AppWorkflowActions.swift` remains;
  no unrelated application code was changed to silence it.
- Task-owned iOS 18 and iOS 26.5 simulators were shut down after verification.
  No task-owned test runner, watcher, development server or build was retained.

The initial Simulator launch failure was traced to 827 orphan helpers belonging
to an exited Cloudflare WARP app. Only those confirmed orphan processes were
terminated. Simulator then booted normally. No active app or network service was
stopped. A stalled supplementary failure-diagnostics collector was stopped after
the test failures had been captured and diagnosed; subsequent runs disabled
automatic verbose diagnostics while retaining test results and screenshots.
