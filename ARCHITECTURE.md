## Formatted Work Notes

The current local schema is V7. A lightweight V6→V7 migration adds optional
`VisitHorse.workNoteFormatting`. Existing notes remain plain text. Formatting
remains in the local store and carries into Visit Summary PDFs. Backup & Sync
continues transferring plain Work Notes using the existing protocol.

## Saved appointment time zones — December 14, 2026

A lightweight V5→V6 migration adds optional `Appointment.timeZoneIdentifier` without changing any start date.
New and edited appointments save a validated IANA time-zone identifier. Existing
appointments with no zone retain `nil` and ask for review in Message Client.
The editor displays the saved zone and lets the farrier choose the barn’s zone;
changing it preserves the absolute start time, which remains editable.
Messages, appointment displays and shared follow-up records use the saved zone.

Sync protocol 4 carries the optional zone and fences older clients once a V4
batch commits. Exact pending operations retain their original protocol on retry.
`supabase/updates/appointment_time_zones.sql` was deployed to Development and
Production on December 14, 2026; see
`docs/release/2026-12-14-ui-polish-time-zones.md` for migration receipts and checks.
The update also refreshes client-sharing projections when already installed.
Fresh sharing deployments use the current schema; the separate sharing backend
remains undeployed. Legacy records omit the field rather than inventing a zone
during restore.

## Client companion — December12,2026

`Features/ClientCompanion` owns role selection, separate client authentication,
read-only DTOs/transport, memory lifecycle, farrier access management and reviewed
publication. Client authentication reuses `CloudAccountSession` with its own
preference key and never activates `BackupSyncRuntime` or binds a sync journal.
Client deletion reuses the durable deletion controller in receipt-only mode;
matching farrier journals retain their deletion fence, unrelated journals remain
untouched. Accepted deletion clears both matching local role sessions.

Farrier sharing requires a freshly captured graph matching the acknowledged
journal with no active conflict/deletion fence. Summary publication explicitly
stages metadata-stripped derivatives, uploads them privately and atomically
finalizes one reviewed revision; retries reuse the operation. Native PDF sharing
remains independent. Client projections and authenticated image requests use
memory-only storage; epochs prevent late responses restoring cleared content.

The new private server schema restricts all access through live-session RPCs and
Storage policies. The existing deletion worker drains both original and shared
photo buckets before deletion checkpoints. Readiness defaults false until the
schema and updated worker are deployed together. Local PostgreSQL contracts use
minimal platform metadata stubs and do not prove hosted Storage HTTP or Apple
account delivery. See the approved client-companion spec and implementation report.

## Full free access — December 4, 2026

This user-approved policy supersedes historical Pro-only mutation and onboarding
paywall requirements below. Every current app workflow remains fully usable
indefinitely without subscribing, including while subscription verification is
loading or unavailable and after Pro expires. Business setup leads directly to
Today; interrupted legacy subscription steps resume without a purchase gate.
RevenueCat continues to report true entitlement and handle optional Pro purchase,
restore and management. Pro supports ongoing development; it does not unlock an
exclusive current feature. Today offers one inline invitation after a saved
completed visit, below work actions and outside an active visit. Not Now or
opening Pro permanently consumes the invitation in local preferences. The
upgrade screen always has Done; it never opens automatically. No schema, hosted
configuration, product pricing or production billing changes are required.

## Appointment and visit workflow refinement — 2026-10-27

Planned services stay on AppointmentHorse (or the horse default) and appear in
Visit as unconfirmed proposals. Starting a visit and selecting Serviced do not
create WorkItems. Record as Performed or Add Service explicitly records actual
work; visit-specific replacements and prices never modify the plan or catalog.
Existing saved WorkItems retain their recorded meaning.

Save Progress persists valid dirty drafts without completing them. Pending notes
and Not Serviced reasons are allowed. Outcome changes preserve notes, photos,
and recorded services; a Not Serviced/service conflict blocks completion until
the farrier reviews and explicitly removes entries or changes the outcome.
All-not-serviced attendance can complete without creating billable work.

The matching sync validator was deployed to FarrierFlow Dev on 2026-10-27 as
migration `20261027143913` (`preserve_visit_progress_and_attendance_notes`).
Hosted rollback-only contracts verify the new states and existing service/schedule
deletion preservation. Function permissions and existing business records are unchanged.

# FarrierFlow Architecture

## Independent schedule removal and recorded work (2026-10-25)

The Visit is the historical work aggregate and can outlive its source Appointment.
Schedule removal detaches Visit.appointment and preserves work, photos and invoice
sources. Recorded Work has the sole aggregate-deletion entry point; that action
removes Visit-owned records and photos without deleting the Appointment. Detached
unfinished work remains resumable from Recorded Work and is excluded from Today's
active scheduling projection. No new persisted property or local migration is
required. The matching Dev sync validators preserve all relationship checks when
a source Appointment is present and accept its deliberate absence.

## Appointment service planning (V5)

V5 adds an optional `AppointmentHorse.plannedService` relationship, separate
from `Horse.defaultService`. A selected service applies only to that appointment
and takes precedence when the visit starts; an absent choice preserves the
existing horse-default proposal. Services and prices become WorkItem snapshots
only when explicitly recorded as performed. Appointment membership and service choices remain fixed after
a visit starts. V1–V4 schemas remain frozen; V4 upgrades through a lightweight
migration. Sync includes the optional `plannedService` service UUID and accepts
legacy records that omit it. The matching backend contract was deployed to FarrierFlow Dev on 2026-10-18.
Production configuration and physical-device release acceptance remain separate.

## Architectural Goals

FarrierFlow is a local-first, iPhone-only SwiftUI application. Slices 1 through
5A provide connected records, Visit completion and Horse History,
VisitHorse-owned photographs, structured Services and WorkItems, immutable
Invoices, structured manual Payment evidence, native PDF sharing, owner setup, and the Run Sheet
hub. Completed Slice 7 adds transient next-appointment assistance through the
existing Schedule and Visit boundaries. Release 1.0 keeps Apple as processor
while RevenueCat supplies entitlement, Offering, purchase, and restore state
behind FarrierFlow's subscription boundary. The app adds no FarrierFlow server,
CloudKit, account, business-data synchronization, or analytics SDK; RevenueCat
is its sole third-party package and network service.

### Unreleased solo backup and sync

Current development adds optional, free Apple authentication and the approved
Supabase SDK. SwiftData stays authoritative offline. Account-free use and Pro
mutation gates are unchanged. Workspace RPCs use stable UUIDs, durable exact
operation retries, full-transaction cursors and conservative merges. Private
original JPEG protection is acknowledged separately from metadata.

Unresolved same-record conflicts survive later remote commits until explicit
review, while unrelated fields can continue merging. Photo sync reads, decodes
and hashes bytes on a feature-owned actor; an in-memory verification cache stores
only record/digest and file fingerprints, including inode, size, modification
and change timestamps. Changed or replaced files are fully revalidated. Save
invalidation filters relevant entities before buffering, coalesces adjacent
saves, and excludes identifiable journal-only checkpoints from business screens.

Reviewed recovery archives original invoices locally, outside cloud batches,
and applies exact-WorkItem billing holds. Protocol 2 refuses new
billing against committed holds. Protocol 3 supports explicit record deletion,
detached invoice sources and completed Visit corrections. It releases a hold
only when its existing invoice is explicitly deleted in the same transaction;
local-only archived holds remain protected. Explicit profile review and one atomic local
save preserve original numbers, currency and payment snapshots. Unacknowledged
holds and local-only history never imply whole-business cloud protection.
Independent archive details/PDFs need no session or SDK, including after cloud
deletion. Read-only archive projections disable autosave; foreign validation
save notifications are filtered at publication before SwiftUI can buffer them
beyond their container lifetimes. General dependency conflicts review the exact
deferred transaction and save only a fully validated chosen graph and cursor.
On iOS 18, history and recovery use native independent navigation-stack sheets
to avoid a reproduced deep-stack collection layout loop; iOS 26 retains pushes.

This is not a release or real Apple/two-iPhone acceptance. Server-only deletion
secrets and retry scheduling remain configuration gates. Current evidence is in
`docs/handoffs/solo-sync-backend.md`.

The dependency direction is:

```text
SwiftUI View
    ↓
@Observable feature model
    ↓
Domain rule or use case
    ↓
SwiftData ModelContext
```

Views render state and send user actions. Feature models coordinate screen
behavior. Pure business rules remain independent of view code. SwiftData is the
local source of truth.

## Source Organization

Source ownership through completed Slice 7 uses the approved feature-first
structure:

```text
FarrierFlow/
├── App/
│   ├── FarrierFlowApp.swift
│   └── RootView.swift
├── Core/
│   ├── DesignSystem/
│   │   ├── ColorTokens.swift
│   │   ├── FarrierFlowSurface.swift
│   │   ├── StatusBadge.swift
│   │   ├── RecordNavigationLink.swift
│   │   ├── ElevationTokens.swift
│   │   ├── SpacingTokens.swift
│   │   └── Typography.swift
│   ├── Persistence/
│   │   ├── ModelContainerFactory.swift
│   │   ├── Schema/
│   │   └── Migrations/
│   ├── DateAndTime/
│   │   └── CalendarRules.swift
│   └── Utilities/
│       ├── FeatureAlert.swift
│       └── TextNormalization.swift
├── Features/
│   ├── Onboarding/
│   ├── Today/
│   ├── Schedule/
│   ├── Clients/
│   ├── Barns/
│   ├── Horses/
│   ├── Visits/
│   ├── Photographs/
│   ├── Services/
│   ├── Business/
│   ├── BusinessProfile/
│   ├── Subscription/
│   ├── Export/
│   └── Invoices/
└── Resources/
    ├── Assets.xcassets
    └── Localizable.xcstrings
```

This tree shows implemented ownership through Slice 5A and the committed Slice
7 assistant units.
`Features/Onboarding/` owns derived setup readiness and sequencing.
`Core/Utilities` contains
only utilities genuinely shared by active features with no clearer domain
owner. Next-appointment assistance remains Schedule-owned and reuses Visit and
Appointment routes rather than adding a feature directory. Export currently
contains only its approved version-1 format and CSV foundation on `main`; its
remaining implementation is paused for release. Subscription owns the
RevenueCat adapter and app-owned access/paywall projections.
Later features such as backup and Settings receive ownership only after each
capability is active. No empty directory or destination is created for deferred
work.

Within a feature, organize by responsibility:

```text
Features/Horses/
├── Models/
├── Views/
├── Components/
├── HorseListModel.swift
├── HorseEditorModel.swift
└── HorseRoutes.swift
```

A component stays inside its feature unless at least two features genuinely
share the same behavior and presentation. There is no global `ViewModels`
directory.

## App Composition

`ColorTokens` owns the adaptive app palette, including Light, Dark, and
Increased Contrast resolution. Feature views use semantic roles rather than
RGB literals. The global accent and launch assets mirror the appropriate brand
and canvas values for system rendering before SwiftUI starts. Native navigation,
materials, alerts, destructive roles, pressed states, and disabled behavior stay
system-owned. `farrierFlowPrimaryAction()` keeps native prominent-button geometry
and supplies a contrast-safe foreground; `StatusBadge` pairs semantic color with
text and a symbol in the invoice detail header. List-row statuses use native
`.badge(Text(...))`, with plain inline status text at accessibility sizes to preserve
record width; no custom row-heading or badge-placement component is needed.
`RootView` hides navigation-link disclosure indicators through the native
environment modifier. `RecordNavigationLink` also supports iOS 18, whose List
rendering ignores that modifier: the visible label uses a transparent native link
behind it, with the native link retained as its accessibility representation.
Existing values, destinations, and navigation paths are preserved. Invoice PDF
colors remain a separate print-only boundary.
Dynamic color and elevation providers are explicitly nonisolated: SwiftUI may
resolve UIKit colors on its asynchronous renderer. They capture only immutable
values and read the supplied traits; no app state or UI work belongs there.

`FarrierFlowApp` creates the production `ModelContainer`, one
`PhotographLibrary`, and one `SubscriptionAccessModel`, then supplies them
through SwiftUI's environment. The small composition value owns the concrete
Photograph file store and RevenueCat subscription client; it is neither a mutable
global singleton nor a service locator.

`RootView` owns one deterministic first-run router, the root `TabView`, and the
selected tab. `OnboardingExperienceModel` persists a versioned completion
marker, current incomplete step, and two first-use hint flags in `UserDefaults`;
none of that state belongs to SwiftData or changes entitlement. A fresh install
sees Business, Briefing, and Subscription before the operational tabs. Briefing
and Subscription are represented by a typed native `NavigationStack` path above
the Business root.
Resolving a persisted step reconstructs every preceding route, while popping a
route persists the newly active step without deleting already-saved domain
data. A same-version legacy Workflow marker from an interrupted build is
normalized to Business when identity is invalid or Briefing when identity is
valid. The old Welcome marker normalizes to Business, the new Briefing marker
uses its own raw value, and the onboarding version remains `1`.

Business, Briefing, and Subscription render their centered onboarding hero inside a
native `ScrollView`. iOS 18 scroll geometry toggles only the centered toolbar
title as the hero leaves the viewport; the `NavigationStack`, back button,
interactive pop gesture, toolbar material, safe areas, and route persistence
remain system-owned. Briefing has no runtime splash or artificial delay.
Business Continue, Briefing Continue, and onboarding Subscription Continue use the
same native prominent button treatment without adding custom label height;
all three onboarding screens share the adaptive brand background, including
their safe-area action regions. The shared pinned-title scroll surface also
keeps the navigation bar on that background, while form controls use a raised
brand-toned surface. `FarrierFlowApp` applies the San Francisco Rounded design
at the root, while semantic text styles and monospaced numeric overrides remain
owned by their views. None participates in routing or completion state beyond
sending its existing action. Briefing's workflow context is one equal-weight
vertical semantic sequence whose grouped accessibility labels announce each
stage's purpose and ordered position. Its entire visual hierarchy reveals from
top to bottom, with light haptics synchronized only to the four workflow rows.
Reduce Motion exposes all content immediately and suppresses those automatic
haptics. Continue actions and subscription selection use SwiftUI's native
sensory-feedback modifiers without influencing routing state. Business keeps
its hero and identity form in one vertically balanced scroll composition that
can still move for the keyboard or Dynamic Type.

1. Today
2. Schedule
3. Clients
4. Business

Each tab owns a separate `NavigationStack` and path. Switching tabs therefore
does not discard navigation state or combine unrelated routes. On iOS 27,
Business uses the native `.prominent` tab role at the trailing edge, separate
from Today, Schedule, and Clients. Earlier systems use four ordinary native
tabs. No search role, custom tab bar, or custom transitions are used.

Today opens physical stops in a native Stop Details sheet with medium/large
detents and its own `NavigationStack`. Its individual appointment links reuse
Schedule's `AppointmentDetailView` and `AppointmentEditorView`; Schedule still
opens those records directly. Stops are read-only groups of saved location,
exact start time and work state, never merged appointment records. Saved changes
refresh both tabs from the shared SwiftData container. The stop sheet retains its
physical group while it has appointments, and follows a moved member only when
that group becomes empty. Native tab histories remain independent.

Owner setup applies an onboarding-only name preflight before reusing the single
BusinessProfile validation and save boundary. The preflight permits letters,
numbers, and spaces and rejects a conservative whole-word English vulgarity
set; the ordinary full Business Profile editor and previously valid business
records retain their existing rules. An
interrupted launch resumes from its small persisted step marker and preserves
saved identity. A valid profile does not skip an explicitly resumed Business
route, because that route may have been reached by native back navigation. A
workspace with valid identity and no legacy completion marker is intentionally
treated as completed compatibility state. Stale or mismatched interrupted
markers restart safely at Business.
Business setup also offers optional reusable service names and prices, using
Services' shared fields and validation. BusinessProfile saves those draft Services
atomically with identity and the selected business currency. Services remain the
single catalog, accessible from My Business and contextual appointment creation.
Missing locations, horses, clients and services can be created without discarding
an appointment draft. Service Location, customer-record, contact, and owner-default
setup remain contextual.

`RootView` resolves subscription access, onboarding, and owner-setup readiness
independently. Onboarding reads `SubscriptionAccessModel` only when choosing
whether to skip or present the existing paywall. Pro completes that handoff;
Free and Unavailable can continue into the existing safe read-only app, and
Retry remains available. Saving onboarding identity and its optional initial
Services is the narrow setup exception to ordinary Pro mutation gates; contextual
service creation and operational business mutations remain Pro-only.

Local onboarding/readiness resolution precedes service startup. After local
content has had a display frame, RootView starts analytics, subscription
verification, photograph reconciliation, and the existing cloud observers.
RevenueCat construction is deferred until first use; analytics buffers early
typed events until startup. Existing business records stay readable while
verification is pending, with mutations still denied. Startup verifies access
without requesting offerings; the shared Subscription screen loads products
and introductory eligibility when opened. No persisted entitlement bypass is used.

The RevenueCat adapter also projects each StoreKit product's numeric price and
currency code alongside its localized display price. The localized string stays
authoritative for display; a pure rule compares twelve monthly prices with the
yearly price only when both positive values share a currency, then exposes a
rounded savings percentage. Onboarding selects the available yearly plan by
default, falling back to monthly when yearly is unavailable. Continue resolves
to read-only when selection is absent or stale, and to the existing purchase
operation only for a currently available selected plan. Trial,
renewal, cancellation, restore, retry, and legal behavior remain projected from
the existing subscription boundary.

## Route and Presentation Ownership

- Onboarding owns first-run presentation and its small non-domain preferences.
  It calls existing BusinessProfile and subscription boundaries; it does not
  retain Services or Barns feature models, determine entitlement, or duplicate
  domain rules.
- Today owns the action-led Run Sheet hub, ranked next-action projection,
  chronological appointment workline, setup-readiness projection, and
  Today-specific routes. Its promoted Appointment or Visit summary replaces
  that record's immediate list row instead of duplicating it. Appointment
  creation remains owned by Schedule; invoice and owner-setup recovery continue
  through their owning features.
- Schedule owns appointment lists, appointment detail, appointment creation,
  appointment editing, next-appointment suggestion rules, current-graph
  projection, the transient assistant, and its immutable editor seed. Its unbooked
  follow-up projection derives overdue and next-seven-day suggestions from each
  horse’s latest completed serviced work and current interval, excluding unfinished
  bookings/work. The optional seed reference is rechecked against fresh persisted
  work and bookings before the ordinary editor saves; no reminder state is stored.
  Schedule also owns transient appointment-message drafts, recipient/horse scoping,
  optional note inclusion and a pushed message-preparation screen with manual
  text/email/share handoff. A scoped native-back guard protects edited text. Native email uses
  escaped HTML; the default-email-app fallback uses an encoded plain-text mailto. Fresh reads
  prevent handing off an outdated draft; no delivery status or message history is stored.
- Visits owns Visit start, in-progress editing, progress saving, completion,
  correction, detail presentation, and Visit-specific validation. Completed visits
  also offer a client-facing summary with explicit client/horse scoping, performed service
  snapshots, optional saved work notes, photos, billing and next appointments. Save stores
  the export choices locally for that visit. Changed notes and billing require fresh
  approval when reopened. A thumbnail stack opens
  a pushed photo gallery with explicit inclusion; PDF photo captions identify horse/date.
  Selected-content fresh reads block stale handoff. The shared UnsavedChangesNavigationGuard
  protects unsaved message and summary drafts. Protected temporary PDFs are cleaned up
  on exit. The preview and manual share actions use the current saved choices.
- Photographs owns camera and picker ingestion, normalization, file storage,
  VisitHorse collections, deletion, and reconciliation.
- Services owns the catalog, default prices, active availability, Horse default
  selection, and recorded WorkItem editing inside Visits.
- BusinessProfile owns the single reusable invoice identity and contact editor.
- Subscription owns stable Apple product identifiers, the RevenueCat `pro`
  entitlement/Offering adapter, purchase and restore operations, native
  paywall, Manage Subscription, and the Today read-only notice. It owns no
  business record and passes no custom App User ID.
- Invoices owns Client-specific eligibility, atomic generation, immutable
  projections, list/detail state, structured manual Payment transitions,
  deletion, native PDF rendering, temporary-file lifetime, and sharing.
- Clients owns client list, client detail, and client creation.
- Horses owns horse list/detail/editor behavior reached from client or
  service-location context.
- Barns owns the Service Locations list, service-location detail, and
  service-location editor.
- Business owns the global Operations (Service Locations, Services, Invoices)
  and Settings (Business Profile, Subscription, Backup & Sync) directory.
  Its read-only Overview sums validated unpaid Invoice snapshots using checked
  integer arithmetic in the saved business currency. It counts distinct Visits
  by completion date in the local calendar month, with a half-open month range.
  Metrics open the shared Invoice list's unpaid filter or a monthly completed
  Visit list linking to the existing Visit Detail. Fresh read contexts and
  save/sync/foreground/month-boundary refresh keep the projection current;
  no new persisted totals, financial records, conversions, or editing flows exist.
  Its Support group opens native Help & Support and About screens, with published
  support/contact/legal links and a footer from the installed bundle version.
  Clients keeps its Add Client action and contextual record links. The two
  stacks reuse `RecordNavigationDestinations` and the existing feature views;
  navigation does not duplicate editors, persistence, or subscription rules.
- No generalized Settings route, screen, folder, toolbar item, or empty
  destination exists through Slice 7. Business Profile remains the
  concrete owner-configuration destination. Settings may be introduced later
  only when concrete settings require a destination. Subscription does not
  create a generalized Settings screen.

Appointment Detail owns the entry into Visits: Start Visit when none exists,
Resume Visit while in progress, and View Visit after completion. Today may
resume the same Visit editor directly; completion dismisses back to Today so
the projection can surface eligible invoice work. Visit Detail is shared by
Appointment Detail and Horse History and exposes the recoverable Schedule-owned
next-appointment assistant. The Unit 5 handoff passes only a
successfully completed Visit identifier and waits for the Visit editor to
dismiss before Today or Appointment Detail presents that assistant. Horse
Detail owns its completed-history projection and routes to Visit Detail.
Business Overview also opens the current month's completed Visits, reusing
that same detail. No Visit tab or general history browser is added.

Client Detail owns Create Invoice. Successful generation replaces the creation
route with Invoice Detail. Invoice list and Business Profile are also reachable
from Business; no Invoice tab or custom document browser is added.

The presenting feature owns sheet presentation state and any transient context,
such as a preselected client. The presented editor owns its draft, validation,
Save, and Cancel behavior. A nested service-location sheet returns the newly
created location to the horse editor without creating a persisted Client–Barn
relationship. When no Client exists, the horse editor may present Client
creation and select the saved Client without discarding its existing draft.

Navigation routes carry SwiftData persistent identifiers or small immutable
route values, not live `ModelContext` instances. A destination resolves the
record inside its current context and handles a missing record as an
unavailable state.

## State and Concurrency

Feature models that mutate interface state are `@MainActor @Observable`.
Examples include list coordination, editor drafts, validation messages,
selection, sheet state, and navigation actions.

Actor-neutral types include:

- Immutable domain values.
- Pure validation and normalization rules.
- Calendar calculations that receive an explicit `Calendar`.
- Persistence schema declarations that do not coordinate UI state.

Do not mark actor-neutral values `@MainActor` merely because a view consumes
them. Do not move `ModelContext` across actors. Persistence mutations initiated
by a feature model occur on the feature model's main-actor context.

`SubscriptionAccessModel` is also `@MainActor @Observable`. `SubscriptionClient`
projects RevenueCat CustomerInfo and the current Offering into app-owned values.
The model publishes loading, free, pro, or unavailable access plus independent
plan and operation state. It retains the last confirmed access on refresh
failure, listens for CustomerInfo updates, and exposes no RevenueCat or StoreKit
objects to business features.

Existing feature views read access state at their mutation-entry boundary.
They continue passing ordinary actions to their existing feature models only
while full access is current. Existing feature models, domain rules, and
SwiftData models do not import RevenueCat or StoreKit. An already-open Visit editor also
checks access before explicit or background persistence.

The Today hub model fetches and converts cross-feature records into immutable
summary values before rendering. SwiftUI views never traverse the complete
SwiftData graph to rank actions. Ranking is deterministic: an in-progress Visit
comes before the next scheduled Appointment, first-Client activation,
uninvoiced completed work, unpaid Invoice attention, and general appointment
creation. Missing Services and Service Locations recover inside Visit work
recording and Appointment creation instead of competing for attention on Today.
When two candidates have equal rank, stable date and persistent-identity
ordering resolves the tie.

Image normalization and display downsampling use bounded ImageIO work away from
SwiftUI rendering. SwiftData contexts stay on the main actor. One feature-owned
actor holds an explicit permit across every await in Photograph add, delete,
photo-aware Visit discard, and reconciliation. Image display reads remain
nonexclusive and tolerate completed deletion.

## Persistence Containers

`ModelContainerFactory` has explicit configurations:

- Production: a persistent on-disk store using the current versioned schema.
- Preview: an in-memory store populated only by preview-specific fixtures.
- Test: an in-memory store by default, with an explicit temporary on-disk
  configuration for store-reopening tests.

The app must fail visibly if the production container cannot be created. It
must not silently replace a failed durable store with an in-memory store.
Preview and test fixtures never enter production startup code.

The released store identity remains `FarrierFlowV1`. `FarrierFlowSchemaV1` is an
immutable historical snapshot of the original 15-model graph, while
`FarrierFlowSchemaV2` is current and adds required BusinessProfile currency
ownership. A lightweight V1-to-V2 migration supplies USD for existing profiles
and preserves every existing integer amount without conversion. Future schema
changes must preserve the production store identity and require an explicitly
designed and tested migration.

Subscription access is not persisted in SwiftData. Entitlement loss, restore,
renewal, grace, expiration, or revocation cannot add, delete, hide, repair, or
rewrite any business record or Photograph file. Read-only screens use the same
container and canonical files as full-access screens.

Invoice Paid/Unpaid mutation is centralized in `InvoicePaymentUseCase`. An
Unpaid Invoice owns no Payment; a Paid Invoice owns exactly one valid completed
Payment whose inverse, currency, and amount match the Invoice. The use case
changes status and evidence atomically and validates the graph before saving.

## Domain and Persistence Boundaries

Views do not create fetch descriptors, insert models, save contexts, delete
records, or traverse persistence relationships to enforce business rules.
Feature models perform those operations directly through their `ModelContext`
or call a small domain use case when a rule is shared or independently
testable.

The active slices do not add a generalized repository layer. A focused
repository is justified only when a real persistence boundary cannot be
expressed clearly with `ModelContext`. There is no protocol around every
concrete type and no dependency-injection framework.

Deletion uses one fresh RecordDeletionPlan for the warning and commit. It
cascades operational dependencies, preserves other horses in shared visits,
and removes empty appointments/visits. Saved invoices remain independent
financial snapshots; their source/client links detach without changing values
or payment evidence. Paid and unpaid invoices can be deleted separately.
The shared native sheet does not mutate on cancellation. Changed dependencies
require another confirmation; save failure rolls back the graph and quarantined
photos. SwiftData relationship rules remain a second line of protection.

### Persistence Storage Optionality and Domain Requiredness

SwiftData stores the required to-one relationships on `Horse`, `Appointment`,
and `AppointmentHorse` as optional so iOS 18 can nullify inverse references
safely during deletion. The domain contract remains required: a Horse must have
a Client and current Barn, an Appointment must have a Barn and at least one
valid join, and every AppointmentHorse must have both an Appointment and Horse.

The shipping schema applies the same storage rule to `Visit.appointment`, `Visit.barn`,
`VisitHorse.visit`, and `VisitHorse.horse`. These relationships are optional in
SwiftData storage for iOS 18 deletion compatibility. All remain domain-required
except Visit.appointment, which may be nil after deliberate schedule removal.
`Visit.startedAt` and its service-location name snapshot remain
non-optional scalar data; the address snapshot remains optional because a Barn
address is optional.

Editors and feature models require these selections, controlled creation paths
construct complete graphs, and complete-graph validation runs immediately
before every save. It rejects missing relationships, a Horse outside the
Appointment Barn, and duplicate Horse membership. SwiftData optionality and
`minimumModelCount` are not relied on as domain validation.

It applies the same representation rule to `Photograph.visitHorse`.
Photograph ownership remains domain-required and inverse-validated. Production
supports only Photograph creation and deletion; no update or reassignment path
exists after insertion.

The shipping schema applies the same optional-storage/domain-required rule to
Service, WorkItem, BusinessProfile, Invoice, InvoiceVisit, and InvoiceLineItem
relationships. `Invoice.client`, `InvoiceVisit.invoice/sourceVisit`, and
`InvoiceLineItem.invoiceVisit/sourceWorkItem` are required by domain validation.
Each WorkItem may have at most one inverse InvoiceLineItem, while one source
Visit may appear in separate InvoiceVisits for different Clients.

### Photograph File Transactions

The canonical file is derived from Photograph UUID under
`Application Support/HoofPhotographs`; SwiftData stores no path. Temporary and
quarantine directories live beneath the same protected root so moves are
atomic on one volume.

Add writes and validates a normalized temporary JPEG, moves it to the
collision-safe canonical URL, then inserts and saves metadata. A failed save
rolls back the context and removes the canonical orphan. Delete first moves the
canonical file to quarantine, then deletes metadata; a failed save restores the
file. In-progress Visit discard applies the same quarantine pattern to every
owned photograph.

Launch and protected-data-availability reconciliation fetches all Photograph
metadata and safely inspects every managed directory before planning any
mutation. It restores a unique quarantine for existing metadata and purges only
strictly named managed temporary, quarantine, or canonical orphans. Ambiguous,
unknown, malformed, directory, and symbolic-link entries fail safe or remain
untouched. The filesystem state is the idempotent crash-recovery record; there
is no journal or background task.

### Invoice Transactions and PDF Boundary

Invoice eligibility derives Client-owned WorkItems from completed Visits. A
selected Visit contributes all and only that Client's uninvoiced WorkItems; the
same mixed-client Visit may therefore be snapshotted in different Invoices.
Generation uses an isolated action context and one validated save for the next
number, Invoice, InvoiceVisits, InvoiceLineItems, and WorkItem billing inverses.
A failed save rolls back the complete graph and does not consume the number.

Generated financial content is immutable. Detail projection and PDF content use
only Invoice snapshot models. The native renderer creates US Letter pages on
demand, and a feature model owns the temporary file until the system share sheet
finishes. Cleanup is best-effort and idempotent; PDF failure never saves or
mutates the Invoice.

Record Payment creates one full-total manual Payment and changes status to Paid
in one validated save. Mark as Unpaid deletes that evidence and restores the
outstanding status in one validated save. Explicit paid or unpaid deletion
removes invoice snapshots/payment evidence and releases its WorkItem links/holds,
preserving operational work and photos. Completed Visit correction is allowed
with invoiced work: source lines detach and matching WorkItems receive billing
holds, preserving saved financial values and preventing accidental repeat billing.
Both initial completion and correction may leave every horse Not Serviced,
with an optional reason and no performed WorkItems.

Reads never force-unwrap stored relationships. If corrupted or externally
invalid persisted data is encountered, views render an unavailable value or
state and feature models surface an error instead of crashing. Controlled
application writes must never create such a graph.

Horse relocation is also a cross-record mutation rule. For every
`AppointmentHorse`, the Horses feature resolves the Appointment's Visit. An
Appointment with no Visit or an in-progress Visit blocks relocation regardless
of scheduled date. An Appointment with a completed Visit does not block it.
Missing or invalid relationships fail closed. Add Existing Horse uses the same
rule. Relocation never moves, deletes, or rewrites Appointment, Visit, or
snapshot data.

Complete-graph validation requires the Horse's current Barn to match the
Appointment Barn while no Visit exists or while its Visit is in progress. A
completed Visit permits later current-Barn divergence because the historical
location is preserved by immutable Visit snapshots.

## Feature Communication

Features communicate through:

- SwiftData persistent identifiers in routes.
- Immutable transient creation context, such as a preselected client or barn.
- Explicit completion values from sheets.
- SwiftData updates observed from the shared app container.

Features do not retain one another's feature models or use notifications as an
internal event bus. The database graph is authoritative; no Client–Barn shortcut
or duplicated derived ownership is persisted.

Appointment creation is Schedule-owned and reusable from Today. Horse editing
is Horses-owned and reusable from Clients and Barns. This reuse is initializer
and route based, not a global coordinator.

Visit start is Appointment-owned entry into a Visits-owned workflow. Visit
routes carry persistent identifiers. The Visit feature does not retain
Schedule or Horses feature models; the shared SwiftData graph remains
authoritative.

## Dates and Calendar Behavior

Persist appointment starts as absolute `Date` values. Present and group them
using the user's current calendar and time zone. Today queries use an injected
or explicitly supplied `Calendar` to calculate the local start and end of day,
which keeps daylight-saving and test behavior deterministic.

Schedule uses separate Scheduled and Completed projections. Scheduled includes
all appointments without a completed Visit. “Past appointments to review” shows
those before the current local day boundary, oldest first, with original dates;
upcoming sections retain their chronological day grouping. A native counted
DisclosureGroup defaults collapsed when matching current/upcoming work exists
and expanded for a past-only list; an explicit expansion choice stays local to
the screen session. Needs review is a neutral display status for past records
without a Visit; in-progress and completed work retain their saved truth.
Past rows expose native record/resume and reschedule swipe actions with full
swipe disabled. Their one-shot route intent rechecks fresh Visit truth inside
Appointment Detail before opening the existing editor or completed history.
Past detail reuses
record/resume work and the ordinary rescheduling editor. Explicitly confirmed
Cancel Appointment removes scheduling through the existing deletion transaction
and preserves recorded Visit/work/photo/invoice history. No cancellation state,
no-show inference, or time-based resolution is persisted. Foreground, significant
time changes and a local-midnight task refresh the date partition. Completed
includes completed appointments across dates, newest first.
Each reload copies values from a fresh context so a cached inverse cannot hide a
Visit completion. Each segment keeps its own service filter: appointment plans
for Scheduled, actual WorkItems for Completed. Business also exposes all-time
Recorded Work through the existing completed-Visit projection and destinations.

Next Appointment confirmation saves its immutable seed through the existing
AppointmentEditorModel, after rechecking current horse availability. Not Now
dismisses without creating anything. The explicit Schedule Next Appointment
footer action creates the appointment; either choice returns to Today.

Expected duration remains optional. The absence of duration does not create or
imply an end date. The first slice does not derive duration from horse count,
service data, or historical work.

The horse appointment interval is stored as weeks and defaults to six. It is
domain data for later scheduling assistance; the first slice does not
automatically create a next appointment.

`Visit.startedAt` records the actual work start and is the primary Horse History
date. `Visit.completedAt` is nil while in progress and is captured once on
successful completion. Neither timestamp changes during correction.

Horse History includes completed Visits only and orders its projection by
`startedAt` descending, `completedAt` descending, immutable
service-location-name snapshot ascending, and Horse name ascending. No
persisted ordering identifier is introduced solely for display.

## Validation and Error Handling

Validation has three boundaries:

1. Editor validation prevents invalid drafts from being saved.
2. Domain rules enforce cross-record invariants such as barn eligibility,
   duplicate appointment horses, permitted relocation, and permitted deletion.
3. Persistence errors are surfaced to the feature model and presented with a
   native alert while keeping recoverable draft state.

Saving a graph is one user action. Insert related records, validate the complete
graph, save once, and report failure without displaying success-shaped state.
Required-record disappearance is shown as a native unavailable state.

Start Visit atomically creates the Visit, immutable Barn snapshots, and one
pending VisitHorse per AppointmentHorse. Save Progress and Complete Visit use
explicit feature-model drafts. Completion requires every outcome to be
resolved, a valid performed WorkItem for each serviced Horse, no WorkItems
for not-serviced Horses, exact Visit-to-Appointment membership, and valid
relationships. Pending notes and unresolved work conflicts can be saved as
progress. All-not-serviced attendance may be completed without billable work.

Invoice generation similarly validates Business Profile, Client-specific
eligibility, one-time WorkItem billing, sequence monotonicity, snapshot
normalization, currency consistency, and checked integer totals before one save.
`BusinessCurrency` is the allowlist for USD, TRY, GBP, EUR, CAD, AUD, NZD, and
ZAR. BusinessProfile owns one code; Service, WorkItem, InvoiceLineItem, Invoice,
and Payment carry same-currency snapshots. Currency changes lock once any of
those monetary records exists, and PDF/export boundaries reject unsupported
codes. No layer performs exchange-rate conversion.
Status change and record deletion use focused atomic use cases. Every failure
surfaces human error copy without success-shaped navigation or partial state.

Dirty Visit drafts are not persisted per keystroke. Backgrounding makes a
best-effort call to the same Save Progress boundary. A failure can be surfaced
on activation only if the same process resumes. Process termination loses the
unsaved draft and any in-memory error; relaunch restores the last successful
save.

New Appointment drafts may read `defaultAppointmentDurationMinutes` from the
BusinessProfile once during draft creation. New Invoice drafts may read
`defaultInvoiceDueDays` and `defaultInvoiceNote` once. Later profile edits never
rewrite an open draft, existing Appointment, generated Invoice, or snapshot.
Every prefilled value remains visible and editable before save.

## Testing Architecture

Tests use fixture builders scoped to the test target. Fixtures create valid
minimal records first and expose explicit customization for the scenario under
test. They do not weaken production validation.

The current test layers are:

- Unit tests for normalization, required fields, six-week interval behavior,
  duration validation, horse eligibility, duplicate selection, deletion
  preflight, relocation eligibility, and Today and Schedule calendar
  boundaries and ordering.
- In-memory SwiftData tests for relationships, inverses, ownership, and delete
  rules.
- Temporary on-disk store tests that create the complete graph, close every
  reference to the first container, reopen the same store, and fetch and verify
  the complete graph.
- UI smoke coverage for the connected creation flow and native navigation where
  reliable automation adds value.

Visit coverage includes:

- Unit tests for Visit state, outcomes, dirty drafts, completion, correction,
  Visit-aware relocation, Appointment locking, and exact Horse History
  ordering.
- In-memory SwiftData tests for the Visit graph, optional relationship
  storage, inverses, ownership, and delete rules.
- Reopening tests for pending, saved in-progress, completed, corrected,
  discarded, and post-completion-relocation graphs.
- UI acceptance coverage from Start Visit through Horse History and relaunch.

Photograph coverage includes:

- Image orientation, bounded resizing, sRGB conversion, metadata stripping,
  collision, file-protection, and backup-eligibility tests.
- Add, delete, rollback, missing-file, quarantine, orphan, protected-data, and
  idempotent reconciliation tests.
- Deterministic suspension-point tests proving exclusive serialization and the
  16-available-photograph limit under concurrent adds.
- Persistent reopening and camera/photo-picker entry coverage.

Service and Invoice coverage includes catalog and WorkItem rules, mixed-client
eligibility, duplicate billing rejection, checked totals, sequence rollback,
immutable snapshots, status/deletion locking, persistent reopening, PDF content
and pagination, temporary-file lifetime, native sharing, and the full UI flow
from Client Detail through Paid history after relaunch.

Production, preview, and test container creation use the same schema
registration so tests cannot accidentally validate a different model graph.

Slice 5A coverage adds single-field owner-setup persistence, existing-user bypass, default
application and override behavior, deterministic Today action ranking,
scheduled and active-Visit Run Sheet projections, promoted-record
deduplication, accessibility progress semantics, and persistent reopening of
the revised BusinessProfile fields.

Release 1.0 subscription coverage adds RevenueCat CustomerInfo/Offering
projection, entitlement-update transitions, no-profile first launch, existing-data
read-only launch, mutation-control gating, editor entitlement loss, invoice PDF
availability, Restore/Manage presentation, and deterministic full-access UI
test injection. The checked-in StoreKit Configuration preserves Apple's product
contract; deterministic client tests cover purchase outcomes, while Apple
sandbox/TestFlight remains the production acceptance boundary.

## Platform Policy

The product minimum is iOS 18.0 and the app is built with the latest stable iOS
26 SDK. Every app and test target declares the iOS 18.0 deployment minimum.

Core behavior uses APIs available on iOS 18. iOS 26-only APIs are optional
enhancements guarded by availability checks. The same navigation, persistence,
validation, and accessibility behavior must work on both platform generations.
Standard controls, rather than simulated platform effects, provide the
appropriate appearance on each OS.

## Explicit Non-Goals for Release 1.0

- FarrierFlow-operated networking or server-backed repositories.
- CloudKit synchronization or backup.
- A dependency-injection framework or global service container.
- Third-party packages beyond RevenueCat, or a third-party design system.
- A generalized repository, global coordinator, or event bus.
- Unscheduled Visit horses, cancellation, no-show, or rescheduling state.
- Taxes, discounts, partial payments, payment processing, overdue automation,
  recurring billing, statements, custom numbering, invoice theming, accounting
  integrations, or notifications.
- Subscription accounts, custom server receipt validation, persisted
  entitlement state, weekly or lifetime products, writable free limits, team
  plans, and non-Apple billing.
- Completion of the remaining Slice 8 Export units before revenue launch.
- Background tasks, external draft files, or per-change autosave.
- Historical-date correction.
- A generalized Settings destination beyond the concrete Business Profile and
  approved owner defaults.
- Custom navigation, custom tabs, or custom iOS 26 visual effects.
