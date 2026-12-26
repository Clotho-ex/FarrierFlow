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

## Private client sharing — December12,2026

No SwiftData schema change. App mode is a preference; client authentication and
deletion receipts use separate protected Keychain namespaces. Client feed/history
and images are memory-only and clear on background, lock and sign-out.

The additive `supabase/schemas/client_sharing.sql` creates private connections,
per-horse grants, hashed invitations, bounded claim attempts, immutable publication
revisions/assets and optimistic publication slots. Stable sync UUIDs identify
sources; client IDs combine the connection with the source UUID. Source revisions
and relationship sets are checked before finalization. Appointments derive from
committed business records. Reassignment/deletion permanently withdraws grants;
original photo removal permanently withdraws its shared derivatives. Only explicit
client-note copies and selected re-encoded JPEG pixels become public-to-recipient
snapshots. Raw business tables and backup policies are unchanged.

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

## Schedule removal and Recorded Work (2026-10-25)

Removing an appointment or using Delete Visit outside Recorded Work deletes only
the scheduling record and its AppointmentHorse joins. The Visit retains its own
VisitHorse records, work snapshots, photos and invoice links with a nil source
Appointment. Completed and detached in-progress records remain accessible in
Recorded Work. Only that screen exposes Delete Recorded Work, which deletes the
historical aggregate and its photos while retaining any scheduled appointment and
immutable invoices. Existing parent-record deletion policies are unchanged.
No local schema migration is required; matching sync contract changes are deployed
to FarrierFlow Dev.

## Catalogue service deletion (2026-10-25)

Deleting a catalogue Service clears horse defaults and appointment plans, and
nulls the optional WorkItem service reference. Recorded names, amounts, currencies,
visit outcomes, photos and invoice links remain intact. Historical work remains
editable and invoiceable from its snapshots. Creating new work still requires an
active catalog Service. No local schema migration is required. The matching sync
contract update is deployed to FarrierFlow Dev.

# FarrierFlow Data Model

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

## Unreleased V4 sync and recovery addendum

The first-shipping description below is historical. Development preserves V1,
V2 and V3 and upgrades into V4 in the same `FarrierFlowV1` store. V3 adds stable
record UUIDs and a SyncState journal; V4 adds `WorkItem.billingHoldID: UUID?`.
Legacy absent/null means unheld. A non-null hold is permanent for that exact
identity: an opaque UUID, not an Invoice foreign key. Existing committed invoice
lines may remain, but new local/server billing against held work is refused.

SyncState JSON retains exact pending batches/protocol, baseline revisions,
conflict/rejection proof, photo receipts, deletion fences and version-1 local
invoice archives. Archives bind account/workspace and preserve a complete graph,
selected invoice-to-work UUID mapping, Int64 amounts, currency, payments and
issued snapshots. They contain metadata, not duplicate JPEGs, and never sync.
Recovery archives, holds, active graph and journal save atomically or all roll
back. Local history remains independently readable after sign-out/deletion and
is explicitly not cloud-protected.

## Scope

This document defines the implemented first-shipping SwiftData contract through
Slice 5A. The graph supports independent
clients and service locations, horses owned by
clients and currently located at one service location, barn-centric
appointments containing one or more horses, Visit records that preserve
performed-work outcomes and Horse History, Photograph metadata owned by
individual VisitHorse records, structured Services and WorkItems, and immutable
Client Invoices. The BusinessProfile also owns optional reusable
Appointment-duration and Invoice-due defaults introduced by Slice 5A.

This contract remains current through Slice 7. Next-appointment assistance is a
transient projection over the existing Visit, Horse, Appointment, and
AppointmentHorse graph; only the ordinary Appointment save boundary persists a
reviewed result. Slice 7 adds no model, field, relationship, schema version, or
migration stage.

SwiftData is the local metadata source of truth. Canonical Photograph JPEGs are
stored in Application Support and resolved only from their UUID. Invoice PDFs
are generated on demand from persisted snapshots and are not canonical records.
The Payment model records received-money evidence but does not process payments.
The current schema adds SyncState for the optional sync journal, as described
above. RevenueCat entitlement state remains outside SwiftData, and an
access-state transition never mutates this graph.

First-run onboarding state also remains outside SwiftData. Versioned completion,
the current incomplete step, and the seen state for the first-invoice and
first-payment hints are small `UserDefaults` preferences. They never identify a
customer, confer Pro access, mutate business records, or require a schema
migration. Existing stores with one valid BusinessProfile and no onboarding
preference are treated as already configured.

The removed Workflow presentation remains recognizable only as a legacy
same-version preference value so interrupted installations can resume safely;
it adds no model or migration.

## Relationship Contract

- A client can own multiple horses.
- A client can have horses at multiple service locations.
- A service location can contain horses owned by multiple clients.
- A horse belongs to exactly one client.
- A horse has exactly one current service location.
- A service location is not attached directly to a client.
- An appointment belongs to exactly one service location.
- An appointment contains one or more horses through `AppointmentHorse`.
- Every selected horse must currently belong to the appointment's service
  location.
- Client information for an appointment is derived from its selected horses.
- One appointment may contain horses owned by multiple clients.
- An appointment has zero or one Visit.
- A Visit belongs to one Barn and optionally retains its source Appointment.
- While linked, a Visit contains exactly one VisitHorse per AppointmentHorse.
- A VisitHorse belongs to exactly one Visit and one Horse.
- A Photograph belongs to exactly one VisitHorse and never changes ownership.
- A VisitHorse may own photographs while Pending, Serviced, or Not Serviced.
- An active Service may be recorded once per VisitHorse as a WorkItem; each
  WorkItem snapshots Service name, amount in integer minor units, and currency.
- One Invoice belongs to exactly one Client and contains one or more
  InvoiceVisits and InvoiceLineItems.
- One Paid Invoice owns exactly one Payment; an Unpaid Invoice owns none.
- A mixed-client Visit may appear in separate Invoices for different Clients.
- Each source WorkItem may belong to at most one InvoiceLineItem.
- InvoiceVisit groups one source Visit inside one Invoice and does not own the
  entire source Visit globally.
- Visit history displays immutable service-location name and optional address
  snapshots captured when Start Visit succeeds.

“Barn” is the persisted domain name for any service location, including a
commercial barn, private stable, or client residence. User-facing copy may use
“Service Location” where that is clearer.

Required to-one relationships use nullable SwiftData storage where deletion
needs to clear an inverse safely on iOS 18. This is a persistence
representation detail only. It does not make those relationships optional to
the user or to the product domain. Controlled creation and mutation paths must
provide every required relationship and validate the complete graph before
saving.

## Schema Versions and Migration

`FarrierFlowSchemaV1` is the immutable released 15-model snapshot.
`FarrierFlowSchemaV2` is current and adds `BusinessProfile.currencyCode`.
`FarrierFlowMigrationPlan` performs a lightweight V1-to-V2 migration, assigning
USD to existing profiles while preserving every stored minor-unit amount and
relationship unchanged. The production configuration name remains
`FarrierFlowV1`. Any later schema change requires an explicit version and
migration design before implementation.

## Client

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `name` | `String` | Required |
| `phone` | `String?` | Optional |
| `email` | `String?` | Optional |
| `notes` | `String?` | Optional |

### Relationships

- `horses: [Horse]` is the inverse of `Horse.client`.
- `invoices: [Invoice]` is the deny-rule inverse of `Invoice.client`.
- The relationship does not cascade. It records ownership of each horse but
  does not give Client ownership of the horse's persistence lifetime.
- There is no direct relationship to `Barn`.

### Validation

- `name`, after trimming surrounding whitespace and newlines, must not be
  empty.
- Optional text fields store `nil` when their normalized value is empty.
- Email and phone are optional. The first slice does not reject otherwise
  saveable records based on regional formatting rules.

### Deletion

A client may be deleted only when `horses` and `invoices` are empty. When either
relationship references the client, the feature model prevents deletion and presents a native alert
explaining which records must be retained or removed first. Neither Horses nor
Invoices cascade from a client deletion.

## Barn

### Meaning

`Barn` represents an independent service location. It may be a commercial barn,
private stable, or client residence.

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `name` | `String` | Required |
| `address` | `String?` | Optional |
| `contactNotes` | `String?` | Optional |

### Relationships

- `horses: [Horse]` is the inverse of `Horse.currentBarn`.
- `appointments: [Appointment]` is the inverse of `Appointment.barn`.
- `visits: [Visit]` is the inverse of `Visit.barn`.
- There is no direct relationship to `Client`.
- No Barn relationship cascades.

### Validation

- `name`, after trimming surrounding whitespace and newlines, must not be
  empty.
- Optional text fields store `nil` when their normalized value is empty.
- An address is not required to create a service location. Navigation or
  mapping actions remain unavailable until an address exists.

### Deletion

A barn may be deleted only when `horses`, `appointments`, and `visits` are all
empty. If any relationship exists, the feature model prevents deletion and
presents a native alert naming the records that must be reassigned, removed, or
retained. Barn deletion never cascades to horses, appointments, or visits.

## Horse

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `name` | `String` | Required |
| `safetyNotes` | `String?` | Optional |
| `appointmentIntervalWeeks` | `Int` | Required, defaults to `6` |

### Relationships

- `client: Client?` is the inverse of `Client.horses`. Optional in SwiftData
  storage for deletion compatibility; required by the domain contract and
  validated before save.
- `currentBarn: Barn?` is the inverse of `Barn.horses`. Optional in SwiftData
  storage for deletion compatibility; required by the domain contract and
  validated before save.
- `appointmentHorses: [AppointmentHorse]` is the inverse of
  `AppointmentHorse.horse`.
- `visitHorses: [VisitHorse]` is the inverse of `VisitHorse.horse`.
- `defaultService: Service?` is optional and must reference an active Service
  when present.
- No relationship cascades from Horse.

### Validation

- `name`, after trimming surrounding whitespace and newlines, must not be
  empty.
- `client` and `currentBarn` must resolve to persisted records in the editing
  context.
- `safetyNotes` stores `nil` when its normalized value is empty. It is
  unstructured Safety Notes text; V1 defines no warning taxonomy or collection.
- `appointmentIntervalWeeks` must be greater than zero and begins at six unless
  the user chooses another positive value.

### Relocation

`currentBarn` may change only when every AppointmentHorse membership resolves
to an Appointment with a completed Visit.

- Appointment with no Visit: blocks relocation.
- Appointment with an in-progress Visit: blocks relocation.
- Appointment with a completed Visit: does not block relocation.
- Missing or invalid relationships: fail closed and block relocation.

Scheduled time does not infer completion. A past Appointment without a
completed Visit still blocks relocation.

Add Existing Horse applies the same rule and excludes horses already assigned
to the destination. As a defensive invariant, an independently encountered
in-progress VisitHorse also blocks relocation.

Relocation never moves, deletes, retargets, or otherwise rewrites Appointment,
AppointmentHorse, Visit, VisitHorse, or snapshot data.

### Deletion

A horse may be deleted only when `appointmentHorses` and `visitHorses` are
empty. If an Appointment or Visit references it, the feature model prevents
deletion. Deleting a horse never deletes its client, barn, appointment, visit,
or join records.

Archiving and historical retention are intentionally not represented in this
schema.

## Appointment

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `startDate` | `Date` | Required |
| `notes` | `String?` | Optional |
| `expectedDurationMinutes` | `Int?` | Optional, no default |

### Relationships

- `barn: Barn?` is the inverse of `Barn.appointments`. Optional in SwiftData
  storage for deletion compatibility; required by the domain contract and
  validated before save.
- `appointmentHorses: [AppointmentHorse]` is required to contain at least one
  join and is the inverse of `AppointmentHorse.appointment`.
- `visit: Visit?` is the inverse of `Visit.appointment` and expresses zero or
  one Visit.
- Appointment owns the persistence lifetime of its join records.
- Appointment does not own Barn, Horse, Client, or Visit.

### Validation

- `barn` must resolve to a persisted record in the editing context.
- `startDate` is an absolute date and time. There is no required end date.
- `notes` stores `nil` when its normalized value is empty.
- `expectedDurationMinutes` is either `nil` or greater than zero.
- The appointment must contain at least one `AppointmentHorse`.
- Every joined horse's `currentBarn` must equal the appointment's `barn`.
- The same horse may appear no more than once in an appointment.
- Once a Visit exists, Barn and AppointmentHorse membership are immutable.
- Scheduled start, notes, and expected duration remain editable only when their
  mutation leaves the Visit graph unchanged and valid.

Expected duration is not derived from horse count. A new Appointment draft may
prefill it from the current BusinessProfile's optional owner default. The value
remains editable and is copied into the Appointment only when that draft is
saved. Existing Appointments never change when the owner default changes. When
duration is absent, Today and Schedule display only the start time.

### Deletion

Deleting an Appointment removes its AppointmentHorse records and detaches any
Visit. The recorded Visit, work, photos, Barn, Horses and Clients remain intact.

## AppointmentHorse

### Fields

AppointmentHorse has no scalar application fields in V1 or V2.

### Relationships

- `appointment: Appointment?` is the inverse of
  `Appointment.appointmentHorses`. Optional in SwiftData storage for deletion
  compatibility; required by the domain contract and validated before save.
- `horse: Horse?` is the inverse of `Horse.appointmentHorses`. Optional in
  SwiftData storage for deletion compatibility; required by the domain contract
  and validated before save.
- The join is owned by Appointment.

### Invariants

- The pair `(appointment, horse)` is unique within the appointment.
- `horse.currentBarn` equals `appointment.barn` when the graph is saved.
- Removing a join removes only appointment membership.
- Removing a join never deletes the horse.
- Once the Appointment has a Visit, membership cannot be added, removed, or
  replaced.

SwiftData relationship metadata does not replace the uniqueness check. The
appointment feature model prevents duplicate selection before inserting a join
and validates the complete set again before saving.

## Visit

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `startedAt` | `Date` | Required and immutable |
| `completedAt` | `Date?` | Nil in progress; set once on completion |
| `serviceLocationNameSnapshot` | `String` | Required, normalized, immutable |
| `serviceLocationAddressSnapshot` | `String?` | Optional, normalized, immutable |

Visit state is derived from `completedAt`; it is not redundantly persisted.

- `completedAt == nil` means in progress.
- `completedAt != nil` means completed.
- `completedAt` must not be earlier than `startedAt`.
- Normal editing and completed correction never change either timestamp.

### Relationships

- `appointment: Appointment?` is the inverse of `Appointment.visit`. Required
  when starting work; optional for retained history after schedule removal.
  A present reference and its exact membership are validated before save.
- `barn: Barn?` is the inverse of `Barn.visits`. Optional in SwiftData storage
  for iOS 18 deletion compatibility; required by the domain contract and
  validated before save.
- `visitHorses: [VisitHorse]` is the inverse of `VisitHorse.visit`, contains at
  least one valid membership, and uses cascade because Visit owns the joins.
- `invoiceVisits: [InvoiceVisit]` is the deny-rule inverse of
  `InvoiceVisit.sourceVisit`. It may contain entries from multiple Client
  Invoices for one mixed-client Visit.

The Barn reference preserves service-location identity and supports navigation
when the record resolves. Visit Detail and Horse History always display the
immutable name and address snapshots captured from the Appointment Barn when
Start Visit succeeds. Missing Barn storage never makes those snapshots
unreadable.

### Creation and validation

Start Visit requires:

- An Appointment with no Visit.
- A valid Appointment Barn with a nonempty normalized name.
- At least one valid, unique AppointmentHorse.
- Every Horse at the Appointment Barn with valid Client and current Barn
  relationships.

One save creates the Visit and exactly one pending VisitHorse for every
AppointmentHorse. No partial graph may remain if validation or saving fails.

Save Progress permits pending outcomes and requires `completedAt == nil`.
Completion requires every outcome to be resolved, recorded work for each serviced
Horse, no recorded services for a not-serviced Horse, exact
VisitHorse-to-AppointmentHorse Horse equality, and all required relationships.
An attendance-only visit may finish with every Horse Not Serviced. Completion saves the current draft and `completedAt` atomically.

### Correction and deletion

Completed correction may change serviced/not-serviced outcomes, Work Notes, and
recorded WorkItems while no WorkItem in the Visit is invoiced. It preserves
relationships, membership, timestamps, snapshots, and completed state and must
continue satisfying every completion invariant. Once any WorkItem is invoiced,
correction is locked; other uninvoiced Client portions may still be invoiced.

An in-progress Visit may be discarded with confirmation, cascading only its
VisitHorse records. A completed Visit cannot be deleted.

## VisitHorse

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `outcomeRawValue` | `String` | Required; defaults to `pending` |
| `workNotes` | `String?` | Optional for every outcome; may explain why a Horse was not serviced |

The domain outcome is exactly one of:

- `pending`
- `serviced`
- `notServiced`

Unknown raw values are invalid and are never displayed directly. Work Notes
store `nil` after normalization when empty. Pending notes and not-serviced
reasons are preserved. Changing an outcome never removes notes or WorkItems.
A Not Serviced outcome with WorkItems may be saved as progress, but the conflict
must be resolved explicitly before completing or correcting a completed Visit.

### Relationships

- `visit: Visit?` is the inverse of `Visit.visitHorses`. Optional in SwiftData
  storage for iOS 18 deletion compatibility; required by the domain contract.
- `horse: Horse?` is the inverse of `Horse.visitHorses`. Optional in SwiftData
  storage for iOS 18 deletion compatibility; required by the domain contract.
- `photographs: [Photograph]` is the inverse of `Photograph.visitHorse`.
  VisitHorse owns Photograph persistence lifetime through a cascade rule.
- `workItems: [WorkItem]` is the inverse of `WorkItem.visitHorse` and cascades
  with VisitHorse ownership.

VisitHorse does not reference AppointmentHorse directly. The pair
`(visit, horse)` is unique, and the VisitHorse Horse set must exactly equal the
owning Appointment's AppointmentHorse Horse set.

VisitHorse membership is owned by Visit. It cannot be individually added,
removed, or deleted after Start Visit. Deleting an owned VisitHorse never
deletes its Horse.

## Photograph

### Fields

| Field | Type | Requirement |
| --- | --- | --- |
| `id` | `UUID` | Required and unique |
| `createdAt` | `Date` | Required |
| `pixelWidth` | `Int` | Required and positive |
| `pixelHeight` | `Int` | Required and positive |
| `byteCount` | `Int64` | Required and positive |

The maximum dimension is 2,560 pixels. The UUID, creation date, dimensions,
byte count, and owner are assigned only during creation. The shipping product supports no
metadata edit, owner reassignment, identifier mutation, or in-place file
replacement.

### Relationships and file identity

- `visitHorse: VisitHorse?` is optional only as an iOS 18 deletion-safe
  SwiftData representation and is required by the domain.
- The canonical file URL is derived exclusively from `id` as
  `Application Support/HoofPhotographs/<lowercase-uuid>.jpg`.
- No path, source kind, original filename, asset identifier, caption,
  classification, EXIF data, or thumbnail metadata is persisted.
- Deleting a Photograph deletes only that record and its canonical file.
- Deleting an in-progress Visit removes its Photograph records and files through
  the photo-aware discard transaction.

## Service and WorkItem

`Service` stores a required normalized name, nonnegative default amount in
integer minor units, supported business currency code, and archive state. An
archived Service remains historical but is not eligible for new WorkItems or as
a Horse default.

`WorkItem` belongs to one VisitHorse and optionally references its catalog Service.
It stores the recorded Service-name, amount, and currency snapshots, which survive
catalog deletion. A VisitHorse prevents
duplicate WorkItems for the same Service. Every serviced VisitHorse must have at
least one WorkItem before completion; completed not-serviced VisitHorses have none. A
completed Visit may correct these values only until any of its WorkItems is
invoiced.

`WorkItem.invoiceLineItem` is optional until billed and is the one-to-one inverse
that prevents duplicate billing. Editing completed Visit work is locked whenever
any WorkItem from that Visit has an InvoiceLineItem reference.

## BusinessProfile

Exactly zero or one BusinessProfile may exist. It requires a normalized business
or farrier name.

| Field | Type | Requirement |
| --- | --- | --- |
| `name` | `String` | Required, normalized nonempty text |
| `phone` | `String?` | Optional normalized text |
| `email` | `String?` | Optional normalized text |
| `address` | `String?` | Optional normalized text |
| `defaultAppointmentDurationMinutes` | `Int?` | Optional; positive when present |
| `defaultInvoiceDueDays` | `Int?` | Suggested interval; positive when present, otherwise 14 days |
| `defaultInvoiceNote` | `String?` | Optional normalized text |
| `nextInvoiceNumber` | `Int64` | Required positive sequence value; defaults to 1001 for a new business |
| `currencyCode` | `String` | Required; one of USD, TRY, GBP, EUR, CAD, AUD, NZD, or ZAR |

`nil` duration means Ask Every Time. A new Appointment draft copies the duration
default once. A new Invoice draft starts without a due date and copies the note
once. Turning on Add Due Date adds the suggested interval to the invoice date.
Editing either draft never edits the BusinessProfile.

`nextInvoiceNumber` is never user-editable, advances only with a successful
Invoice save, and must remain greater than every issued number. Existing
businesses continue from their saved sequence.

A new profile defaults to the supported currency reported by the device locale,
falling back to USD. The owner may change it only while no Service, WorkItem,
Invoice, InvoiceLineItem, or Payment exists. There is no amount conversion.

## Invoice

An Invoice belongs to exactly one Client and stores immutable Client and Business
Profile name/contact snapshots, number, invoice date, optional due date, optional
note, currency, and status. Numbers are positive, formatted to at least four
digits, sequential, and never reused. Status is Unpaid or Paid and is mutated
only with its Payment evidence through `InvoicePaymentUseCase`.

An Invoice owns one or more InvoiceVisits by cascade. Its checked total is
derived from all InvoiceLineItem minor-unit amounts and is never stored as a
separate mutable value.

## Payment

Payment belongs to exactly one Invoice and is cascade-owned by it. It records a
UUID, full Invoice amount in minor units, currency, received date, method,
source, optional Other description, reference, and internal note. Current
methods are Cash, Bank Transfer, Card, Cheque, and Other. Current source is
`manual`; the source field leaves room for future provider-confirmed records
without implying a processor today. An Unpaid Invoice has no Payment. A Paid
Invoice has exactly one Payment whose inverse, amount, and currency match.
Internal notes never enter the customer-facing PDF.

## InvoiceVisit

InvoiceVisit belongs to one Invoice, references one source Visit, and snapshots
Visit date plus Service Location name and optional address. The source Visit
relationship is not globally unique: the same mixed-client Visit may appear in
different Client Invoices. InvoiceVisit owns one or more InvoiceLineItems by
cascade.

## InvoiceLineItem

InvoiceLineItem belongs to one InvoiceVisit, references exactly one source
WorkItem, and snapshots Horse name, Service name, amount, and currency. Its
source WorkItem relationship is globally one-to-one and is the duplicate-billing
boundary. Every line in one Invoice must belong to the Invoice Client through
the source WorkItem's VisitHorse and Horse at generation time.

Deleting an Unpaid Invoice cascades only its InvoiceVisits and InvoiceLineItems;
the one-to-one inverse releases each WorkItem. Client, Visit, VisitHorse, Horse,
Service, WorkItem, and Photograph records remain. A Visit becomes correctable
again only if no remaining InvoiceLineItem references any of its WorkItems.

## Ownership and Delete-Rule Matrix

These are the raw SwiftData relationship rules. Current user-controlled deletion
uses `RecordDeletionPlan` and the photograph coordination boundary to remove
dependencies, quarantine files, and detach retained invoice snapshots atomically
before deleting records. A Deny relationship is therefore a persistence guard,
not a restriction on the confirmed deletion flow. Paid and unpaid Invoices can
both be explicitly deleted; completed Visits can be deleted with their Appointment.

| Source relationship | Inverse | SwiftData delete rule | Result when source is deleted |
| --- | --- | --- | --- |
| `Client.horses` | `Horse.client` | Deny | Client cannot be deleted while the collection is nonempty |
| `Horse.client` | `Client.horses` | Nullify | Deleting an eligible horse removes it from the client's inverse collection; Client remains |
| `Barn.horses` | `Horse.currentBarn` | Deny | Barn cannot be deleted while the collection is nonempty |
| `Horse.currentBarn` | `Barn.horses` | Nullify | Deleting an eligible horse removes it from the barn's inverse collection; Barn remains |
| `Barn.appointments` | `Appointment.barn` | Deny | Barn cannot be deleted while the collection is nonempty |
| `Appointment.barn` | `Barn.appointments` | Nullify | Deleting an appointment removes it from the barn's inverse collection; Barn remains |
| `Horse.appointmentHorses` | `AppointmentHorse.horse` | Deny | Horse cannot be deleted while the collection is nonempty |
| `AppointmentHorse.horse` | `Horse.appointmentHorses` | Nullify | Deleting a join removes it from the horse's inverse collection; Horse remains |
| `Appointment.appointmentHorses` | `AppointmentHorse.appointment` | Cascade | Deleting an appointment deletes its joins |
| `AppointmentHorse.appointment` | `Appointment.appointmentHorses` | Nullify | Deleting a join removes it from the appointment's inverse collection; Appointment remains |
| `Appointment.visit` | `Visit.appointment` | Deny | Appointment cannot be deleted while a Visit exists |
| `Visit.appointment` | `Appointment.visit` | Nullify | Discarding an allowed Visit clears the Appointment inverse; Appointment remains |
| `Barn.visits` | `Visit.barn` | Deny | Barn cannot be deleted while any Visit references it |
| `Visit.barn` | `Barn.visits` | Nullify | Deleting an allowed Visit removes it from the Barn inverse; Barn remains |
| `Horse.visitHorses` | `VisitHorse.horse` | Deny | Horse cannot be deleted while Visit history references it |
| `VisitHorse.horse` | `Horse.visitHorses` | Nullify | Deleting an owned join removes only the inverse; Horse remains |
| `Visit.visitHorses` | `VisitHorse.visit` | Cascade | Discarding an in-progress Visit deletes its joins |
| `VisitHorse.visit` | `Visit.visitHorses` | Nullify | Deleting an owned join never deletes its Visit |
| `VisitHorse.photographs` | `Photograph.visitHorse` | Cascade | Deleting an owned VisitHorse deletes its Photograph metadata after its files are quarantined |
| `Photograph.visitHorse` | `VisitHorse.photographs` | Nullify | Deleting a Photograph removes only the inverse; VisitHorse remains |
| `Client.invoices` | `Invoice.client` | Deny | Client cannot be deleted while Invoice history references it |
| `Invoice.client` | `Client.invoices` | Nullify | Deleting an eligible unpaid Invoice removes only the inverse; Client remains |
| `Invoice.payments` | `Payment.invoice` | Cascade | Deleting an eligible unpaid Invoice has no Payment; ownership protects future aggregate cleanup |
| `Payment.invoice` | `Invoice.payments` | Nullify | Removing recorded Payment evidence clears only its Invoice inverse |
| `Service.workItems` | `WorkItem.service` | Deny | Deletion explicitly detaches recorded WorkItems before removing the Service |
| `VisitHorse.workItems` | `WorkItem.visitHorse` | Cascade | Deleting an owned in-progress VisitHorse deletes its WorkItems |
| `WorkItem.invoiceLineItem` | `InvoiceLineItem.sourceWorkItem` | Deny | A billed WorkItem cannot be deleted or billed again |
| `Visit.invoiceVisits` | `InvoiceVisit.sourceVisit` | Deny | A Visit with invoice history cannot be deleted |
| `Invoice.invoiceVisits` | `InvoiceVisit.invoice` | Cascade | Deleting an Invoice deletes its Visit snapshots |
| `InvoiceVisit.lineItems` | `InvoiceLineItem.invoiceVisit` | Cascade | Deleting an owned InvoiceVisit deletes its line snapshots and releases WorkItem inverses |

Feature-model preflight checks are required even where the SwiftData delete rule
also denies deletion. The preflight provides a clear user explanation; the
schema rule protects the graph if a call site bypasses that interface.
The Nullify entries for required domain relationships are enabled by optional
SwiftData storage. They support safe inverse cleanup during deletion; they do
not permit controlled application writes to omit a relationship.

## Validation Boundaries

### Editor Boundary

Editors normalize strings, require mandatory selections, validate positive
numeric values, and disable Save until their draft is locally valid.

The Visit editor owns an in-memory draft separate from the last saved
VisitHorse state. It tracks dirty state, preserves the draft on save failure,
and requires confirmation before dismissing unsaved changes. Save Progress and
Complete Visit are explicit persistence actions.

### Domain Boundary

Domain rules validate relationships that span models:

- Appointment has at least one horse.
- Appointment horses are unique.
- Appointment horses currently belong to the selected barn.
- Horse relocation is allowed only when every Appointment membership has a
  completed Visit and no in-progress VisitHorse is encountered.
- An Add Existing Horse candidate passes the same Visit-aware relocation rule
  and is not already assigned to the destination barn.
- Delete preconditions are satisfied.
- Visit has exactly one Appointment and Barn.
- VisitHorse membership exactly matches AppointmentHorse membership.
- Visit timestamps and immutable snapshots are valid.
- Visit outcome and Work Notes match the current Visit state.
- Completed correction preserves relationships, timestamps, snapshots, and
  completed state.
- Photograph has one current inverse-matching VisitHorse owner.
- Photograph dimensions and byte count are positive, the longest edge is at
  most 2,560 pixels, and Photograph UUIDs are unique.
- Service names, amounts, and supported business currencies are valid; archived Services are not used for
  new defaults or WorkItems.
- Completed serviced VisitHorses have recorded WorkItems, with no duplicate
  Service; completed not-serviced VisitHorses have none. Progress may retain
  unresolved work and outcome conflicts.
- Business Profile count is at most one and its sequence remains ahead of every
  issued Invoice number. Optional duration and due-day defaults are positive
  when present.
- Invoice snapshots are normalized, status and Payment evidence agree, currencies are
  consistent, every line belongs to the Invoice Client, checked totals do not
  overflow, and no WorkItem is billed twice.
- Invoice status and Payment evidence agree; Paid has exactly one inverse-
  matching full-total Payment and Unpaid has none.

These checks run immediately before persistence even if the interface already
constrained the selection.

### Persistence Boundary

The complete mutation is inserted and saved as one user action. A failed save
keeps the recoverable editor draft visible and surfaces the error. The app never
reports a successful creation while only part of the graph has persisted.

Immediately before every controlled save, complete-graph validation rejects:

- A Horse without a Client or current Barn.
- An Appointment without a Barn.
- An AppointmentHorse without its Appointment or Horse.
- An Appointment without at least one valid AppointmentHorse.
- A joined Horse whose current Barn differs from the Appointment Barn.
- Duplicate Horse membership in one Appointment.
- A Visit without Appointment, Barn, startedAt, a nonempty name snapshot, or
  at least one VisitHorse.
- A VisitHorse without Visit or Horse.
- Duplicate Horse membership in one Visit.
- VisitHorse membership different from AppointmentHorse membership.
- An in-progress Visit with `completedAt`.
- A completed Visit with pending outcomes, serviced membership without work,
  or not-serviced membership with work.
- `completedAt` earlier than `startedAt`.
- A Photograph without an inverse-matching VisitHorse, with invalid dimensions
  or byte count, or with a duplicate UUID.
- A WorkItem without an inverse-matching VisitHorse, with a non-matching Service
  inverse when present, an invalid snapshot or amount, or a duplicate non-nil
  Service within a VisitHorse.
- Multiple Business Profiles, an invalid next-number sequence, or a nonpositive
  owner default.
- An Invoice without one Client, at least one InvoiceVisit and InvoiceLineItem,
  immutable valid snapshots, a valid status/payment pair, consistent supported
  currency, or one-to-one inverse-matching source WorkItems.

SwiftData relationship cardinality metadata is not the domain enforcement
boundary. Persistent-store integration tests verify in-progress and
completed reopening, correction, discard, relocation after completion, and
Invoice generation, status, deletion, and billing-link behavior after reopening.

Best-effort background saving calls the same Save Progress boundary. If the
same process resumes after failure, it may retain the dirty draft and surface
the error. If iOS terminates the process, neither the unsaved draft nor its
in-memory error survives; relaunch restores the last successful save.

## Calendar Semantics

`startDate` is stored as an absolute `Date`. Today grouping uses the user's
current calendar and time zone, calculating local day boundaries at query time.
Tests supply a fixed calendar and time zone, including a daylight-saving
boundary case.

`appointmentIntervalWeeks` is stored as an integer count of weeks. Its
six-week default does not create an appointment and does not infer an expected
duration.

`Visit.startedAt` is stored as an absolute Date captured once when Start Visit
succeeds and is the primary Horse History date. `Visit.completedAt` is captured
once when completion succeeds and must not precede `startedAt`.

Horse History contains completed Visits only and orders its projection by:

1. `Visit.startedAt` descending.
2. `Visit.completedAt` descending.
3. `serviceLocationNameSnapshot` ascending with localized comparison.
4. Horse name ascending with localized comparison.

No persisted UUID or ordering field is added solely for this tie-break.

## Explicit Exclusions

The first-shipping schema does not include:

- A Client–Barn relationship.
- Persisted photo paths, source filenames, source asset identifiers, EXIF,
  captions, classifications, thumbnails, or replacement history.
- Breed, age, sex, shoe size, veterinary data, or detailed medical data.
- Taxes, discounts, partial payments, payment processing, overdue automation,
  Draft or Sent invoice states, recurring invoices, statements, custom invoice
  numbering, logos, themes, or accounting integrations.
- Next-appointment records generated from an interval.
- A global default Client, Horse, Service Location, or Horse Service; these
  remain contextual record truth.
- Archive or generalized soft-delete fields.
- Synchronization, server identifiers, user accounts, or CloudKit metadata.
- Unscheduled Visit horses.
- Cancellation, no-show, or rescheduling state.
- Completed Visit deletion or historical-date correction.
- Background tasks, external draft files, or per-change autosave.

## Future Schema Evolution

After first shipment, every approved persisted change creates a new versioned
schema snapshot and an explicit migration stage from the shipping version. A
later slice may add models or fields only after its product rules, ownership,
deletion behavior, privacy implications, and migration defaults are defined.

Future capability is not pre-modeled. This avoids nullable speculative fields,
unstable enums, and identifiers without an owning domain. Migration tests for a
future shipping change must open the prior shipping store and verify that all
existing relationships and user data remain intact.
