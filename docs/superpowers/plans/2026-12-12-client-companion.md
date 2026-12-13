# Client Companion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking. Implement inline; one fresh whole-change review at the end. No commits or deployment are authorized.

**Goal:** Add secure farrier invitations and a read-only Horse Owner experience with shared horse history, approved visit summaries/photos and automatically updated appointments.

**Architecture:** Isolate sharing in a private server schema and private photo bucket; clients never receive backup-record access. Farrier sharing uses the existing synchronized business workspace. Client Apple authentication uses a separate Keychain namespace/preferences and never starts business sync. Explicit publications use revision-checked, staged snapshots; appointments and horse ownership derive from committed server records.

**Tech Stack:** SwiftUI/Observation, SwiftData for existing farrier records only, installed Supabase Swift SDK, PostgreSQL PL/pgSQL/RLS, existing TypeScript deletion worker. iOS18 minimum; native validation18.0/26.5. Test-only native PostgreSQL17 and Node tools stay under ignored output/client-companion.

**Spec:** docs/superpowers/specs/2026-12-12-client-companion-design.md (approved by user, December12).

## Global Constraints

- No new production dependencies, commit, push, release or hosted deployment.
- Existing business installs remain farriers; mode switches preserve local business records and authentication. Local farrier use and PDF sharing remain account-free and free.
- Client sessions cannot bootstrap or bind a business sync journal. Client feed/photos are memory-only and cleared on background/lock/sign-out/revocation.
- Seven-day, single-use private invitations; at least128bits entropy; only hashes stored server-side; bounded failed claims, atomic redemption and explicit revocation. One active recipient connection per business client in this first version; a client account may connect to multiple farriers.
- Farrier summaries/photos publish only after explicit review. Someone Else cannot publish to a client account. Internal/safety/financial/contact/address data never enters client projections.
- Reuse existing Apple auth and deletion guarantees. Live sessions and deletion fences, not stale JWT claims, authorize operations. Client account deletion covers all cloud roles for that identity, retains local farrier records and clears both local sessions.
- Preserve unrelated Info.plist/project edits byte-for-byte. Use the established isolated source-equivalent configuration copy for Xcode validation.

## Review Focus

- A stale farrier device cannot re-grant a reassigned horse or overwrite current appointments; server graph is authoritative, explicit publication requires expected record revisions and relationship-set checks.
- An invitation lost after successful redemption can be retried by the same account without giving it to another account; invalid-claim counters must survive failure responses.
- A failed publication cannot expose partial photos or retain previously removed content after replacement; concurrent revisions must reject stale finalize attempts.
- Background/auth changes cannot let an old request re-populate a cleared feed or image; use epochs/cancellation and protected-memory image lifecycle.
- Client-only and dual-role account deletion must deny reads immediately and clean both photo buckets through the Storage API, including late uploads and retries.

## File structure and interfaces

- supabase/schemas/client_sharing.sql: desired new ff_shared_private schema, private farrierflow-shared bucket, restricted public RPC wrappers, live grants, server projections and deletion hooks. No modification of business-backup read policies.
- supabase/tests/client_sharing_contract.sql: synthetic access, invitation, publication, appointments, ownership/deletion and Storage RLS contracts.
- scripts/tests/client_sharing_contract.mjs: isolated PostgreSQL bootstrap and transaction/concurrent-claim test orchestration; test runtime supplied under output/client-companion/sql-runtime, never an app dependency.
- supabase/functions/delete-cloud-account/{worker,http}.ts and tests: explicit shared-photo cleanup phase using new service-only RPC; preserve existing canonical-photo checks.
- FarrierFlow/Features/ClientCompanion/SharedClientRecords.swift: strict Codable/Sendable DTOs and errors, numeric epoch dates, limits and allowlisted publication input.
- ClientSharingTransport.swift: async protocol and Supabase implementation for capability probe, owner connection/invitation/revocation, client claim/feed/leave, publication stage/upload/finalize/abandon and authenticated photo download.
- ClientCompanionModel.swift: lazy client-only auth/session composition, separate storage/preferences, epoch-fenced feed refresh, join/leave, auth observation and lifecycle clearing.
- ClientAccountDeletionModel.swift: reuse existing deletion transport/receipt machinery without binding a client sign-in to the farrier business journal; retain durable deletion receipt and explicit all-cloud-roles confirmation.
- AppExperienceModel.swift and Views/AppExperienceView.swift: persisted Farrier/Horse Owner choice, defaults preserving existing businesses, initial chooser and guarded mode switch entry points.
- Views/ClientCompanionView.swift and SharedHorseDetailView.swift: native client horses, timeline/photos, appointments, join and account controls; refresh on foreground/pull-to-refresh and bounded foreground polling.
- ClientSharingModel.swift and Views/ClientSharingView.swift: farrier client-detail access management, explicit horse selection, single-use invitation share and revocation/status.
- SharedVisitPublication.swift: request-to-sync-ID projection/readiness/revision checks, protected JPEG re-encoding and operation-scoped staged publication model.
- Existing RootView/FarrierFlowApp/BusinessView/ClientDetailView/VisitSummaryPreviewView: dependency injection, role routing and owner-only background services, settings switch, access entry and explicit Publish to Client action.
- Existing CloudAccountSession: parameterize the signed-out preference key while preserving its default backup behavior; reuse its cancellation/account fencing for the independent client session.
- Existing BackupSyncModel/BackupSyncRuntime: expose only a validated authenticated sharing handle and read-only journal/revision snapshot when current active data is synced and no deletion/conflict fence is active.
- Tests/Features/ClientCompanion + ClientCompanionUITests: role/auth/projection/publication/lifecycle contracts and native client/farrier paths. Reuse dedicated isolated fixtures; no real invitations or account operations.
- PRODUCT/DATA_MODEL/ARCHITECTURE/ROADMAP: approved role/sharing contract, overriding earlier farrier-only client-persona wording without rewriting unrelated history.

### Task1: Server sharing and invitation boundary

**Produces:** ff_sharing_capabilities(); owner RPCs ff_share_connections, ff_share_invite, ff_share_revoke; client RPCs ff_client_claim, ff_client_feed, ff_client_leave. All JSON keys are camelCase. Dates are epoch seconds. Capability response is static protocolVersion1 and reveals no data. Public wrappers use security invoker; privileged helpers use fixed search_path and explicit live actor checks.

- [x] Pin/install test-only PostgreSQL17 runtime under ignored output; bootstrap isolated auth/storage/realtime primitives plus existing declarative sync/deletion schema. Never connect to hosted databases.
- [x] Write contract assertions for missing sharing RPC/RLS, unauthenticated/cross-owner/cross-client access, expired/single-use/self/replayed invite and failed-claim throttling. Observe missing-function RED.
- [x] Implement desired schema and RPCs. Use live ff_private.actor(), account-deletion fences, workspace owner checks, per-horse grants and atomic invitation locks. Invalid claims return bounded status responses so attempt increments commit.
- [x] Derive upcoming appointments from authoritative synced graph, omitting completed work and ungranted horses. Revoke grants on committed horse/client reassignment/deletion. Test two independent native PostgreSQL connections racing for one invitation.
- [x] Run contracts, review grants/search_path/RLS/JSON bounds, and create reviewable additive deployment SQL from the tested schema state using available CLI/native catalog tooling. Record any generated-diff limitations accurately.

### Task2: Atomic reviewed publications and private assets

**Produces:** ff_share_stage, ff_share_finalize, ff_share_abandon, ff_share_unpublish; owner/client Storage policies. Stage input contains connectionID, visitID, per-horse approved notes/photo IDs/next-appointment choice, expected source revisions and operationID. Stage result gives revisionID, expected current revision and asset UUID/path mapping. Finalize exposes the complete revision atomically. Feed contains only published DTOs and authenticated asset paths.

- [x] Add RED tests for performed-work/owner isolation, stale/additional source relationships, missing assets, failed uploads, changed revisions, replacement removal and unauthorized photo access.
- [x] Implement exact allowlisted projections from server records plus explicit client-note copies. Require matching selected records/revisions and relationship sets, including selected future appointment identity or its absence. Never return raw records/fields.
- [x] Stage photo manifests with immutable per-revision assets, bounded sizes and MIME. Finalize verifies all uploaded objects and optimistic publication revision. Abandon/unpublish/revocation prevents further client downloads. Owner cleanup only removes unreferenced staging/old assets through Storage API.
- [x] Run SQL contracts and concurrent finalize/revoke cases. Document that local Storage metadata/RLS tests do not replace deployed Storage HTTP acceptance.

### Task3: Shared account/photo deletion integration

- [x] Add RED worker/HTTP and SQL tests requiring cleanup of the new bucket before the photos/ready/completion checkpoints.
- [x] Add explicit sharedPhotos/removeSharedPhotos backend methods and service-only RPC. Preserve bounded200-object pages, workspace/UUID path validation and retry leases for both buckets.
- [x] Add private deletion hooks/fences: block recipient reads immediately when their account enters deletion, remove owner sharing records in the records phase, cascade recipient grants on Auth deletion, and deny workspace completion if sharing objects remain. Do not delete Storage metadata directly with SQL.
- [x] Run existing and new deletion/SQL contracts. Verify standalone client accounts and dual-role identities, late uploads, retries and stale sessions.

### Task4: Client role, independent authentication and read-only native feed

- [x] Add RED Swift tests for role defaults/business preservation, independent session preferences/keychain, auth-epoch cancellation, invalid response bounds and feed/image clearing.
- [x] Implement DTOs/transport and client coordinator. Parameterize CloudAccountSession preference identity rather than copying its existing fencing logic. Capability-check before offering new account creation; unavailable backend shows Retry and retains mode choice.
- [x] Route new installs through role choice; bypass business onboarding/setup and backup services for Horse Owner mode. Add reversible settings switches outside editors. Existing Farrier behavior remains the default for established installs.
- [x] Implement native horses/timeline/selected photo inspection/upcoming appointments, private code join, explicit connection removal, sign-out and account deletion. No sample data in production. Foreground refresh/polling uses epochs; background/lock clears feed/images immediately.
- [x] Run focused Swift tests and native fixture flows, including mode-switch preservation, join/failure/retry, no business bootstrap, multi-farrier isolation, sign-out/deletion and largest text. No real Apple/account operations.

### Task5: Farrier invitations and reviewed summary publication

- [x] Add RED Swift tests for exact source-to-sync IDs, current-journal readiness, expected revision sets, note/photo opt-ins, explicit destination, metadata stripping and staged-operation failure/cancellation.
- [x] Add a validated sharing transport/context accessor to backup components, gated by connected/current sync and deletion/conflict fences. Read a journal snapshot; never expose credentials to views.
- [x] Add Client detail access management with horse selection, once-only invitation native share, pending/accepted/expired state, revoke and published-summary removal. No automatic email/text sending.
- [x] Extend pushed summary preview with explicit Publish to Client for the selected connected client only, showing destination/content before publication. Preserve PDF share. Stage/upload/finalize operation keeps draft and preview on failure and never reports success early; abandoned assets are cleaned through authenticated Storage requests.
- [x] Run focused tests and native farrier invitation/publication/revoke flows with isolated fixtures. Verify original notes/photos/business records remain unchanged.

### Task6: Integration, review and reviewable deployment handoff

- [x] Run full unit checkpoint and affected native role/onboarding/backup/message/summary/client flows serially on26.5 and focused18.0; one simulator/worker, existing DerivedData, no diagnostic collection unless needed.
- [x] Run native PostgreSQL sharing/deletion contracts and concurrency checks; run existing worker tests with installed Node tooling. Review Supabase security checklist and final additive schema/permissions diff. No hosted deployment.
- [x] Compile String Catalog, preserve prior entries/removals, inspect separate actual screenshots in Light/default and Dark/accessibility5, audit complete tracked/untracked diff and configuration/source equivalence.
- [x] Request one fresh whole-change review, resolve material findings with focused RED/GREEN checks, update implementation report and ledger, stop task test/server processes. Present concrete deployment artifact and remaining hosted/physical acceptance separately for final approval; no Git publication.
