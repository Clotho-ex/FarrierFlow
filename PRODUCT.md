## Horse Owner companion — December12,2026

The approved companion adds a read-only Horse Owner mode in the same iPhone app.
New installs choose a mode; existing businesses stay in Farrier mode. Switching
preserves local business records and accounts. Clients join private, single-use,
seven-day invitations with Sign in with Apple and see granted horses, explicitly
published visit summaries/photos and automatically updated upcoming appointments.
Farriers use free Backup & Sync for sharing; local work and PDF sharing remain
account-free. Client editing, chat, requests, billing and push notifications are
outside this version. Updates refresh on foreground/pull-to-refresh and every
30seconds while active. Sharing remains unavailable until the separate backend
rollout is approved and enabled. This supersedes older farrier-only persona scope.

# Product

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


<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

FarrierFlow is for independent farriers in the United States, Turkey, United
Kingdom, Ireland, Canada, Australia, New Zealand, and South Africa. Its primary
use case is managing work while standing at a barn, often outdoors and with
only one hand available.

## Product Purpose

FarrierFlow supports the complete service cycle for a horse:

appointment → horse history → work performed → hoof photographs → invoice →
payment status → next appointment

It exists to keep the operational and historical record of farrier work
connected from one visit to the next. Success means a farrier can move through
that cycle quickly in the field without losing context, duplicating records, or
returning to separate administrative tools after the appointment.

## Positioning

FarrierFlow is an iPhone-first business application organized around the actual
sequence of independent farrier work. Horse history, performed work, hoof
photographs, invoicing, payment status, and follow-up scheduling remain parts of
one continuous field workflow rather than separate generic business modules.

## Operating Context

- Used primarily at barns and other outdoor or variable-light environments.
- Operated while standing and frequently with one hand.
- Centers each visit on an appointment, the horse's history, work performed,
  hoof photographs, an invoice, payment status, and the next appointment.
- Serves independent practitioners rather than a general veterinary practice or
  a generic office-based service business.

## Capabilities and Constraints

- The product is iPhone-first and native to iOS.
- It targets iOS 18 and later, with iOS 26 as the primary design and validation
  environment. Current project configuration evidence is recorded below.
- The interface uses SwiftUI, standard Apple controls, and native navigation and
  interaction patterns.
- The interface inherits current platform appearance and materials; it does not
  manually reproduce Liquid Glass.
- Core records must connect appointments, horses and their history, performed
  work, hoof photographs, invoices, payment status, and future appointments.
- Slice 2 records performed work as a Visit started from an existing
  Appointment. Every scheduled horse receives a serviced or not-serviced
  outcome before completion, and serviced horses may include free-text Work
  Notes.
- Slice 4 records performed work as priced Services and WorkItems. Prices use
  integer minor units in the owner's selected business currency, and a Horse
  may carry one active default Service.
- Slice 5 creates one Client invoice from selected completed Visits, includes
  every still-uninvoiced WorkItem belonging to that Client, snapshots all
  financial and display content, and generates a native US Letter PDF for the
  system share sheet.
- One supported business currency applies to all Services, WorkItems, Invoices,
  Payments, PDFs, and exported monetary displays. New profiles default from the
  device region and may select USD, TRY, GBP, EUR, CAD, AUD, NZD, or ZAR before
  the first Service or financial record. FarrierFlow does not convert amounts
  or use exchange rates; existing V1 data migrates as unchanged USD values.
- Release onboarding extends Slice 5A's owner setup into a short first-run
  sequence: required business identity, a concise workflow briefing, then the
  existing RevenueCat Offering. The briefing communicates the connected Appointment to Payment workflow
  at a glance without adding a tutorial step. Completion and the current step
  are versioned outside the business graph so interruption can resume safely.
  Existing valid workspaces bypass the sequence. Business setup offers optional
  service names and prices, saved in the shared service catalog with the business
  currency and available later from My Business.
- Contact information, operating defaults, Services, and Service Locations stay
  available in their contextual features; new Appointment and Invoice drafts
  reuse saved defaults without hiding record-specific truth.
- Slice 7 next-appointment assistance is complete. It calculates suggestions
  from current Visit and Horse truth, presents a
  dismissible assistant from completed Visit detail, and seeds the ordinary
  Appointment editor without adding persisted follow-up state. The verified
  post-completion handoff opens that assistant only after successful Visit
  persistence and editor dismissal. Acceptance, subset persistence, relaunch,
  accessibility, and iOS 18/iOS 26 platform closure are verified.
- Release 1.0 is a free App Store download with one FarrierFlow Pro
  auto-renewable subscription group. The approved US launch products are
  $14.99 monthly and $119.99 yearly, each with a 14-day introductory trial.
  Active, trial, and billing-grace customers receive full access.
- Apple remains the subscription payment processor. RevenueCat projects the
  `pro` entitlement, localized monthly/yearly Offering, purchase, and restore
  results behind FarrierFlow's application-owned subscription service. Users
  remain anonymous to RevenueCat; optional Apple sign-in for cloud protection
  is separate from subscription identity.
- Without a current entitlement, existing local records remain permanently
  readable. The owner may navigate all history, view photographs, and generate,
  open, print, or share a PDF from an existing Invoice snapshot, but cannot
  create, edit, delete, complete, or otherwise mutate business records.
- Owner setup remains distinct from customer records. Client, Horse, Service
  Location, Appointment, Visit, WorkItem, Photograph, and Invoice data continue
  to describe the farrier's customers and work, not a customer-facing app mode.
- An in-progress Visit can be saved and resumed. A completed Visit remains
  available from its Appointment and from Horse History.
- Visit history preserves the actual Visit start time and immutable
  service-location name and address snapshots. It does not rewrite history when
  the current service-location record changes.
- Core business records are local-first and must remain usable without a
  network connection. Standard operating-system device backup is permitted;
  optional, free Apple sign-in protects saved business records and original
  photographs through Supabase and supports restoration and synchronization
  between the owner's iPhones. Sign-out and cloud-account deletion preserve
  local business records. RevenueCat and Apple's StoreKit services require
  network access to refresh subscription products and receipts. Hosted and
  real-device release acceptance remain separate from local implementation.
- Invoices have Unpaid or Paid status. A Paid invoice has exactly one manually
  recorded Payment matching its full total and currency; returning it to
  Unpaid removes that evidence. Cash, bank transfer, card, cheque, and Other
  describe how money was received. FarrierFlow records payments but does not
  process, settle, reconcile, or refund them.
- The application must remain efficient under field conditions and must not
  depend on invented interaction patterns.

## Brand Commitments

- The product name is FarrierFlow.
- Its character is durable, calm, professional, efficient, and field-ready.
- Its visual north star is **The Field Book**: precise, chronological,
  high-contrast, and action-led without imitating paper, vintage equipment, or
  a generic dashboard.
- Today expresses that system as a state-adaptive **Run Sheet**: one truthful
  Next Stop or active-Visit action field followed by remaining chronological
  work.
- It must not feel western-themed, rustic, veterinary, cartoonish, or like a
  generic SaaS dashboard.
- Distinction should come from a restrained accent palette, field-specific copy,
  excellent hierarchy, a continuous workline, horse photography, careful
  spacing, strong activation and empty states, and subtle haptics.
- First-use guidance remains small and contextual: an actionable empty Today,
  a one-use completed-work invoice explanation, and a one-use manual-payment
  explanation that never implies FarrierFlow processed customer money.
- Preserve native platform behavior. Avoid custom navigation, custom tab bars,
  glass cards, gradients, excessive corner radii, card-on-card layouts,
  decorative icons, oversized headings, and invented interaction patterns.

## Evidence on Hand

- The repository contains the iPhone-only SwiftUI and SwiftData implementation
  through Slice 5A and completed Slice 7 in `FarrierFlow/`.
- Slice 8's approved version-1 export format/CSV foundation is present on
  `main`; the remaining Export implementation is intentionally paused for the
  1.0 Revenue Launch.
- The Xcode project declares iOS 18.0 for the app, unit-test, and UI-test
  targets and includes iPhone device support.
- The approved Slice 2 design is recorded in
  `docs/superpowers/specs/2026-07-27-slice-2-visit-completion-design.md`.
- The approved Slice 3 design is recorded in
  `docs/superpowers/specs/2026-07-28-slice-3-hoof-photographs-design.md`.
- The approved Slice 5 design is recorded in
  `docs/superpowers/specs/2026-07-30-slice-5-invoicing-design.md`.
- The approved Slice 5A owner-setup and Run Sheet hub design is recorded in
  `docs/superpowers/specs/2026-08-02-slice-5a-owner-setup-field-book-design.md`.
- The approved, completed Slice 7 next-appointment-assistance design is
  recorded in
  `docs/superpowers/specs/2026-08-03-slice-7-next-appointment-assistance-design.md`.
- The approved first-revenue commercial decisions and proposed implementation
  contract are recorded in
  `docs/superpowers/specs/2026-08-10-v1-revenue-release-design.md`.
- No bundled production customer imagery, logo, customer evidence, testimonials,
  integrations, or operational sample data is present. Preview and UI-test
  fixtures are deterministic development data only. Future product work must
  not fabricate customer evidence.

## Product Principles

1. Follow the farrier's real service sequence from appointment through the next
   visit.
2. Make the next necessary action obvious and quick while preserving horse and
   visit history.
3. Prefer trusted native iOS behavior over custom interface invention.
4. Design for field use first: outdoor legibility, one-handed operation, and
   efficient capture while standing.
5. Keep the product professional and specific to farrier work without resorting
   to themed decoration or generic business-software patterns.
6. Ask for reusable owner information once, then prefill it transparently while
   keeping each customer and work record explicit.
7. Use behavioral principles only with truthful product state: real progress,
   real unsaved work, real defaults, and real consequences. Never fabricate
   urgency, scarcity, rewards, or loss.
8. Never hold the owner's existing business history hostage to a subscription.
   Loss of entitlement removes mutation, not access to locally owned records.

## Accessibility & Inclusion

- Support Dynamic Type without truncating, clipping, or obscuring primary
  actions.
- Provide complete, meaningful VoiceOver labels, values, hints, grouping, and
  reading order.
- Maintain outdoor readability through strong contrast, clear hierarchy, and
  reliance on semantic system colors.
- Keep interactive targets at least 44 × 44 points and place frequent actions
  within comfortable one-handed reach.
- Respect system accessibility settings, including Increased Contrast and Reduce
  Motion, and treat Dark Mode as a first-class platform appearance.
