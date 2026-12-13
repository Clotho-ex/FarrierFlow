# Client companion: secure invitations and shared horse records

Status: approved by user on December12,2026, including free Backup & Sync for farrier sharing and separate client authentication. Implementation is authorized. No commit, push, deployment, or real invitation is authorized by this document.

## Approved outcome

The same FarrierFlow iPhone app is useful for horse owners as well as farriers. A client sees read-only shared horse history, approved visit summaries and photographs, and upcoming appointments. Clients join through secure farrier invitations, use an account, and receive updates automatically. Chat, appointment requests, billing, and client editing are outside this first version.

## Approaches

1. Manual file import: avoids accounts but cannot deliver the automatic updates the user selected.
2. Give clients access to business backup records: rejected because those contain private operational data and unrelated clients.
3. A separate client sharing layer with account-based invitations: selected. Project only approved content, with server-enforced grants. Reuse existing Apple authentication mechanisms and Supabase dependency, while keeping client authentication out of the business-sync bootstrap.

## User experience

New installs choose Farrier or Horse Owner before business setup. Existing business installs continue in the farrier experience. A mode switch allows either experience without deleting local business records or signing the user out. Switching is blocked while an editor has unsaved changes; role selection does not bypass an editor's existing protection.

The horse owner experience offers Sign in with Apple, Join a Farrier using a private invitation code, My Horses, and upcoming appointments. Each horse has a timeline of published summaries, selected photos, and future appointments. It clearly identifies the farrier and last successful update. No placeholder feed is presented as real data. Account, sign-out, remove-connection and cloud-account deletion remain accessible.

Farriers manage client access from client detail. Secure sharing requires the farrier to enable the existing free Backup & Sync and finish syncing first; account-free businesses retain the full local app and PDF sharing. This is an implementation choice for review, not a previously stated user requirement. Invitations and publications use that verified business workspace and current active owner session. A client-only session cannot publish, even if its local app mode is changed. They choose specific horses and generate a single-use invitation, then manually share its code through the system share sheet. An invitation expires after seven days. The farrier sees pending/accepted status and can revoke an invitation or connection. They can create a replacement invitation; no email or phone matching is assumed. A code is a bearer credential: the interface asks the farrier to share it privately with the intended person. Do not show or log the code again once the initial share flow closes.

Visit Summary keeps its existing PDF workflow, usable without a client account or cloud connection. For a connected client, an additional explicit Publish to Client action publishes exactly the reviewed selection. Publication uses the chosen client's granted horses only. Someone Else cannot publish remotely. Preview shows the content and destination before publication. Draft edits and note/photo opt-ins remain local until that action succeeds. Re-publication updates the same visit/horses rather than duplicating the timeline. Removing a previously published photo or note in a republished summary removes it from the current client view. Previous downloaded exports cannot be recalled.

## Privacy and authorization

Implement a dedicated private schema for invitations, connections, per-horse grants, published summaries, appointments and publication assets. Use the existing stable sync UUIDs as identities, never PersistentIdentifier strings or client email as authorization. A client never receives access to ff_private business backup records, invoices, prices, safety notes, internal notes, contacts, addresses, arrival notes, or unselected photographs. Public API objects are allowlisted projections; never encode ClientVisitSummarySource or the entire local graph.

Every remote operation authenticates a non-anonymous, active account/session and checks a live grant. Hash invitation secrets server-side; use at least 128 bits of random entropy, short validity, single-use atomic redemption, attempt limits, revocation and a self-invite prohibition. Do not authorize using user_metadata. No public table writes; restricted RPCs validate payload limits and immutable ownership. Security-definer internals live in a private schema with fixed search_path, explicit caller checks and revoked PUBLIC execute. Public wrappers are invoker functions with explicit authenticated grants. Clients cannot publish, create grants, expand their own scopes, or read another client's feed.

Publishing creates an immutable staging revision owned by the farrier. Photos are resized, decoded/re-encoded JPEG pixels without original metadata, uploaded into a new private sharing bucket, and bound to the revision. Finalize verifies every asset and atomically replaces the visible revision. A failed/incomplete upload never becomes visible. Idempotent retries do not create duplicate visits; competing edits use revision checks. Remove unused staging assets using bounded cleanup. Client downloads use authenticated storage requests with live-grant policies, not public or long-lived signed URLs.

Ownership changes, horse deletion, or client reassignment revoke that horse's grant before publishing more updates. Server records are explicitly shared snapshots; a client's history stays visible until revoked or unpublished, rather than silently tracking private work-note changes. Client access is read-only even if a local user switches to Farrier mode.

## Accounts and lifecycle

Reuse AppleSignInChallenge and AppleSignInService with a client-specific session namespace and client-only observable coordinator. Never instantiate BackupSyncRuntime, bind SyncJournal, start business bootstrap, or create BusinessProfile when a client signs in. Mode switching preserves local business records. Separate auth namespaces avoid a client-only sign-out changing an existing farrier sync session. The same Apple identity may still resolve to the same backend user: account deletion must state that it removes all that account's cloud roles and access, and must clear both local sessions while retaining local business records.

Integrate the existing server-side delete-cloud-account flow, including unbound accounts, with sharing cleanup. Remove invitations/grants where the deleted user is owner or recipient and sharing assets owned by that account. Existing deletion fencing and live-session enforcement must deny access immediately, not only after a JWT expires. A farrier deleting their cloud account revokes clients' access to those cloud publications. Removing one farrier connection affects only that relationship, not the client's other farriers. Signing out clears the client feed and in-flight downloads. Client view data is initially memory-only and is cleared on app background/lock/sign-out; no offline sharing cache is introduced in this version. Offline displays a clear refresh state and never exposes previous-account data.

## Automatic updates and offline behavior

Clients refresh on launch, foreground and pull-to-refresh, and poll only while the shared feed is visible. Label the last successful update. Automatic updates mean the client need not re-import files; push notifications and background delivery are not promised.

After explicit horse access is granted, appointment updates are derived server-side from the authoritative committed backup records for that workspace. Only appointment date/time, service location name and the granted horse identities are projected. No arrival/safety/free-text notes or other clients' horses. The server applies the existing backup conflict policy first; sharing never accepts a competing client-supplied complete appointment snapshot. A server-side ownership/deletion check revokes a horse grant when its authoritative record changes client or is removed. A new invitation is required to share it again. This avoids a stale farrier device restoring a cancelled appointment or a former owner's horse access.

Summary publication requires the corresponding visit, horses and owner identities to be present in the authoritative synced graph. It includes their expected server record revisions. The server rejects stale revisions and invalid ownership, requiring refresh/review rather than overwriting. A failed/offline backup is shown as waiting to sync before sharing; existing backup machinery supplies durable retry. Summary publication remains explicit and retryable; never silently publish later edits to saved internal notes.

## Repository evidence and implementation choices

Current RootView always resolves business onboarding and owns background backup services. Add role routing above that branch and condition owner-only services on farrier role. BusinessView already hosts settings; add a mode switch there and equivalent client settings. Current auth lives in Features/BackupSync/AppleSignInService.swift and CloudAccountSession.swift; CloudAccountSession currently toggles backup preferences, so do not reuse it unchanged for clients. BackupSyncModel.configured creates a runtime on authentication and cannot be used as the client coordinator. Existing SupabaseConfiguration validates publishable credentials. Horse, Visit, VisitHorse, Appointment and Client have stable syncID identities. Existing Supabase schema uses ff_private tables and public RPC wrappers; preserve all business-backup policies.

The live worktree has unrelated Info.plist and project configuration edits which must remain untouched. Tests/builds use an isolated source copy with published configuration as already documented for visit summaries. Missing live Supabase configuration must be surfaced as unavailable; do not hardcode credentials or repair unrelated config.

Builder may decide concrete names, file boundaries, RPC parameter representations, native navigation layout, polling interval and bounded payload limits within these rules. No new production dependencies. No associated-domain provisioning is required: code entry and manual share are the first invitation mechanism.

## Validation and delivery

Add focused Swift tests for role defaults/preservation, allowlisted publication projections, selected-horse isolation, appointment projection and removal, invitation lifecycle, authentication epochs/cancellation, feed clearing and upload/finalization failures. Add simulator flows for client entry/join/feed/settings and farrier publish/access management using isolated fixtures, plus native accessibility-size validation. Validate iOS 18 and the current available iOS 26 runtime. Re-run affected business onboarding, authentication and cloud-deletion contracts.

Write SQL contract tests with synthetic owner, intended client, unrelated client, unrelated farrier and deleted/revoked session. Cover guessing/expiry/single use/self invite, concurrent claims, unauthorized writes, per-horse scoping, asset isolation, finalization/idempotency, revocation, owner/client deletion and stale tokens. Apply schema in an isolated local database or approved rollback-based Development test environment. Never mutate production or use the user's phone/account.

Before requesting deployment approval, finish reviewable schema/client code, focused tests, simulator screenshots and diff review. Backend deployment is a separate final action requiring explicit approval under repository instructions. Report local/synthetic proof separately from live account delivery and physical two-account verification. Do not claim client delivery is live before its backend is deployed and verified.

## Builder check resolution

The reviewer asked whether farriers must use Backup & Sync and which device is authoritative for appointment/ownership changes. Both are settled above as engineering choices for the user's design approval: use the existing free farrier backup session/workspace; derive appointments and grant revocation from the authoritative server graph; require expected record revisions for explicit publication. No second farrier queue or independent workspace ownership system is introduced.
