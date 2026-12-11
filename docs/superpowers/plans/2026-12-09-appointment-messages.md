# Appointment messages

Add a native Message Client action to incomplete appointment detail. A feature-owned sheet loads current appointment data in a fresh context and offers confirmation, preparation and running-late drafts. The farrier explicitly chooses a client or someone else, and the horses included. A client selection initially includes only that client’s horses. Arrival and appointment notes are off until explicitly included; internal horse safety and client notes are not part of the message projection.

An explicit Create/Update Draft action produces a localized, editable text preview. Options/source changes make an old draft ineligible for sharing until updated. Replacing manual edits and closing an edited draft require a native confirmation. Running-late messages use an editable estimated arrival date/time and reject an arrival that has already passed or precedes the scheduled start. Dates include the local time zone.

Before handoff, re-read the appointment, contacts and included source fields; a change/deletion/completion blocks the old draft and offers reload while retaining its text. Share Draft opens the native share sheet, where the user chooses the sending app and recipient. Supported phones also offer native Messages with the selected client’s phone, or a blank recipient for someone else. The app never sends automatically or marks the appointment confirmed/sent.

Implementation sequence: establish a failing native entry regression; implement immutable source/options and template/refresh rules with focused unit tests; add the native form and delivery wrappers; validate the complete flow and focused compatibility, review all source and clean task processes. No schema, backend, dependency, notification or release changes. The next feature remains local for review.

## Approved refinement pass — December 9

The user approved the four reviewed refinements. Keep the same transient native editor and privacy boundaries. Add 15/30/60-minute arrival shortcuts anchored to the current time without clamping the displayed meaning; invalid choices show inline guidance and cannot generate/share. Keep the exact date/time picker. Display the generated draft's original recipient, horses and appointment time beside its text, with a clear stale-preview warning when current choices differ.

Compare a feature-specific snapshot of selected message content and recipient contacts instead of whole source/options equality. Excluded notes/address, unselected horses/contacts and an ETA unused by Confirmation/Preparation can refresh without replacing custom text. Selected recipient contacts, selected horse ownership/membership/name, appointment date/location, included notes/address, business signature and applicable ETA remain relevant. Always perform a fresh read before native handoff; unavailable/completed appointments still block sharing. Do not merge or silently replace manual edits.

Use native disclosure groups to read notes before opting them into a message. Keep note opt-ins off by default and reset them across recipient changes. Group clearly labelled Open Messages (when supported) and Share Draft actions under the preview. No sent history, persistence, schema, network or dependency additions.

Validation: reproduce unused-content invalidation and missing note-review UI before implementation; parameterized fresh-context relevant/irrelevant changes, ETA boundaries and original-preview metadata; native note review/opt-in, recipient reset/stale preview, quick ETA/inline errors, edit replacement/discard, share cancel and relaunch. Run focused serial checks on iOS26.5, then final iOS18 compatibility and broader units where needed. Inspect Light and largest-text Dark screenshots, compile the String Catalog, audit the full diff, and clean up task-owned processes. The implementation remains uncommitted.

Visual audit correction: keep the compact native arrival picker’s visible label on its own row so iOS18 cannot compress it into a single-character column at maximum text size. Stack static preview label/value pairs at accessibility sizes; preserve native LabeledContent otherwise. A whole-row height regression and fresh default/AX screenshots validate this on18/26. No data or message-rule changes.


## Approved simplification — December 9

The user found the editor too crowded and text heavy. Remove duplicate contact rows and repeated instructions. Keep native message/recipient pickers and a selected-horse count; fold horse choices and optional address/notes into disclosure rows. Choosing Someone Else opens its required horse selection. Keep the generated recipient name visible beside the editable draft; put contact details, horses, date/time and location under Details. Preserve concise stale/empty/error feedback and all existing fresh-read/opt-in/manual-edit guards. Keep normal fonts and accessibility reflow.

Use short confirmation/preparation/running-late text, compact localized dates with time zones, single paragraph separators and a time-only ETA when arrival is on the same local day. Include the date when arrival crosses to another day. Do not truncate user notes or edited messages. Keep native manual delivery and one short recipient footer. No persistence/schema/backend/dependency changes or publication.

Verify compact-copy and collapsed-default regressions first, then the model/callback and native privacy/edit/ETA/share/relaunch flows, including opening the folded details and notes. Inspect Light and largest-text Dark on26.5/18.0; compile the catalog and audit the baseline/scoped diff. All changes remain uncommitted.


## Approved text/email delivery and formatting — December 9

Add explicit Text Message and Email actions while retaining Share Draft. Native SMS uses the selected client phone; native email uses the selected email, a localized appointment subject and HTML body with bold date/horse/ETA lines. Missing contacts stay blank for manual entry. All fields derive from the freshly checked draft snapshot; no automatic sending or persisted delivery state. Email cancellation/failure retains all edited text. If native Mail is unconfigured, open the default email app using an encoded mailto subject/body; failure explains Share Draft fallback.

Use compact labelled Date/Location/Horses/ETA lines instead of embedding facts in a sentence. Preserve plain edited body exactly in SMS, generic share and mailto. Safely escape every user-controlled character before HTML rendering; only recognized localized field lines are emphasized, and arbitrary manual edits remain literal text. Native Mail supplies final formatted preview/editing. SMS and mailto remain readable plain text. Keep iOS18 support, normal fonts and folded optional details; no new rich-text editor/dependency.

Alternatives considered: share sheet alone does not prefill recipients; universal mailto cannot retain HTML. Use native composers plus the default email-app fallback. The user authorized implementation and routine design decisions; this records the implementation choice without adding an approval gate.

Sequence: preserve baseline and write failing label/action regressions; implement payload/HTML and composers/fallback; exercise edited content, contact absence, stale source, URL encoding, HTML injection/bold formatting and completion errors; verify native manual share/cancellation/relaunch and unavailable delivery on26/18, full unit checkpoint, Light/Dark accessibility screenshots, catalog and final diff/process audit. No commit/push.

Native audit correction: Create/Update and note-disclosure labels use full-width rectangular hit areas so taps inside their reported rows activate reliably. Tests use ordinary taps and reveal expanded lazy rows before asserting controls. Focused26 passes27/0fail/0skip after that correction; final18 full units plus all seven message flows passes974/0fail/1existingphysicalskip. Both platform visual audits and final catalog/diff/cleanup checks passed.


## Approved pushed message screen — December 9

User approved the preceding HIG review: Appointment → Message Client as a pushed destination; system sending composers stay modal. Remove the nested NavigationStack and preparation sheet. Use Template/To, omit the Draft heading and duplicate current-recipient row. Preserve a Written for row only when generated recipient/contact differs from the current selection; stale blocking and immutable metadata remain unchanged. Use Create/Update Message and Other Apps to keep the main screen concise. Keep existing detail disclosures and delivery actions.

Keep the native back button and protect manual edits. A feature-local UIKit bridge uses public UINavigationItem.backAction (iOS16+) to request existing discard confirmation without changing the button appearance. Disable native interactive edge/content pops only while dirty, and restore original back action/gesture state when leaving. Reapply when returning from a composer. Hide the tab bar on this focused destination. No global navigation delegate or private APIs.

Shortest sequence: snapshot existing work, prove missing native back/copy with native RED; implement destination, copy and scoped guard; add UIKit restoration/ownership checks and native clean back/dirty swipes/back keep/discard; run existing message model/delivery and all native flows on26.5/18.0 including Light/Dark largest text and share cancellation/relaunch. Compile catalog, audit source preservation/diff and clean all task processes. No commit/push.


## Authorized publication check — December 11

The user authorized committing/pushing the completed message work, then implementing the client-facing visit summary. Finish compatibility first. Use a value-based NavigationLink and local Hashable route: the Boolean destination produced an iOS18 SwiftUI layout loop in the existing typed hierarchy. Keep the original Group, keyboard accessory, tab hiding and back bridge; isolation experiments were reverted. Native back tests accept both the26 identifier and18 Appointment label. Guard menu suppression and action/gesture restoration are covered by UIKit and native navigation tests. Update renamed Other Apps guidance and compiler-extracted catalog keys. Preserve/exclude concurrent unrelated configuration edits; publish only the thirteen message paths after the final gates. The summary is a separate subsequent local unit.

Final verification complete:18 all eight native flows across verified18/restored18, eight native integration groups, and970 full unit definitions (one existing physical-only skip);26 final all16 focused checks pass with no runtime warnings. Parent swipe comparison preserves the baseline18 behavior, which was reproduced before entering Message Client. Both original gesture states have parameterized UIKit coverage. Catalog/compiled-key/preserved-entry checks, full diff audit and Light/Dark largest-text screenshot review pass. Publish the thirteen message paths only; preserve concurrent Info.plist/project edits.
