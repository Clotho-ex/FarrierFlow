# Client companion implementation — December 13, 2026

Implementation and local validation are complete on `codex/client-companion`.
The sharing backend is not deployed or enabled. Nothing was committed or pushed;
no real account, invitation, contact or physical phone was used.

## Delivered behavior

- Farrier/Horse Owner choice on new installs and reversible mode switching.
  Existing installs default to Farrier; local business records remain intact.
- Independent client Sign in with Apple session and account deletion receipts.
  Client mode does not bootstrap business sync or bind a business journal.
- Read-only horse library, farrier identity, upcoming appointments, complete paged
  visit history, selected summaries and authenticated private photos. Foreground,
  pull-to-refresh and 30-second foreground polling keep authorized records current.
- Memory-only client records and images, cleared on background, lock, sign-out and
  auth invalidation. Routes contain IDs only; invalidation resets navigation and
  cancels photo downloads. Polls preserve loaded history while reauthorizing it.
- Farrier Client Sharing: explicit horse selection, manual single-use invitation
  sharing, connection status, access revocation and summary withdrawal. Free,
  current Backup & Sync is required for secure sharing. Local/PDF workflows remain
  account-free and fully available.
- Reviewed summary publication with explicit destination and note/photo opt-ins,
  metadata-stripped derivatives, stored-byte verification, atomic replacement and
  captured publication versions. Conflicts require reviewing choices again;
  ambiguous network failures retain the operation for idempotent retry.
- Durable matching-account cleanup clears affected client/farrier sessions after
  successful or recovered deletion, preserving other identities and local records.

## Validation

| Check | Result | Evidence under `output/client-companion/` |
| --- | --- | --- |
| Final iOS 26.5 full units + eight client UI paths | 1,028 passed, 0 failed, 1 existing physical-only skip; 0 runtime warnings | `complete26.xcresult` |
| Broader iOS 26.5 client/backup/summary integration | 1,031 passed, 0 failed, 1 existing physical-only skip; 0 runtime warnings | `review-integrated26.xcresult` |
| iOS 18 focused units + client/message/onboarding/backup/summary UI | 72 passed, 0 failed | `review-final18.xcresult` |
| Final iOS 18 photo navigation, largest text and revoked-auth navigation | 3 passed, 0 failed; 0 runtime warnings | `complete18.xcresult` |
| Native PostgreSQL 17.12 contracts and multi-session races | Passed; existing backup/deletion functions and policies unchanged | `verified-server-contracts.log`, `catalog-additions.json` |
| Deletion worker/HTTP tests | 31 passed, 0 failed | `review-ready-http-green.log` |
| Strict TypeScript check | Passed | `review-typecheck.log` |
| String Catalog | All 1,093 prior entries unchanged; 124 additions; strict JSON and compilation passed | `catalog-final/` |
| Source/configuration audit | 528 source files match verification copy; two user configuration files unchanged; diff whitespace clean | `verified-source-manifest.json`, `final-scope-audit.json` |

The 72-test iOS 18 run reported one previously observed SwiftUI keyboard-layout
`Invalid frame dimension` warning, also present in the earlier summary baseline.
All assertions passed. One intermediate repeated iOS 26 run failed to advance from
a horse-row tap; rows now use the existing full-width `RecordNavigationLink` and
the trailing hit-area/full-photo regression passes on both OS versions. Failed
and RED runs are retained as evidence, not counted as passes.

Native tests use isolated synthetic fixtures. The verification source copy uses
published Info.plist/project settings while preserving both unrelated live user
edits byte-for-byte. All remaining app/test/resource files match the live source.
The SQL harness runs real native PostgreSQL with minimal Auth/Storage/Realtime
metadata stubs, and stops the server in `finally`; it does not prove hosted
Storage HTTP, WebSockets, real Apple sign-in or physical two-account behavior.
Pinned PostgreSQL/Node/pg/TypeScript tools live only under ignored output; no
production dependency was added.

SQL coverage includes tenant/session isolation, private data exclusion, invite
expiry/throttling/replay, source revisions and relationship changes, exact cursor
paging, missing assets, atomic replacement and deletion. Independent sessions
exercise both claim/replacement orderings, competing finalizers, staged-delete
protection and revocation races against finalization/upload. The shared ready
checkpoint blocks Auth removal while either bucket contains objects.

## Separate screenshots

Actual final simulator captures, inspected in Light/default and Dark/largest text:

- `output/client-companion/screenshots/01-client-horses.png`
- `output/client-companion/screenshots/02-client-history.png`
- `output/client-companion/screenshots/03-client-visit.png`
- `output/client-companion/screenshots/04-farrier-invitation.png`
- `output/client-companion/screenshots/05-publish-review.png`
- `output/client-companion/screenshots/06-published.png`
- `output/client-companion/screenshots/07-role-choice.png`
- `output/client-companion/screenshots/08-client-largest-text.png`
- `output/client-companion/screenshots/09-client-account-largest-text.png`
- `output/client-companion/screenshots/10-client-photo.png`

The gray oval is a synthetic photo fixture. iOS 18 counterparts are saved in
`output/client-companion/screenshots-ios18/`. No customer data is shown.

## Independent review and fix pass

The fresh reviewer found six Important groups and one checkpoint issue labelled
Minor. The checkpoint was regraded Important because it is part of the account
removal ordering contract. All seven were accepted and fixed; no findings were
deferred and no second review was dispatched.

- Lost/timed-out deletion responses: protected cleanup receipts retain all affected
  account UUIDs until matching sessions in both namespaces are cleared. Status and
  cold startup recover the same cleanup; peer deletion recovery precedes ordinary
  auth activation. Another signed-in identity remains intact. Durable completed
  cleanup markers contain auth identifiers only, never client feed/photo caches.
- Claim/replacement ordering: workspace→connection→invitation locks serialize both
  outcomes. Confirmed same-account proof can replay after the attempt/expiry
  boundary without restoring a revoked grant; invalid claims remain throttled.
- Storage: fresh staged assets cannot be deleted, and cleanup/delete is serialized
  with finalization. Native publication verifies stored bytes before finalizing.
  The service-only shared ready RPC checks both buckets before Auth removal.
- Navigation/privacy: private routes contain composite UUIDs, not horse names,
  summary notes or photo DTOs. Authentication clear resets the path; labels resolve
  from live data; actual pending photo requests are cancelled, not merely ignored.
- Publication conflict: review captures the current publication version, including
  an unpublished slot. Stage rejects intervening replacement/withdrawal. Definitive
  conflicts require Review Choices; ambiguous network outcomes retry the same op.
- Polling: loaded page depth, open older summaries and already-verified images are
  reauthorized before one atomic update. Stable access preserves browsing; removal
  purges old content. In-flight authorized downloads survive unrelated refreshes.

Regression checks reproduced the reported failures before fixes and pass afterward.

## Backend deployment artifact (not deployed)

`supabase/schemas/client_sharing.sql` is the additive transaction to install after
the current `solo_sync.sql` and `deletion_worker.sql` state. It adds a private
schema, restricted invoker RPC wrappers, live-session/grant checks, hashed
single-use244bit invitation secrets, seven-day expiry, ten attempts per ten-minute
window, a private sharing bucket, immutable publications, captured review versions and deletion hooks. Native publishers verify the stored derivative bytes, SHA256 and dimensions before requesting finalization. SQL finalization verifies metadata/presence, source revisions, asset eligibility and atomic visibility; client readers independently verify bytes. SQL does not hash Storage object contents.
Do not replay the older full schema files against an existing deployment.

Readiness is deliberately false after installation. Deployment requires separate
approval and this order:

1. Verify the selected Development/Production project and current schema/worker
   versions. Confirm restore/deletion controls, private Storage policies, and
   publishable app configuration. Do not expose the private schema through Data API.
2. Apply the reviewed additive SQL with stop-on-error in one transaction.
3. Deploy the changed `delete-cloud-account` worker/HTTP adapter, retaining existing
   server-only credentials and verification rules. No new app dependency or secret
   belongs in iOS.
4. Verify capability protocol1, readinessfalse, worker can list/drain both buckets and the shared ready checkpoint blocks Auth removal while either bucket remains,
   live-session checks and client-only/dual-role deletion against synthetic accounts.
5. Only after those checks, explicitly enable:
   `update ff_shared_private.deployment_state set ready=true where id=true;`
6. Verify two disposable accounts through native Apple sign-in, manual invitation
   delivery/redemption, publication/replacement, authenticated Storage HTTP,
   foreground updates, withdrawal/reassignment, background clearing and account
   deletion. Physical two-account/Apple revocation behavior remains a separate
   acceptance check. No claim of live client delivery is made by local tests.

The app refuses new client sign-in when sharing readiness is unavailable. Existing
stored client accounts retain sign-out/deletion controls while the capability
probe fails. The original business backup tables/functions/policies are unchanged;
new triggers withdraw grants/assets and enforce deletion checkpoints.

## Read-only hosted preparation

On December13, the connected project inventory confirmed **FarrierFlow Dev**
`xufledziawaapvrifbfv` and **FarrierFlow Production** `msyoovsdvvjjifrzzzbq` are active.
The isolated native build’s resolved Debug cloud host is FarrierFlow Dev. A
Development metadata-only query confirmed the live actor, leased deletion and
phase functions plus the expected records/deletion-job columns exist. The sharing
schema and `farrierflow-shared` bucket are absent, as expected before deployment.
No hosted schema/data/Storage object/Auth/credential change was made. Production
was not queried beyond project inventory. First deployment approval should cover
Development only; Production remains a later, separate action.


## Rulings made

1. Preserve pending work in this branch and validate a source-equivalent isolated
   build using published configuration. Cost: this is not validation of the two
   unrelated user configuration edits; those edits remain intact.
2. Use native PostgreSQL because no Docker daemon/app is available. Cost: hosted
   Storage/Auth acceptance remains required before enabling the feature.
3. Parameterize the existing auth preference identity instead of duplicating auth
   fencing. Independent namespaces and lifecycle regressions cover cross-role risk.
4. Review the working-tree delta against the task baseline because commits were
   not authorized. Path manifests and hashes verify review scope.

All seven accepted review groups were fixed in one regression-driven pass; none
were deferred and no second review was dispatched. Task-owned test/database
processes have exited and both task simulators are shut down. No server is left
running. Development deployment is the next separately approved operation;
Production remains a later approval.
