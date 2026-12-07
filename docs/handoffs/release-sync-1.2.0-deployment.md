# FarrierFlow 1.2.0 deployment — updated December 1, 2026

**Current status:** the user subsequently authorized review submission. Build
11 was submitted at 00:46 Europe/Istanbul on December 1, and Apple reports
**WAITING_FOR_REVIEW**. Manual release remains selected. See
[the submission receipt](../release/1.2.0-build-11-review-submission-2026-12-01.md).

## Earlier December 1 upload/check checkpoint

Build **11** now contains the validated local fixes and is uploaded, VALID and
attached to version 1.2.0. Submission checks are complete with no blockers;
privacy, agreements and regulations/permits were checked in signed-in Safari.
The store listing, seven screenshots and review notes are unchanged. No review
submission, public release, commit or push was performed. See
[the build 11 checks](../release/1.2.0-build-11-submission-checks-2026-12-01.md).
This supersedes replacement-upload-pending notes in the historical checkpoints
below. The physical photo-run waiver remains NOT RUN.

## November 27–30 deployment and acceptance history

The user authorized Development deployment, live verification, Production backend
deployment, privacy publication and preparation of the replacement release build.
No commit, push, App Review submission or public app release was performed.

Current website status: **published and verified**, deployment
`dpl_9Pu3rqqy5FNYT9CBoAA4F1doLkS1`, Production alias
https://farrierflow.vercel.app/ (November 27, 2026). Earlier blocked checkpoints
below are historical. Apple privacy declarations were published and verified
on November 28, 2026, and both new age-rating answers were saved and read back.
Clean simulator restoration of all 33 records and the original photo passed on
November 30, 2026. Cold relaunch preserved local data but returned Backup & Sync
to sign-in. The automatic notification sign-out path is now fixed locally and
covered by isolated regression tests; the App Store Connect build 10 does not
contain this fix. The fixed Release bundle was installed in place into the
simulator, but the first updated launch still invalidated its session (see the
checkpoint below). A subsequent clean borrowed physical iPhone test passed
native session persistence across a cold relaunch under its existing Apple ID
and a separate new FarrierFlow account. Synthetic profile backup, real native
test-account deletion/local retention and physical photo-file protection tests
also passed. End-to-end photo upload/deletion on that phone was not exercised
because further editing requires Pro; no subscription was started. The fixed
local app still needs a replacement App Store upload before distribution.

## Deployed backend

| Project | Manual revocation migration | Unbound context migration | Edge version |
| --- | --- | --- | --- |
| Development `xufledziawaapvrifbfv` | `20261127151422` | `20261127151426` | 6 |
| Production `msyoovsdvvjjifrzzzbq` | `20261127152005` | `20261127152011` | 7 |

Both projects received `deletion_manual_revocation.sql`, then
`deletion_unbound_context.sql`, then the six-file `delete-cloud-account` function.
Downloaded function contents exactly matched the reviewed local source. Existing
internal authentication is retained (`verify_jwt=false` was already required for
worker and post-account-removal receipt requests). The manual queue RPC remains
service-role-only. Context lookup is authenticated-only. The private retry
scheduler remains active every minute.

Production had one workspace, 33 records and one photo before and after deployment.
Record fingerprint `a204f032c343bf5be7e2163951ec5b3b` and Storage metadata fingerprint
`a9008a39f59928339f357b02e09bf0ee` matched exactly. No deletion job was queued against
Production, and no owner account or backup was deleted. Unauthenticated manual
deletion and worker requests were rejected with HTTP 401.

## Live Development verification

Two disposable, randomly named Auth accounts were created through the admin API.
Auth issued real password sessions. Synthetic Apple identity rows were added only
to those two Development fixtures to exercise the owner predicate. These fixtures
are not evidence of native Sign in with Apple or real Apple token revocation.

- A deletion context was resolved before bootstrap, without uploading business
  records. Subsequent bootstrap retained the same designated invoicing device.
- Seven synthetic business/horse/visit/photo records were pushed through the
  authenticated sync API; an exact retry returned the same receipt.
- An independent Auth session and device restored all seven records from cursor
  zero and downloaded the original 795-byte JPEG. SHA-256 matched both the uploaded
  bytes and manifest: `7c6e9ad4d0cf244498360a90f023a3e60c4522d5a55e3e16610cbbc312758638`.
- A foreign account could not pull the records, download the photo or request its
  deletion. An unauthenticated deletion was also rejected.
- The authenticated manual request queued deletion and immediately fenced sync.
  The queued job had `manual_apple_revocation=true`, `apple_revoked=false` and no
  fabricated Apple token.
- The deployed scheduled worker removed the photo, manifest, records, workspace,
  sessions and Auth account. Its receipt reported complete without authentication.
- The second disposable account never bootstrapped or uploaded records. Context
  lookup and manual deletion completed through the same scheduled worker.
- Readbacks confirmed both fixture accounts/workspaces and all their records,
  photo objects, manifests and jobs absent. Two unlinked completion receipts remain
  intentionally, as designed. Temporary local API keys and test credentials were
  removed after verification.
- All six SQL contract suites also passed against the installed Development
  schema in rollback-only transactions: worker, readiness, retries, scheduler,
  manual revocation and unbound deletion.

Production security advisors reported private tables with RLS enabled and no
direct policies (intentional RPC-only access) and the existing disabled leaked
password protection warning. No RLS/authentication protection was weakened.

## Distribution artifact and App Store draft

- Source build number is now 10, preserving project formatting. No functional
  native source changed after the prior iOS 18/26.5 validation.
- Signed Release archive and App Store IPA export succeeded using SDK 27.0.
  Strict archive signature verification and the built app's Production
  configuration validator passed. The IPA contains all ten cloud privacy
  categories and its manifest exactly matches source.
- Artifact: `output/releases/1.2.0/FarrierFlow-1.2.0-10.ipa`.
- SHA-256: `560405f396983b922570ba7b724cc62958727cb8fe727d568e4e99728b21f362`.
- App ID `6800424289`; version ID `bf7ca046-786e-4d0a-a1a7-6b4496be4ce5`;
  build ID `cf54967b-265d-47f2-8a3e-ca7cce3be11f` is processed **VALID** and attached.
- The build's Uses Non-Exempt Encryption answer is false. Reviewed native crypto
  usage is system HTTPS, Security/CryptoKit nonce generation and SHA-256 integrity
  checks; server-side token encryption is not shipped in the app. Apple guidance:
  https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations
- What's New and App Review notes were applied and read back. Metadata validation
  had zero errors/warnings and its dry run changed only What's New. Existing
  description, title, subtitle and keywords were preserved.
- `asc validate --check-urls --deep` reported zero blocking API issues. It warned
  about two optional subscription promotional images and the expired Apple web
  session. This is not proof that privacy declarations are published.
- The version remains **PREPARE_FOR_SUBMISSION**, manual release, without a
  submission. Uploaded build 9 remains available and unchanged.

The staging helper's first dry run used its help example's version subdirectory;
this CLI required the canonical metadata root instead. Its next dry run checked
the currently attached build 9 rather than proposed build 10 for encryption.
Build 10's exemption was set directly, the verified build attached with the
documented lower-level API command, and validation rerun successfully against 10.

## Website preparation and initial access checkpoint

Checkout: `/Users/prometheus/.codex/worktrees/FarrierFlow-Website/codex-website-implementation`.
Its pre-existing changes were inspected and preserved. Updated only the privacy
page's app disclosures and the existing Backup & Sync support FAQ, plus the
corresponding test assertions. Website-specific disclosures remain intact.
The copy describes 1.2.0 without claiming the current App Store release has it.

Validation passed: 20 Vitest tests, two tracking tests, four static-export tests,
ESLint and the production static build. The `backup-sync` anchor, subscription
controls, manual Apple-removal instructions and linked cloud collection appear
in exported HTML. No website deployment was performed.

The Vercel connector listed no projects and returned 404 for the known project
`prj_7TETufarPXnFPpyeyctobPlymYnT` in team
`team_MdhI6JNBt6dVIk48LbPA3TZY`. The installed CLI had no saved credentials.
Browser fallback did not complete authorization; its Allow Access control stayed
disabled, and the alternate browser required login. Temporary Vercel login
processes/tabs were closed; no new connector permissions were granted.

## Remaining release gates

### Website deployment progress after verification

The user-provided fresh Vercel email code was accepted. The first deployment
`dpl_4eiSYi4jwSuGXcRnEEwn8z57zMS6` failed before aliasing because the static-only
ZIP omitted `package.json` while this existing project is configured as Next.js
(`NEXT_NO_VERSION`). The live site remained on the prior deployment.

A corrected `/tmp/farrierflow-release-source.zip` packages 27 tested source files,
including `app`, `components`, `lib`, `public`, existing configuration and the
unchanged dependency lockfile. It excludes credentials, dependencies, tests,
documents, build caches and output artifacts. ZIP size: 553,845 bytes.
The source ZIP was uploaded to the same existing FarrierFlow Production project
and deployment `dpl_9Pu3rqqy5FNYT9CBoAA4F1doLkS1` started successfully. Its pending
source drop ID is `681d16cf-4ebb-4909-a2fb-c00b653523ec`. No project framework,
build settings, Git connection or production dependency versions were changed.
The source build completed successfully and Vercel's project dashboard confirms
it is Ready and serving the Production alias. Live privacy and support routes
returned HTTP 200, contained the revised disclosures and deletion guidance, and
all ten referenced script/stylesheet assets on each route returned HTTP 200.
Sitemap and robots routes also returned HTTP 200. Browser navigation from privacy
to the support FAQ worked, as did expanding its deletion instructions. The mobile
viewport check at 390 × 844 showed wrapped FAQ text and no horizontal overflow
(document/client widths both 390). The temporary viewport override was reset.
Evidence: `output/releases/1.2.0/website-publication-verification.json`.

### Connection recovery update

The user explicitly instructed the agent to handle the Vercel connection itself;
do not ask again for deployment or connection permission. The plugin is installed
and enabled, but its `GET /v2/user` also returned 404. A native desktop-settings
fallback was refused by Computer Use for safety; that restriction was respected.

The agent subsequently signed into the correct `clotho-ex` Vercel account in
Chrome using its existing Google account session. The verified account email is
`yusufcanvar90@gmail.com`. The project dashboard loads and confirms the existing
Production deployment `BvosEzPKn5hw97u6Z731oRVYVFQ6`. An optional authenticator
onboarding screen was deferred using the site's offered Skip/Remind controls;
no existing authentication factor was removed or weakened. Fresh device-code CLI
authorization still showed a disabled Allow Access button, with both installed
CLI versions 67.0.0 and 50.28.0. Those temporary login processes were stopped.

Vercel's dashboard offers direct ZIP deployment. The tested `out` export was
zipped as `/tmp/farrierflow-release-website.zip` (41 files, 1,003,738 ZIP bytes).
The existing homepage text matches the live site. Shared-style comparison found
the relevant FAQ styles and otherwise additional generated, unused utility rules;
existing layout rules were preserved. Related pre-existing footer FAQ navigation
and already-live social-preview metadata remain included.

The ZIP was uploaded through the dashboard's supported paste-a-ZIP flow. The
review screen resolved exactly the existing FarrierFlow project and Production
target, and Deploy to Production was selected under the user's authorization.
Vercel then required step-up identity verification before creation of the
deployment. It sent a six-digit code to the verified Vercel email above. The
connected Gmail tool confirmed the message from `system@vercel.com` for the
`create deployment` action, but deliberately returned
`[one-time authentication code withheld]`. Do not try to circumvent that redaction.
The user was asked only for that authentication factor, not new permission.

Chrome tab `860120695` is marked for continuation at the code field on the
New Production Deployment page. Its pending drop ID is
`e0a554aa-aadb-478a-8451-e3e6a5a5c29f`. Enter the user-provided Vercel code and
verify completion, then read the live policy/support pages. If it expires, use
the visible Resend code control rather than replaying an old code.

The earlier Apple SMS code was rejected by Apple (HTTP 400, code `-21669`). A new
Apple SMS was requested and confirmed sent to the number ending 61; its secure
CLI prompt was session `66426` (superseded). No new Apple code has been supplied yet. Keep
Vercel email verification and Apple SMS verification distinct.

1. Website publication is complete. The canonical policy and support FAQ are live;
   the effective date matches November 27, 2026. No Git commit or push was made.
2. Finish Apple web authentication with the user-supplied SMS code. The user
   requested another code; Apple confirmed a fresh SMS to the number ending 61.
   Pull and reconcile actual privacy tuples before applying the ten linked cloud
   categories, preserve existing provider declarations, publish and read back.
   Check Shared Location and Dating and Relationships in Apple's web questionnaire;
   the public API response still omits those fields.
3. Connect/unlock a test iPhone and identify a disposable Apple account. Xcode still
   reported the known physical iPhone unavailable. Native Apple authorization,
   programmatic Apple revocation, fresh-device local restoration/offline photos
   and physical-device file protection remain unverified. Never delete the owner's
   Production backup for acceptance testing.
4. Recheck readiness after those gates. App Review submission/public release has
   not been performed.

All builds/tests completed and no task-owned build runner, simulator or development
server was retained. The Apple secure verification prompt remains intentionally
waiting for the requested user-supplied code while this task is active.

After website publication, Apple web authentication was restarted and a fresh SMS
was confirmed sent to the number ending 61. Current secure prompt: exec session
`94874`. The user has been asked for that Apple code. Earlier Apple sessions are
closed. The physical iPhone still appears unavailable to Xcode.

## Apple authentication follow-up

The latest user-supplied Apple SMS code was submitted to session `94874`. Apple
rejected phone verification with HTTP 403 and the CLI exited; no Apple prompt or
background CLI remains running. `asc web auth status` confirms authenticated=false
and passwordStored=true. No privacy declaration mutations or publication occurred.

Switched to Chrome's normal Apple sign-in at the app's App Privacy page. The new
task tab is `860120702`, browser `3`, session “Apple privacy publication”. The
correct Apple account `yusufcanvar0@gmail.com` is entered, and Apple is now at the
password/passkey step. Chrome offers a matching saved credential, but selecting it
did not fill the password or enable Sign In. Do not repeatedly request SMS codes
through the unchanged failing CLI flow or bypass credential/2FA protections.
The user will be handed the sign-in tab to complete authentication directly;
resume the already-authorized privacy declaration reconciliation and publication
in that authenticated browser afterward. Preserve current provider declarations,
add the ten linked App Functionality cloud categories without tracking, and
verify published state. Also finish the two age-rating questions omitted by the
public API. App Review submission remains outside the actions performed.

## Apple publication completed — November 28, 2026

At the user's request, the sign-in page was opened in a new Safari tab. The user
completed sign-in and explicitly requested continuation of the declarations.
The current App Privacy route is
`https://appstoreconnect.apple.com/apps/6800424289/distribution/privacy`.

Published all ten cloud data types as linked to identity, App Functionality,
no tracking. Preserved provider uses: Purchase History (Analytics and App
Functionality), Product Interaction and Other Usage Data (Analytics), and
Advertising Data (Analytics and Developer's Advertising or Marketing), all
unlinked. Device ID retains Analytics, adds App Functionality, and is linked
because cloud device IDs identify the owner's workspace. Apple's questionnaire
has one linkage answer for the data type, so separate anonymous analytics IDs
cannot receive a different per-purpose linkage answer in this UI.

After a full reload and later revisit, App Store Connect showed Published by
Yusufcan Var, all 14 distinct types, ten linked entries and no unfinished setup.
Product Page Preview Details confirmed the category grouping. The existing
canonical Privacy Policy URL was retained.

Also completed Shared Location = No and Dating and Relationships = No in the
web age-rating questionnaire. Retained every existing answer and the 4+
calculated rating, saved, reloaded, reopened and verified both No selections.
Safari is left on the published App Privacy page. No credentials or session
cookies were exported, and no new CLI authentication process was started.

The earlier authentication blocks and pending publication instructions above
are historical. Remaining acceptance: fresh native Apple authorization and
programmatic revocation, independent physical-device restoration/offline photos,
and the physical-device file-protection check using disposable data/account.
The owner's Production backup must remain intact. Version 1.2.0 remains Prepare
for Submission; no App Review submission or public app release was performed.

## Clean simulator restoration started — November 29, 2026

The user authorized restoration of the existing Production backup into a clean
simulator and explicitly prohibited deleting anything on the phone or Production
account. No account-deletion test is authorized against that owner account.

The Release simulator app compiled, passed `scripts/validate-release-sync.py`
for Production `msyoovsdvvjjifrzzzbq`, and was installed and launched successfully
as version 1.2.0 build 10. No source changes or new build were needed after the
interrupted build call; its compiled artifact was reused.

The first new iOS 27 simulator (`439263D5-2B45-40F7-BFF3-FC54EEEF26F4`) stalled
before app installation. The simulator runtime bridge was unresponsive across
boot/install/control requests. Task-owned hung installers, diagnostic helpers,
and runtime processes were stopped, then CoreSimulatorService was restarted.
No simulator was erased. A new iOS 26.5 simulator
`64BA7928-94F6-4DF3-85AE-4CA22FCA6EE6` is now the only booted simulator. Its boot
monitor reported Data Migration Failed after progressing through system
migrators, but SpringBoard and app installation/launch/UI subsequently worked.
The initial two XcodeBuildMCP taps had no effect while Device Hub selected the
stopped iOS 27 instance. Selecting the correct iOS 26.5 device and using its
native accessibility controls successfully opened the restore sheet.

Current handoff: Device Hub shows **FarrierFlow Restore iOS 26.5**, with simulator
Settings at Apple Account → Sign in Manually → Email or Phone Number. FarrierFlow's
initial **Restore My Business** → **Sign in with Apple** requested this prerequisite
system-account sign-in. The user has been asked to complete Apple verification
locally with the same Apple identity as the backup, then reply Signed in. No
password, session cookie or token was extracted. No placeholder business profile,
subscription purchase, business edit, invoicing takeover or cloud deletion was
performed. Restoration and photo-download acceptance are still pending.

Production baseline and pre-auth readback are identical:

- 1 workspace, 1 Auth user, 33 live records, 3 commits, revision 3.
- 1 registered sync device; invoicing device
  `47a4b333-12f1-4045-9a44-a88f8f7651ed`, generation 1, deleting=false.
- 1 original photo in bucket `farrierflow-photos`, 1 manifest entry;
  1,747,955 bytes, SHA-256
  `dde093f99ff11da6e1afef53f9a3c5f4d8fd1d312b22f2568ef9d54d95aec80c`.
- Records fingerprint `d0b1079829d821b4787ea62288a3dd93` using ordered
  workspace ID + record ID + kind + fields + revision concatenation.
- Storage fingerprint `508932c339976b91867ebf6211a4acba` using ordered
  object ID + name + metadata concatenation. These fingerprint formulas differ
  from the earlier deployment checkpoint; compare only like-for-like readbacks.
- Zero deletion jobs. The first storage query accidentally used `hoof-photos`;
  its zero count was a wrong-bucket query, corrected to the source's exact
  `farrierflow-photos` bucket. No Storage object was changed or deleted.

The simulator and Device Hub are intentionally left open for user authentication.
Task-owned runtime log streams were stopped; no build, installer, test runner or
diagnostic process remains necessary. Phone installation/data were not touched.
Next: finish simulator Apple sign-in, return to FarrierFlow and complete native
Sign in with Apple, verify all records and original photo checksum, relaunch and
offline viewing, and compare Production business-data fingerprints. Bootstrap may
register this additional simulator device; do not take over invoicing.

## Simulator restoration verified — November 30, 2026

The user completed simulator Apple Account sign-in and FarrierFlow authorization.
The Settings authentication failure encountered beforehand was HTTP 503 from the
Apple authentication path, followed by an HTML/property-list parse error
(`AKAuthenticationError -7005`). Simulator Safari loaded both apple.com and
account.apple.com successfully; no Mac network/proxy/VPN settings were changed.

Successful restoration evidence:

- Actual local business entities: 33; all 33 sync identifiers exactly match the
  acknowledged cloud baseline. Entity counts match Production by kind.
- Cursor 3, 33 baseline records, no pending upload and no conflicts. Reconstructing
  the server's ordered record-fingerprint formula from local baseline fields and
  revisions gives `d0b1079829d821b4787ea62288a3dd93`, exactly the Production value.
- Original local JPEG `05d3ac79-82b7-4cbd-8609-5c00de033541.jpg`: 1,747,955 bytes,
  SHA-256 `dde093f99ff11da6e1afef53f9a3c5f4d8fd1d312b22f2568ef9d54d95aec80c`,
  exactly matching the Production manifest. A matching verified photo receipt
  and lastPhotographCheck were persisted.
- Backup & Sync showed Everything is backed up, 33 records and 1 photo, while
  Another iPhone remained the designated invoicing device.
- Read-only navigation opened Recorded Work → Visit → Photos → full-size image.
  Restored invoice/work notes were visible without a subscription purchase.
- Cold stop/launch preserved the business entities, sync journal, original JPEG
  and checksum. No business records were created, edited or deleted during tests.
- Final Production readback still has 33 live records, 1 Storage photo, revision
  3, 3 commits, the exact baseline record/Storage fingerprints, zero deletion jobs
  and the original invoicing device/generation. Registration of the simulator
  increased device count from 1 to 2, the expected bootstrap change only.

Separate authentication regression observed: after cold relaunch, Backup & Sync
returned to Sign in with Apple and `backupSync.explicitlySignedOut` was true,
despite no user or agent Sign Out action. The exact root cause is unproven. Code
inspection narrows it to credential/identity validation, SDK refresh rejection
or revocation notification; SDK initialSession(nil) alone does not emit signedOut.
Do not classify this as fixed, or assume it is simulator-only. Initial metadata
restoration had also preceded the final reauthorization/photo download, so that
earlier incomplete photo state is not a separate proven Storage defect.

A diagnostic debugger was attached, but no credential-state expression, token
read, authentication call or app-state mutation was evaluated. It was detached
and the temporary provider-identifier lookup discarded when the user requested
no further sign-outs. Do not relaunch, sign in/out, or otherwise run authentication
actions again without fresh user direction. No source fix was made in this pass.

True network-disconnected viewing was not tested: the exposed Device Hub/simctl
controls did not provide isolated networking, and the Mac's network was left
unchanged. Local persistence and full image display are proven; offline-network
acceptance, persistent cloud authentication, physical file protection and real
disposable-account deletion remain separate open checks.

Task-owned log streams were stopped and debugger sessions detached. The simulator
and Device Hub remain open, preserving restored local data, in accordance with
the user's request for no more lifecycle/authentication actions. Phone data and
Production business backup remain intact. No review submission or app release.

## Session persistence fix — November 30, 2026

The user authorized a source fix while preserving the signed-in restored
simulator and phone. No owner app lifecycle or authentication action was taken
during this fix, and no Production data was changed.

RootView previously signed out unconditionally on Apple's credential-revocation
notification. It now requests credential revalidation. BackupSyncModel retains
an open native authorization challenge; CloudAccountSession immediately stops
sync and queues a fresh check before accepting any in-flight authentication
result. Canceling the native prompt also drains a pending credential check.
Explicit sign-out and deletion fences remain effective.

Read-only native logs at 01:15:11 reported a personal credential state followed
by a device-not-trusted REVOKED fallback with AKAuthenticationError -7084. The
exact callback delivered to FarrierFlow at that instant is not independently
proven. The existing authentication service retains the saved SDK/Keychain
session on a thrown verification error while denying sync, and still clears
credentials on confirmed revocation. No native trust or revocation check was
bypassed.

Regression tests first reproduced valid-session deletion, loss of Keychain
persistence, cancellation of an open native challenge and stale authentication
activation. Final focused tests use the real SDK and unique test Keychain
services with synthetic HTTP/authentication responses; no owner credentials
are used. Independent review found no remaining actionable findings.

Validation:

- Focused authentication/session/runtime suites: 50 passed, zero failures.
- Full unit suite on iOS 26.5: 929 passed, zero failures, one existing
  physical-device-only file-protection check skipped.
- Full unit suite on iOS 18.0: 929 passed, zero failures, the same check skipped.
- Release simulator build succeeded for arm64 and x86_64. The built-bundle
  Production configuration validator returned configured=true/errors=[] for
  `msyoovsdvvjjifrzzzbq`; strict codesign verification passed. This build was
  not installed or uploaded. The build reports an @Entry closure warning in
  unchanged AppWorkflowActions.swift and skipped App Intents metadata extraction
  because the app has no AppIntents.framework dependency; no build errors.
- Final diff whitespace check passed. Both isolated test simulators are shut
  down; no task-owned build, test runner or log stream remains running. The
  owner's restored simulator and Device Hub were preserved.
- Result bundles: `/tmp/farrierflow-session-green.xcresult`,
  `/tmp/farrierflow-session-all-26.xcresult` and
  `/tmp/farrierflow-session-all-18.xcresult`.
- Release build log: `/tmp/farrierflow-session-release-build.log`.

These checks prove the session-state and persistence behavior under controlled
credential results. They do not establish that Apple's simulator trust response
has changed. The owner simulator remains on its existing installed build; a
native cold-launch acceptance check of a replacement build has not been run.
The clean second-install restore remains passed for 33 records and the original
photo, using a simulator rather than a second physical iPhone. Disconnected
network viewing, physical file protection and real disposable-account deletion
remain unverified. No commit, push, build upload or release was performed.

## Fixed simulator installation: native persistence failed — November 30, 2026

The user explicitly authorized installing the fix into the existing simulator
and checking persistence after relaunch, while prohibiting Sign Out and phone
or Production account actions. This superseded the prior lifecycle restriction
only for the authorized simulator installation/relaunch test.

Before installation, the running app was connected: Everything is backed up,
33 records, 1 photo, with `backupSync.explicitlySignedOut=false`. Old and new
bundles had matching bundle/signing identifiers and simulator entitlement shape.
The validated Release bundle was installed in place without uninstall, erase,
reset, preference tampering or credential copying. Its installed executable
matches the freshly built executable.

The first updated launch failed session acceptance: the preference changed to
true and settled Backup & Sync showed Sign in with Apple / Continue Without
Signing In. No Sign Out button was tapped and no interactive authorization was
started. No second cold restart was attempted after this failure.

Read-only native logs at 02:02:56 show personal credential state 1 with no error,
then a device-not-trusted REVOKED fallback and AKAuthenticationError -7084. The
exact state/error pair delivered to the application callback was not captured.
The app log at 02:02:56.249 additionally reports: "Revoked Apple authorization
cleared locally; remote logout was not confirmed." This marker is emitted only
by AppleSignInService.clearRevokedSession, distinguishing credential/identity
validation cleanup from an SDK refresh-only failure. It confirms that the new
notification handler is not sufficient to resolve this native launch failure.
No revocation or authentication protection was bypassed.

The local container was relocated by the normal in-place installer, preserving
all 33 business entities and the acknowledged 33-record baseline, cursor 3 and
zero conflicts. Final SQLite integrity is ok, and the original photo SHA-256
remains `dde093f99ff11da6e1afef53f9a3c5f4d8fd1d312b22f2568ef9d54d95aec80c`.
Current local container is `CDFA9C23-0A1C-4AEA-B163-0B97A08A51FA`. No physical
phone operation, business edit, invoicing takeover or cloud-account deletion
was performed. No direct Production administration or data mutation command
was issued. The app's automatic local-session cleanup attempted a scoped
logout; its own log reports that remote logout was not confirmed.

The source-level notification regression tests remain passed, but the previous
local fix must not be described as a complete native session-persistence fix.
Further authenticated native acceptance cannot be completed from the now
signed-out simulator without fresh user-controlled authorization. The app is
left open; no additional lifecycle or authentication actions will be taken.
The separate task OSLog helper (28536) was stopped and no debugger is attached.
The app's launch console-pty (28473) remains attached to the open app (28482),
intentionally preserved to avoid terminating the app through console teardown.

## Borrowed physical iPhone preparation — November 30, 2026

The user accepted testing a separate FarrierFlow account under the borrowed
iPhone's existing Apple ID, without changing Apple ID/iCloud settings, and
connected that phone. The target is Bilyana's iPhone 13, iOS 27.2.1,
UDID `00008110-001E1C1C212A401E`, CoreDevice
`E65E2D4E-772D-51BD-B7D3-C82C15091FBE`. The owner's iPhone 14 Pro is excluded
from all installation, launch and authentication actions. The simulator is
also excluded from further actions in this pass.

The borrowed phone is wired and paired, but Device Hub reports Developer Mode
disabled. FarrierFlow-only app inventory failed CoreDevice 12040, underlying
10003, because the phone is locked. No existing app or data state could be
established, and no app was installed/opened. The device-specific build exited
70 waiting for that unavailable destination. Generic iOS Release compilation
is continuing independently so preparation does not require more device access.

The user has been asked to unlock the borrowed phone, enable Settings → Privacy
& Security → Developer Mode, then complete Apple's prompted restart and
confirmation. No security check, pairing control or authentication protection
has been bypassed. After that step, inspect any existing FarrierFlow state
before creating synthetic data or a separate test account. Never delete an
existing real workspace or the owner's Production account.

The user replied Ready. Developer Mode is now enabled, DDI is available, and
complete app inventory confirms FarrierFlow is not installed on the borrowed
phone. Generic Release compilation succeeded, followed by device-specific
provisioning for its UDID. The incremental device build initially updated
Assets.car and embedded.mobileprovision without regenerating the prior seal;
strict signature verification correctly failed. Removing only the generated
CodeResources build output and rerunning the incremental Xcode build caused
CodeSign to run; strict verification then passed. No source or security setting
was changed to bypass that check.

The final local signed device app is 1.2.0 (10), with executable SHA-256
`984683258021ab9915c19b8f33b89009d91ac1c53c89ba75606ae2f0055a38c5`.
Its embedded provisioning includes the borrowed UDID and Sign in with Apple;
the built-bundle validator reports configured=true/errors=[] for Production
`msyoovsdvvjjifrzzzbq`. Installation/native verification is proceeding only on
the borrowed phone. This local binary is distinct from uploaded build 10;
nothing was uploaded or submitted.

Installation succeeded only on the borrowed phone and a clean welcome screen
was confirmed. Restore My Business was chosen before any local business writes
to inspect cloud state safely. Apple's native "Create an account for FarrierFlow
using your Apple Account" sheet is open, with Hide My Email at its default.
The user has been asked to have the phone's owner tap Continue and approve
Face ID/password on-device, then reply Authorized. No password, Apple ID switch
or account credential was entered/read by the agent. Native persistence,
cloud isolation, synthetic backup and deletion acceptance are not yet passed.

## Borrowed physical iPhone session persistence passed — November 30, 2026

The user replied Authorized after on-device Apple approval. Native sign-in
succeeded. Before any synthetic business writes, Backup & Sync showed
Everything is backed up, 0 records, 0 photos, This iPhone and Sign Out.
The local SQLite store contained zero business entities, baseline zero,
cursor zero and no conflicts; explicitlySignedOut was false.

The new test account is `1afb1ebc-c629-4ba7-8b3b-faf13c83f486`, workspace
`f7016050-4547-48b6-b9c1-b9b7c73d32dd`, and device/invoicing identifier
`a5e72e6c-8849-4890-a6e1-35a0a569cf45`. This differs from the owner's workspace.
A narrowly scoped read-only backend check confirmed the test Auth user, one
linked Apple identity, matching test-workspace owner, zero records/photos and
zero deletion jobs. No owner account data was queried or changed in this check.

The test app was cold-terminated (PID 603) and relaunched (PID 668). Reopening
Restore My Business → Backup & Sync showed the same connected state without
another authorization prompt. explicitlySignedOut remained false, account,
workspace and device identifiers were unchanged, and lastSuccessfulSync
advanced from 817741844.389 to 817741902.752. SQLite integrity remained ok.
No Sign Out, purchase, account deletion or manual credential change occurred.

Evidence: `/tmp/farrierflow-borrowed-before-relaunch`,
`/tmp/farrierflow-borrowed-after-relaunch`, and
`/tmp/farrierflow-borrowed-cold-launch.json`. This is a passing native cold-launch
session-persistence check on a real iPhone, not proof of expired-token refresh,
restoration between two physical devices or restored-photo protection. The
simulator failure is retained above and must not be represented as passed.

The ordinary business setup form saved the synthetic name FarrierFlow
Acceptance Test, currency USD, with empty address/email/phone. Local capture
then showed exactly one acknowledged businessProfile, baseline one, cursor one
and zero conflicts. Record ID `7dc9c808-ad37-4b4e-ad8e-d71c194aa349`, baseline
SHA-256 `1ad617deb6054c0dc26eefa59405bb8067e1346a818b7e29650a6975061ae8a9`.
Snapshot: `/tmp/farrierflow-borrowed-synthetic-setup`.

A read-only backend query restricted to the test workspace/account confirmed
that exact named record, one commit, zero photos, one Auth session and zero
deletion jobs. This proves the synthetic profile uploaded. The subsequent
onboarding paywall exposes Start 2 Week Free Trial / Restore Purchases / Back
with no free skip; no trial/purchase was started. Further client/horse/visit
creation and photo upload could not be tested through this ordinary Release
UI without a subscription. No personal Photos content was browsed, and no
entitlement/fixture bypass was used.

Normal account deletion is now being prepared only for that new test account
and its single synthetic profile, after confirming cloud ownership/isolation
and synthetic-only data. Native Apple reauthorization, if required, must be
approved on-device by the phone owner. Preparation alone is not a passed live
deletion run; the completed run follows below.

## Live native test-account deletion passed — November 30, 2026

The test's normal Delete Cloud Account → Continue With Apple flow requested
fresh native Apple authorization, which the phone owner approved on-device.
No session-only fallback or manual Apple access removal was used. The app
first showed deletion in progress with sync stopped, then automatically showed
green completion: the cloud account was deleted and local records/photos kept.

The nonsecret deletion operation ID is
`137bdc08-21f3-433e-9ca1-cb1b4bd84c90`. A read-only backend check restricted
to the test account/workspace confirmed Auth user absent, zero sessions and
Apple identities, workspace absent, zero records, commits, photo manifest and
Storage photos, and no remaining deletion job. A subsequent readback after
cold relaunch additionally confirmed zero memberships/devices, no account or
workspace recreation, and a durable completed receipt for that operation
(completed_at `2026-11-30T14:36:02.880744+00:00`). Receipt secrets, Apple tokens
and SDK credentials were not read or logged.

The local profile remains FarrierFlow Acceptance Test, record
`7dc9c808-ad37-4b4e-ad8e-d71c194aa349`; baseline one, cursor one, conflicts zero,
SQLite integrity ok. explicitlySignedOut is true and the cloud-deletion fence
is set, as expected after the requested test-account deletion. A further cold
termination/relaunch (PID 668 → 691) retained the green completed state and
same operation, kept backup off and preserved the synthetic local profile.
The owner phone, owner Production account/workspace and simulators were not
controlled during this physical pass.

Snapshots: `/tmp/farrierflow-borrowed-deletion-pending`,
`/tmp/farrierflow-borrowed-deletion-after-relaunch`; launch evidence:
`/tmp/farrierflow-borrowed-receipt-launch.json`. There was no photo in this test
workspace, so this run proves real native account/record cleanup and local
retention, but not removal of an uploaded photo from this physical flow.
The separate physical-only SyncPhotoLibraryTests suite subsequently passed
using isolated Debug XCTest storage and cloud disabled; see below.

## Physical photo file-protection tests passed — November 30, 2026

The focused SyncPhotoLibraryTests suite ran on the borrowed iPhone 13/iOS
27.2.1: 9 tests passed, zero failed and zero skipped. In particular,
restoredPhotoUsesCompleteProtectionOnPhysicalDevice passed, reading back
FileProtectionType.complete on a restored fixture. The suite also covers
protected-data refusal, byte/digest validation, idempotent restore, corruption
detection and refusal to restore after deletion/sign-out. Dynamic arguments
produce 11 individual executions for the 9 test definitions.

The existing Debug XCTest launch path creates isolated storage/defaults with
cloud disabled; no real account credentials, native authorization, Pro purchase
or personal photo library was used. This is not an end-to-end physical photo
upload/deletion test. Xcode exited 0; xcresult runtimeWarnings is empty.
Evidence: `/tmp/farrierflow-physical-photo-protection.xcresult` and
`/tmp/farrierflow-physical-photo-protection.log`.

The previously validated signed Release app passed strict signature verification
again after the test and was restored in place on the borrowed phone. Normal
launch used no test arguments/environment. Version 1.2.0 (10) still shows green
deletion completion with backup off, retains the single synthetic profile and
same completed operation, and has baseline one/cursor one/conflicts zero with
SQLite integrity ok. The cloud-deletion fence and explicitlySignedOut remain
set, as expected after deletion. A final narrowly scoped backend read after
Release restoration confirms no test account/workspace, zero records/sessions
and the durable completed receipt; no account was recreated.

Final snapshot: `/tmp/farrierflow-borrowed-final-release`; app/launch evidence:
`/tmp/farrierflow-borrowed-final-release-app.json` and
`/tmp/farrierflow-borrowed-final-release-launch.json`. The preserved data
container is `3F851F01-3178-483E-AE05-8A531E351A1D`. The Release app remains
open (PID 733) with Device Hub selected to the borrowed phone. No task-owned
build/test process, console, debugger or log stream remains. Apple ID/iCloud
settings are unchanged; no owner phone/account or simulator action occurred.
No source edits, commits, pushes, App Store upload or submission occurred in
this physical acceptance pass.

Minor preexisting UI copy noted during the native run: "1 records backed up".
No source change was made for that nonblocking pluralization issue.

## Sandbox billing correction and photo-test continuation — November 30, 2026

The user correctly challenged treating the Pro paywall as a reason to stop a
test-build acceptance run. Inspection confirms the installed Release app is
development-signed (get-task-allow=true, provisioned borrowed UDID). Apple's
current sandbox documentation states development-signed apps use sandbox and
test transactions do not process real payments. The prior stop was premature;
it did not establish a monetary blocker. Continue the ordinary photo workflow
with a no-charge Sandbox entitlement, without faking Pro or authentication.

On the borrowed phone, Start Trial opened an empty native Apple Account login,
not a confirmed purchase. No credential or final transaction was entered.
App Store Connect lists zero Sandbox testers, so a dedicated tester is being
prepared; this separate Sandbox login does not require changing the device's
Apple ID/iCloud/Media & Purchases account. The existing CLI web session expired:
one code was consumed renewing it, a new trusted-device verification was
rejected, and Apple then sent SMS verification to the registered number ending
61. The user has been asked for that SMS code. No code/password is recorded in
this handoff. Private generated test credentials were staged only in a mode-0600
temporary file, never printed or committed, then removed when the user requested
manual setup. No Sandbox tester was created or real-money transaction confirmed.

The user requested a manual handoff instead of further code requests. The CLI
login was terminated (49544/process 69701), all UI/device automation stopped,
and Safari is left on the App Store Connect login tab. The borrowed phone is
already on a fresh validated Release welcome screen: the verifier preserved
`/tmp/farrierflow-borrowed-pre-photo-reset`, confirmed only the disposable single
profile/zero other business rows/zero photos, then replaced only the
agent-created test installation. No real data or device-level account settings
were removed. Install/launch evidence:
`/tmp/farrierflow-borrowed-photo-clean-install.json` and corresponding
`-launch.json`. User will create/sign into the Sandbox tester and activate
no-charge Pro, then return control for the full photo test. No live helper
process or credential file remains waiting for codes.

A synthetic camera target is ready at
`/tmp/farrierflow-photo-acceptance-target.png`. It contains only test text/color
blocks. No personal Photos content should be used. The prior completed
deletion deliberately fences backup on the retained local data, so a fresh
test-only installation may be needed for a new account/backup; preserve the
earlier artifacts and remove only the agent-created disposable test state,
never existing real user data. The owner phone/account and simulator remain
excluded from all actions.

Authoritative reference:
https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox

## Additional physical photo run waived — November 30, 2026

The user reported manual Sandbox email verification could not complete and
asked whether the additional photo upload/deletion run was mandatory or could
be skipped. All Sandbox setup, purchase and device automation remains stopped;
no further code requests or account changes will be made for this run. Any
Sandbox tester created manually is user-controlled and was not inspected or
removed. No Sandbox purchase/entitlement completion is claimed.

Engineering recommendation: waive this additional run and proceed with next
build preparation, preserving its status as NOT RUN rather than PASS. Apple
requires functioning features and on-device testing, but does not prescribe
this exact additional acceptance sequence. Existing evidence is substantial:
the owner's independent clean-simulator restore matched all 33 records and
original photo bytes; hosted Development uploaded/restored a synthetic photo
and its scheduled worker removed the actual Storage object/manifest; a real
physical native account/record deletion passed with durable completion and
local retention; physical native sign-in survived cold launch; all 9 physical
photo-storage tests passed, including complete file protection.

The remaining gap is the combined physical native photo-upload/account-delete
sequence on this candidate. No photo defect has been established. This is a
bounded test waiver based on that evidence, not a promise that future failures
can recover lost data, nor a guarantee of App Review acceptance. No source was
changed and no deployment, upload, review submission or public release is
authorized by skipping this additional test. The fixed session code still
requires a newly numbered distribution build and final submission preflight.

Apple requirements checked:
https://developer.apple.com/app-store/review/guidelines/#app-completeness
https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion

## Confirmation consistency and readiness — November 30, 2026

The current local change set adds explicit Cancel actions to the remaining
destructive confirmations, shortens their consequences and integrates native
Apple buttons into the Backup & Sync card style. It also addresses the
accessibility-size retry shift, dirty-visit deletion warning and deleted-parent
navigation, and preserves entered phone digits when international formatting
is unavailable. App-owned UserDefaults and file-timestamp privacy reasons are
declared alongside existing disk-space reasons.

See [the current readiness report](../release/1.2.0-readiness-2026-11-30.md) for
the full deletion inventory, verification results, artifact locations and
remaining submission steps. Attached build 10 is still older than this source;
these checks do not constitute an upload or App Review submission. The existing
additional physical photo-run waiver remains NOT RUN. Neither phone, the
owner's restore simulator nor production data/accounts were changed for this
request.
