# Appointment messages — December 9, 2026

The user authorized showing, committing and pushing the follow-up feature/refinements, then implementing appointment messages. The follow-up unit was published as `325ca9a4ae4d2ce022a7f121794d208c852540c4`; live remote SHA readback matched, and the checkout was clean before message implementation. Appointment-message changes remain local and uncommitted.

## Behavior and scope

Incomplete appointment detail now offers **Message Client**. The native editor provides Confirmation, Preparation and Running Late templates, an explicit client/Someone Else choice, selected horses, address inclusion and optional arrival/appointment notes. Client choices initially include only their own horses; Someone Else starts with no horses selected and shows owners alongside the horse choices. Changing recipients resets both note opt-ins. Horse safety and client notes are absent from the template projection.

Create/Update Draft produces an editable preview and scrolls to it. Changes that affect the selected message retain the previous text but disable sharing until it is updated. The preview keeps the original generated recipient visible, with a stale-preview warning when current choices differ. Contact information, horses, appointment date/time and location remain available under Details. Replacing manual edits and discarding an edited draft use explicit native confirmation actions; Keep Editing stays visible in popovers too. A missing/deleted appointment retains existing draft text for recovery while blocking sharing. Nothing is persisted as a sent/confirmed state.

Dates include the local time zone. Running Late uses an editable estimated arrival date/time, initially fifteen minutes after the later of scheduled start/current time. Arrival must remain later than both scheduled start and current time at generation and handoff. The refinement pass adds 15/30/60-minute choices measured from the current time, retains the exact picker, and displays inline guidance for an invalid or expired arrival.

Share Draft hands only the reviewed body string to the native share sheet; the user chooses the app, recipient and sending action there. Supported phones also offer native Messages with the selected client's current phone, or an empty recipient for Someone Else. Labelled Open Messages and Share Draft actions are grouped below the preview. Share cancellation retains the app draft. No message is sent automatically. Native delivery completion does not update business records or claim confirmation/delivery.

A fresh read immediately before handoff verifies the appointment, selected source data, contacts and current draft options. Changes affecting the selected recipient contacts, selected horses or ownership, appointment timing/location, included details or signature block the old handoff and offer reload. Unused notes/address, unselected contacts/horses and an ETA unused by the current template can refresh without replacing custom text. Deleted/completed appointments still block sharing. Reload retains text; generating a replacement still requires confirmation if manually edited. Draft creation and sharing do not start visits or mutate appointment records.

The implementation is Schedule-owned, uses existing SwiftData records, native Form/Picker/Toggle/TextEditor/DatePicker and system delivery controllers. No schema, backend, dependency, notification, subscription, version or App Store changes.

## Validation

Used installed SDK27.0 with existing iPhone 17e/iOS26.5 and iPhone 16 Plus/iOS18.0 destinations, existing `.derivedData/release-sync`, serial testing, one worker and `-collect-test-diagnostics never`. Evidence is ignored under `output/appointment-messages/`.

- Behavioral RED: native regression failed because appointment detail had no message action.
- Initial compilation exposed an invalid short time-zone symbol, corrected to `.specificName(.short)` and checked against installed Foundation. A test-fixture closure capturing partially initialized self was corrected. No unsafe cast or suppression was introduced.
- Nine model test groups (including parameterized kinds and source changes) passed in focused runs: explicit recipient/horse ownership; no default internal/opt-in notes; note reset across recipients; Someone Else/manual recipient; manual edits/replacement; expired/earlier arrival rejection; fresh cross-context date/note/contact/ownership/deletion/completion checks; empty/forged selections; no phone/business-profile fallback; and repeated-clock time-zone formatting.
- Initial native runs identified offscreen lazy preview lookup, switch hit-point assumptions, a cancel-role action omitted by native popover presentation, and Copy exposed as a text element in the share sheet. The editor now scrolls to its preview and offers explicit Keep Editing actions. Tests verify actual switch values, reveal lazy rows and inspect the correct native share element.
- Broad iOS26.5 checkpoint: **956 passed, zero failed, one existing physical-only photo-protection skip**, 957 total (953 logical unit tests plus four UI tests). All three message flows and the existing review/visit completion handoff passed.
- Broad iOS18.0 compatibility checkpoint: **13 passed, zero failed/skipped** (nine model groups and the same four native UI flows).
- Native scenarios cover selected-owner privacy, editable confirmation, manual share opening/cancel, unchanged appointment and transient draft after relaunch, opt-in notes, keeping/replacing/discarding edits, recipient changes and a running-late Someone Else draft at the largest Dynamic Type in Dark Mode.
- String Catalog: 58 new entries derived from the compiler's extracted keys; actual catalog compilation passed. Existing entries were preserved. Strict JSON/duplicate-key, preserved-entry and complete compiler-key coverage checks passed. Final scope/whitespace and source review passed after the error-feedback correction.

No actual SMS was sent. The SMS composer path is compiled and guarded by native capability checks; actual carrier delivery is not claimed. Simulator verification exercises the native share-sheet route without selecting a recipient or sending. Light and largest-text Dark screenshots were inspected on both runtimes, including editable preview and the actual native share sheet. Text wraps and remains scrollable. No user/customer account, contact or business data was used; native tests used isolated synthetic stores. Both test destinations are shut down; no task-owned build, test or app process remains. Pre-existing XcodeBuildMCP servers were left alone.

## Final audit correction and commands

Review found that the native share callback ignored its optional error. The callback now reports cancellation versus failure, and the editor presents a generic retained-draft error after the system sheet closes. A hosted UIKit regression invokes the actual configured completion handler with and without an error, without sending anything. Both native Messages and share failures preserve the app draft; no delivery status is recorded.

After this correction, iOS26.5 full units plus the changed share/cancel/relaunch flow passed: **954 passed, zero failed, one existing physical-only skip**, 955 total (954 unit definitions plus one UI test). The corrected iOS18 focused model, share callback and native share/cancel/relaunch checks passed: **11 passed, zero failed/skipped**. Other unchanged message and visit flows retain their passing evidence above. No unresolved source finding remains; appointment-message changes are verified locally and uncommitted.

All commands used this common configuration:

```sh
xcodebuild test -project FarrierFlow.xcodeproj -scheme FarrierFlow \
  -derivedDataPath .derivedData/release-sync -parallel-testing-enabled NO \
  -maximum-parallel-testing-workers 1 -collect-test-diagnostics never
```

| Run | Destination | Additional selectors | Result bundle under `output/appointment-messages/` |
| --- | --- | --- | --- |
| Broad26 | `platform=iOS Simulator,id=B0549D0D-FF80-4C6B-BE64-1D66CD676D63` | `-only-testing:FarrierFlowTests -only-testing:FarrierFlowUITests/AppointmentMessageUITests -only-testing:FarrierFlowUITests/ScheduleRowUITests/testReviewSwipeRecordsResumesAndKeepsCompletionHandoff` | `-resultBundlePath final26.xcresult` |
| Broad18 | `platform=iOS Simulator,id=11EABFF8-E255-42EE-9CBC-475D2949623C` | `-only-testing:FarrierFlowTests/AppointmentMessageModelTests -only-testing:FarrierFlowUITests/AppointmentMessageUITests -only-testing:FarrierFlowUITests/ScheduleRowUITests/testReviewSwipeRecordsResumesAndKeepsCompletionHandoff` | `-resultBundlePath final18.xcresult` |
| Share fix26 | Same26 destination | `-only-testing:FarrierFlowTests -only-testing:FarrierFlowUITests/AppointmentMessageUITests/testAppointmentOpensEditableMessageDraft` | `-resultBundlePath share-fix26.xcresult` |
| Share fix18 | Same18 destination | `-only-testing:FarrierFlowTests/AppointmentMessageModelTests -only-testing:FarrierFlowTests/AppointmentMessageShareSheetTests -only-testing:FarrierFlowUITests/AppointmentMessageUITests/testAppointmentOpensEditableMessageDraft` | `-resultBundlePath share-fix18.xcresult` |

Final catalog command: `xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings --output-directory output/appointment-messages/catalog-final` (exit0).

## Approved refinement pass — December 9

The user approved quick arrival choices and inline validation; original preview context and explicit stale state; relevant-content invalidation; note inspection before inclusion and grouped delivery actions. All earlier appointment-message work was preserved in a thirteen-path baseline snapshot under `output/appointment-message-refinements/`. No commit or push is authorized for this unit.

The feature-specific immutable draft snapshot includes selected recipient contacts, selected horse identity/name/ownership, appointment start and barn, included address/notes, signature, template and applicable ETA. It is compared against fresh reads before handoff and on source changes. Excluded details can refresh without invalidating manual wording. Retained preview metadata always comes from the generated source/options until explicit replacement. Note disclosure groups allow reading and selecting text before opting it into the message; opening a disclosure does not change inclusion. Recipient changes still reset both note opt-ins. Share and Messages failures/cancellation still preserve the body and never record sent status.

The form refreshes time guidance every thirty seconds while visible; generation and native handoff validate the exact current clock again. Shortcut labels have full VoiceOver arrival descriptions and adapt from a horizontal row to vertical choices at larger sizes. Standard native controls and semantic colors remain in use. SMS capability checks and manual sending remain unchanged.

- RED26: three intended failing groups (unused source changes, unused ETA choices and missing note review); nine existing model groups passed.
- Focused model26: **15 passed, zero failed/skipped**, including parameterized relevant/excluded fresh-context changes, manual edits, original preview metadata, selected ownership for Someone Else, and ETA shortcut boundaries/expiry.
- Native26: share/cancel/relaunch, default-text shortcuts, largest-text Dark invalid/valid ETA, note inspection without inclusion, and edit/replace/recipient reset/discard all passed across the focused reruns below.
- Native iterations diagnosed DisclosureGroup identifier inheritance masking the child switch ID and lazy-form controls absent from offscreen accessibility snapshots. The disclosure ID now belongs to its label; nested switches retain distinct IDs. The test helper reveals the editor before reading it and searches both directions using the native scroll position. No product data or privacy rule was relaxed.
- Full unit26 checkpoint passed: **958 passed, one existing physical-only photo-protection skip**, 959 definitions. Its combined UI checkpoint initially retained an edit-test lookup failure; the corrected edit26 rerun passed separately.
- Catalog/source audit: **11 additional entries**, 69 new message entries relative to published HEAD. Strict JSON/duplicate-key checks, compiler-key coverage, actual catalog compilation and preservation of all existing entries passed. Eight approved paths changed relative to the unit baseline; the other five prior paths are byte-for-byte unchanged. Scoped/whitespace/staged-change checks passed.
- Full iOS18 checkpoint: **963 passed, zero failed, one existing physical-only skip**, 964 total (959 unit definitions and five UI flows). Screenshot review then found the largest-text arrival-label layout defect described below; the final focused layout checks follow that correction.

### Refinement verification commands and results

Each refinement command uses the common `xcodebuild test` flags above, serial testing with one worker and `.derivedData/release-sync`. Result bundles/logs are ignored under `output/appointment-message-refinements/`. Counts are logical test definitions; parameterized runs are retained inside the bundles.

| Bundle | Selectors / purpose | Pass | Fail | Skip | Total |
| --- | --- | ---: | ---: | ---: | ---: |
| `red26.xcresult` | `FarrierFlowTests/AppointmentMessageModelTests` + `FarrierFlowUITests/AppointmentMessageUITests/testNotesCanBeReviewedBeforeInclusion` (expected RED) | 9 | 3 | 0 | 12 |
| `model26.xcresult` | `FarrierFlowTests/AppointmentMessageModelTests` + `FarrierFlowTests/AppointmentMessageShareSheetTests` | 15 | 0 | 0 | 15 |
| `ui26.xcresult` | `FarrierFlowUITests/AppointmentMessageUITests` (initial four flows) | 2 | 2 | 0 | 4 |
| `notes26.xcresult` | `FarrierFlowUITests/AppointmentMessageUITests/testNotesCanBeReviewedBeforeInclusion` + `FarrierFlowUITests/AppointmentMessageUITests/testEditedDraftNeedsExplicitReplacementAndRecipientChangeResetsNotes` | 1 | 1 | 0 | 2 |
| `final26.xcresult` | `FarrierFlowTests` + `FarrierFlowUITests/AppointmentMessageUITests/testEditedDraftNeedsExplicitReplacementAndRecipientChangeResetsNotes` + `FarrierFlowUITests/AppointmentMessageUITests/testQuickArrivalChoicesAtDefaultText` | 959 | 1 | 1 | 961 |
| `edit26.xcresult` | `FarrierFlowUITests/AppointmentMessageUITests/testEditedDraftNeedsExplicitReplacementAndRecipientChangeResetsNotes` after the helper correction | 1 | 0 | 0 | 1 |
| `final18.xcresult` | `FarrierFlowTests` + all five `FarrierFlowUITests/AppointmentMessageUITests` | 963 | 0 | 1 | 964 |

For every selector above prepend `-only-testing:`; prepend `output/appointment-message-refinements/` to each bundle name and pass it to `-resultBundlePath`. The26 runs use `-destination 'platform=iOS Simulator,id=B0549D0D-FF80-4C6B-BE64-1D66CD676D63'`. Final18 uses `-destination 'platform=iOS Simulator,id=11EABFF8-E255-42EE-9CBC-475D2949623C' -only-testing:FarrierFlowTests -only-testing:FarrierFlowUITests/AppointmentMessageUITests -resultBundlePath output/appointment-message-refinements/final18.xcresult`.

Final catalog command: `xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings --output-directory output/appointment-message-refinements/catalog-final` (exit0). No carrier SMS or real recipient sending was attempted. Light and largest-text Dark screenshots are reviewed; VoiceOver gesture testing is not claimed.

### Final visual-audit correction

The iOS18 largest-text screenshot exposed the compact arrival picker's visible label compressed into a single-character column, despite passing interaction checks. A first control-only height check did not cover the visible label. The whole Form-row regression reproduced the defect: **1015.33pt row height versus a 466pt limit**. The visual label now has its own full-width row above the stock native date/time picker; its native accessibility label remains available. Exact picking, clock rules and draft content are unchanged. The default-text and AX ETA checks passed on18 (two tests) and26 (two tests); the final stacked AX summary passed again on18 (one test). The static preview pairs now stack label/value vertically at accessibility sizes, preserving native LabeledContent at normal sizes. Corrected controls and summary screenshots were inspected on both runtimes: labels wrap by words, date/time controls remain readable, and the form remains scrollable. No unresolved source or layout finding remains. No unchanged unit suite is repeated for this layout-only correction.


| Final layout bundle | Purpose | Pass | Fail | Skip |
| --- | --- | ---: | ---: | ---: |
| `layout-red18.xcresult` | Control-only height assertion: passed, but did not cover the visible label | 1 | 0 | 0 |
| `layout-row-red18.xcresult` | Whole-row regression reproduces the compressed arrival label before the fix | 0 | 1 | 0 |
| `layout18.xcresult` | `testQuickArrivalChoicesAtDefaultText` + `testRunningLateForSomeoneElseAtLargestTextInDarkMode` after picker reflow | 2 | 0 | 0 |
| `layout26.xcresult` | Same two arrival flows, final picker and stacked accessibility summary | 2 | 0 | 0 |
| `summary18.xcresult` | `testRunningLateForSomeoneElseAtLargestTextInDarkMode`, final stacked summary | 1 | 0 | 0 |

All layout selectors use `-only-testing:FarrierFlowUITests/AppointmentMessageUITests/` followed by the indicated test name, the same serial/common flags and destination IDs, and `-resultBundlePath output/appointment-message-refinements/<bundle>`. These focused checks validate the last view-only changes; model behavior and its full unit suites were unchanged. Both simulator destinations are shut down. No task-owned build, test runner, app, watcher or server remains; pre-existing XcodeBuildMCP tooling was retained. Final diff/catalog/baseline checks passed. Changes are local and uncommitted.

### Accepted final screenshots

| Current-time arrival shortcuts (iOS26.5) | Original draft context (iOS18) |
| --- | --- |
| ![Arrival shortcuts](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-refinements/layout26-attachments/B0CE43DF-A8CD-4629-994F-581400AC173D.png) | ![Original draft context](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-refinements/final18-attachments/1A2BBD5E-0A61-46D0-A96E-45F40363E6E1.png) |

| Inspecting notes without inclusion (iOS18) | Final largest-text summary (iOS18) |
| --- | --- |
| ![Read notes without including](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-refinements/final18-attachments/E191F4A4-DD2E-485A-B0C9-3BAF3A2DF5D8.png) | ![Stacked accessibility summary](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-refinements/summary18-attachments/66F65194-A0A8-42B9-9F62-7C4D40882B64.png) |

## Simplified message editor — December 9

The user found the section too text heavy. The main native form now has message type, an explicit recipient, a folded horse-selection count, folded Options and Create/Update Draft. Required Someone Else horse choices open automatically. Duplicated phone/email rows and repeated explanatory paragraphs/headers are removed. The generated recipient stays visible above the editable message, with a short warning if choices have changed; contact information, horses, timing and location are folded into Details. One concise footer explains actual recipient choice in the sharing app. No fonts were reduced.

Default templates are shorter, use compact localized dates with time zones and single line breaks. Same-day running-late drafts show the scheduled date once and a time-only ETA; a different arrival day includes its date. User-entered and opted-in text is never shortened or truncated. Notes can still be read before inclusion; recipient changes reset opt-ins; fresh-read checks, edited-text confirmation, expiry rules and manual sending are unchanged. No business data is mutated.

Validation uses the same serial/common Xcode flags and destinations above. Evidence is ignored under `output/appointment-message-simplification/`.

- RED26: **14 passed, three failed, zero skipped** (17 total): the new compact-message/same-day ETA groups and collapsed-default native test reproduced the old verbose behavior.
- Compact26: **966 passed, zero failed, one existing physical-only photo-protection skip** (967 total: 961 unit definitions and six UI flows). This includes compact/default copy, date/zone/cross-day checks, original privacy/fresh-source rules, note review/opt-in/reset, original recipient/stale preview, edit replacement/discard, ETA choices, manual sharing cancellation and relaunch without record mutation, and collapsed setup/details with explicit expansion.
- Compact18: **23 passed, zero failed/skipped** (16 model groups, one native callback group and the same six UI flows).
- String Catalog: eight new compiler-derived entries; all earlier entries preserved. Actual catalog compilation passed.
- Initial thirteen-path baseline retained. Only the view, template/date copy, their tests, catalog and existing plan/report change. No commit or push authorized. Final screenshot, diff/scope/catalog and process checks passed. Both test simulators are shut down and no task-owned build/test/app process remains. No actual message was sent.


### Simplification verification evidence

| Bundle | Selectors | Pass | Fail | Skip |
| --- | --- | ---: | ---: | ---: |
| `red26.xcresult` | `FarrierFlowTests/AppointmentMessageModelTests` + `FarrierFlowUITests/AppointmentMessageUITests/testSecondaryDetailsStayCollapsedUntilRequested` (expected RED) | 14 | 3 | 0 |
| `compact26.xcresult` | `FarrierFlowTests` + `FarrierFlowUITests/AppointmentMessageUITests` | 966 | 0 | 1 |
| `compact18.xcresult` | `FarrierFlowTests/AppointmentMessageModelTests` + `FarrierFlowTests/AppointmentMessageShareSheetTests` + `FarrierFlowUITests/AppointmentMessageUITests` | 23 | 0 | 0 |

For each selector prepend `-only-testing:`. Use the common serial flags/destinations above and `-resultBundlePath output/appointment-message-simplification/<bundle>`. All six native flows passed together on both runtimes, including normal and largest-text Dark layouts. Screenshots were inspected on both runtimes. No VoiceOver gesture or carrier-delivery testing is claimed. Final catalog compilation: `xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings --output-directory output/appointment-message-simplification/catalog-final` (exit0).

| Compact setup (iOS26.5) | Editable draft (iOS26.5) |
| --- | --- |
| ![Compact setup](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-simplification/compact26-attachments/1DBC5A66-B763-4D8D-8CEF-C54CAC43D899.png) | ![Editable draft](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-simplification/compact26-attachments/2074751E-8C5E-467E-A61E-DD5966964D0C.png) |


## Text/email delivery and structured messages — December 9

The draft now offers Text Message, Email and Share Draft as explicit native rows. Text Message opens the supported system message composer with the selected phone; missing numbers stay blank for manual entry. Email opens the supported native Mail composer with the selected email, localized appointment subject and HTML body. If native Mail is unconfigured, an encoded mailto opens the default email app with the exact edited plain text and subject. A missing email leaves the recipient blank; no other horse owner's contact is inferred. Unavailable delivery explains how to use Share Draft and retains the edited text. Nothing sends automatically or records sent/confirmed status.

Message facts now use compact Date, Location, Horses and applicable ETA lines. Native email bolds the date/horse/ETA lines; SMS, generic sharing and default-app mailto retain readable plain text. HTML is built from the edited body, with every user-controlled character escaped before inserting fixed formatting. Removed facts are never reinserted, and opted-in notes remain literal. All original recipient/horse scoping, fresh reads, stale blocking, note opt-ins/reset and explicit edit-replacement/discard rules remain. The compact folded setup/details and normal text sizes are retained.

Apple documents HTML bodies and required capability checks for the [native Mail composer](https://developer.apple.com/documentation/messageui/mfmailcomposeviewcontroller). No account or client installation of FarrierFlow is required to receive an ordinary message/email. Actual carrier delivery and sending from a configured email account are not exercised by simulator tests; no real message is sent.

Evidence is ignored under `output/appointment-message-delivery/`. All commands use the common project/scheme/DerivedData/serial flags and destination IDs above. For each selector prepend `-only-testing:` and pass `-resultBundlePath output/appointment-message-delivery/<bundle>`.

- The first RED command omitted parentheses in a Swift Testing method selector and selected no unit tests. Its native test also exposed a missed appointment-row tap before reaching the feature; the test helper now waits for detail navigation with bounded native presses. This is test synchronization, with no product navigation changes.
- Corrected model RED (`model-red26.xcresult`): **15 passed, one expected failure, zero skips**, reproducing missing labelled Date/Location lines. Corrected native RED (`ui-red26.xcresult`): **zero passed, one expected failure**, reproducing the missing explicit Text Message row.
- The first focused compile (`focused26.xcresult`) failed because a new test nested `#require` inside another `#require`. Splitting the two requirements corrected Swift Testing macro recursion.
- Corrected focused model/delivery (`focused-fixed26.xcresult`): **24 passed, zero failed/skipped**. Includes exact edited plain text, correct/absent recipient contacts, stale source gating, safe URL query/address encoding, literal HTML content, rendered bold fields and whitespace, and cancellation/saved/sent/error classification.
- iOS26.5 full-unit/native checkpoint (`final26.xcresult`): **973 passed, one failed, one existing physical-only photo-protection skip**, 975 total. All 968 unit definitions and six native flows passed. The edit-confirmation test missed Update Draft activation; the failure hierarchy retained custom text and an enabled button without presenting a dialog or regenerating text.
- The first edit-only iteration (`edit26.xcresult`) passed delivery/retained-text but missed the second note disclosure. Event coordinates fell inside the reported row while its native disclosure remained collapsed. Create/Update and note-disclosure labels now have explicit full-width rectangular hit areas. Tests use normal taps, explicitly check typed edits and reveal expanded lazy rows. No model validation or business data rule was changed.
- Final focused correction (`hit26.xcresult`): **27 passed, zero failed/skipped** (24 model/delivery groups, including a changed-email fresh-target assertion, plus edit/replace/discard/recipient reset, explicit delivery/failure retention and note review). Together with the unaffected checkpoint flows, all seven native scenarios have passing iOS26.5 evidence.
- Final iOS18.0 full-unit and seven native-flow checkpoint (`final18.xcresult`): **974 passed, zero failed, one existing physical-only photo-protection skip**, 975 total (968 unit definitions and all seven native flows). This run uses the final model, delivery, view, catalog and test sources.
- String Catalog: fifteen compiler-derived additions; existing entries preserved and actual compilation passed. Final strict duplicate-key/preserved-entry/compiler-key checks, catalog compilation, scoped diff and visual audit passed.

No schema, backend, dependency, version or release changes. All appointment-message work remains local and uncommitted.


### Delivery verification selectors

| Bundle | Selectors | Result |
| --- | --- | --- |
| `model-red26.xcresult` | `FarrierFlowTests/AppointmentMessageModelTests` | 15 pass / 1 expected fail / 0 skip |
| `ui-red26.xcresult` | `FarrierFlowUITests/AppointmentMessageUITests/testExplicitTextAndEmailChoicesBelowTheDraft` | 0 pass / 1 expected fail |
| `focused-fixed26.xcresult` | `FarrierFlowTests/AppointmentMessageModelTests` + `FarrierFlowTests/AppointmentMessageShareSheetTests` | 24 pass / 0 fail / 0 skip |
| `final26.xcresult` | `FarrierFlowTests` + `FarrierFlowUITests/AppointmentMessageUITests` | 973 pass / 1 UI fail / 1 existing physical skip |
| `edit26.xcresult` | `FarrierFlowUITests/AppointmentMessageUITests/testEditedDraftNeedsExplicitReplacementAndRecipientChangeResetsNotes` + `FarrierFlowUITests/AppointmentMessageUITests/testExplicitTextAndEmailChoicesBelowTheDraft` | 1 pass / 1 UI fail / 0 skip |
| `hit26.xcresult` | model/delivery suites plus native `testEditedDraftNeedsExplicitReplacementAndRecipientChangeResetsNotes`, `testExplicitTextAndEmailChoicesBelowTheDraft`, `testNotesCanBeReviewedBeforeInclusion` | 27 pass / 0 fail / 0 skip |
| `final18.xcresult` | `FarrierFlowTests` + `FarrierFlowUITests/AppointmentMessageUITests` | 974 pass / 0 fail / 1 existing physical skip |

The three native selectors in `hit26` have the common prefix `FarrierFlowUITests/AppointmentMessageUITests/`. Use the26.5 destination for26 bundles and18.0 destination for18. Runtimes are26.5/18.0; the installed compiler SDK is27.0. Evidence includes actual native share/cancel/relaunch, system text-unavailability and email-unavailability fallback feedback on isolated synthetic stores. Configured-account native Mail/carrier sending is not claimed; native composer configuration compiles, and the payload/HTML/URL/error contracts are covered without sending.


Final visual review accepted source-built normal Light and largest-text Dark screenshots on both runtimes, including separate delivery actions, readable labelled facts, expandable details and preserved source recipient. Actual HTML rendering tests verify bold fields and literal escaped notes/edits; these images show the plain-text draft editor, not a configured Mail account. No remaining finding. No test watcher, server, app, runner or xcodebuild process remains, and both task simulators are shut down. Pre-existing tooling was retained.

Final String Catalog command (exit0): `xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings --output-directory output/appointment-message-delivery/catalog-final`. The thirteen-path baseline is retained; ten cohesive paths changed and three earlier pending paths are byte-for-byte preserved. Source projection, immutable selected-content snapshot, validation and refresh rules remain unchanged. The staged tree is empty and published HEAD remains325ca9a4ae4d2ce022a7f121794d208c852540c4. No commit or push.

Accepted screenshots: [iOS26.5 draft and delivery choices](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-delivery/hit26-attachments/A03B1F7E-3863-4AAF-8EBD-3640FB5BCBDB.png), [iOS18 draft and delivery choices](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-delivery/final18-attachments/14F4B1D3-8E01-4793-B856-1163C24821A0.png), [iOS18 largest-text Dark actions](/Users/prometheus/Desktop/Folders/FarrierFlow/output/appointment-message-delivery/final18-attachments/60A5F70F-6CE5-4468-BF2B-DBBA5427871E.png).


## Pushed message screen and concise copy — December 9

The user approved the HIG review and requested a pushed screen. Appointment detail now uses navigationDestination in its existing stack; Message Client no longer creates a NavigationStack or preparation sheet. Active Today and Schedule routes already navigate to Appointment detail in their main stacks. System Text/Email/Other Apps composers retain their native modal handoff.

Template and To replace the repeated Message/Draft for controls. The Draft section heading and duplicate current-recipient row are removed. Written for appears only when the retained message's recipient/contact snapshot differs from current choices; existing stale blocking and original metadata stay intact. Create/Update Message and Other Apps keep the main controls concise. The tab bar is hidden on this focused destination and returns after navigation.

A feature-local UIKit bridge uses public UINavigationItem.backAction to preserve the native button appearance while asking for discard confirmation when text is manually edited. It disables native edge/content pop gestures only while dirty, captures and restores original action/gesture state, and cleans up without replacing delegates or using private APIs. The iOS26 content-pop API is gated; iOS18 retains edge-pop protection. Replacing edits restores normal navigation; leaving or dismantling the guard restores previous values. The same app draft survives native composer cancellation.

Evidence: ignored `output/appointment-message-navigation/`; all tests use the common serial project/scheme/DerivedData/one-worker flags and destination IDs above. No external sending.

- `red26.xcresult`: native pushed-screen regression failed as expected because the previous sheet has no native back button.
- `focused26.xcresult`: the new native pushed/copy/dirty-swipe/keep/discard flow passed. Two UIKit guard groups exposed three assertions involving backAction object identity. UINavigationItem copies UIActions, so guard ownership/restoration and assertions now use stable action identifiers.
- `final26.xcresult`: all970 unit definitions passed (one existing physical-only photo-protection skip); seven native flows passed and the new back-history test exposed a bypass.
- `restore26.xcresult`: eight native integration groups and the complete pushed/back/history/swipe/keep/discard/parent-swipe/tab-bar flow passed, nine tests total. The guard now owns the public back item menu while dirty and restores gestures after restoring navigation items.
- The earlier interrupted final18 checkpoint completed with all970 unit definitions passing and all eight UI flows blocked by a SwiftUI navigation layout loop before the message screen appeared. This was corrected during the authorized publication check below.

No model/template/payload rules, persistence, schema, backend, dependency or release changes. Publication was subsequently authorized on December11.

## Publication verification — December 11

The iOS18 layout loop came from nesting a Boolean navigation destination inside the existing typed navigation hierarchy. A value-based NavigationLink and feature-local Hashable route now push Message Client on the existing stack, matching Schedule/Today. Controlled root-container, keyboard-accessory, tab-hiding and bridge experiments did not fix the loop; every experiment was reverted. Their demonstrably hung diagnostic runs were interrupted, not counted as passing. The typed-route regression passed on18.

The full final18 checkpoint then passed all970 unit definitions (one existing physical-only skip). Four of eight UI flows passed; four stopped because their test lookup expected the iOS26 back identifier. iOS18 exposes the native button as Appointment. Tests now resolve either native control semantically; production back behavior is unchanged. Two unavailable-delivery alerts now refer to Other Apps, matching the renamed action. Compiler extraction also supplied the previously missing Back catalog key.

Final results are recorded below after serial reruns. Evidence: ignored output/appointment-message-finalization. SDK27.0; actual runtimes18.0 and26.5; one destination/worker with parallel testing disabled and no diagnostics collection. No real SMS/email sent.

Two unrelated configuration edits appeared during validation: FarrierFlow/Info.plist and FarrierFlow.xcodeproj/project.pbxproj. They are preserved and explicitly excluded from the appointment-message commit; no configuration change is part of this feature.

The corrected eight-flow18 run (`verified18.xcresult`) passed seven flows; the navigation test failed only on the parent edge swipe after discarding. `gesture18.xcresult` reproduced the same parent swipe failure after a clean, unedited message; `baseline-gesture18.xcresult` reproduced it before Message Client was opened at all. The regression now compares parent swipe behavior before and after the editor, and verifies ordinary native back/tab restoration. UIKit restoration coverage explicitly exercises originally enabled and disabled gestures. No global navigation change was made, and temporary diagnostic tracing was removed.

Final18 correction (`restored18.xcresult`): **9 passed, 0 failed, 0 skipped** — eight native integration groups plus the complete pushed navigation/edit protection/parent behavior/tab restoration flow. Together with the seven passing flows in verified18, all eight native message scenarios pass on18. The full970-unit checkpoint remains valid for the unchanged production/model logic; the expanded gesture parameterization also passes.

A verification-only attempt to override INFOPLIST_FILE globally (`navigation18.log`) failed before tests because it also affected unpreprocessed Swift Package resource bundles. Removed those overrides and reran successfully using the ordinary project command; no project/configuration file was changed by this attempt. Subsequent feature tests use the current workspace configuration while the two concurrent configuration edits remain outside the commit.

iOS18 emits an Invalid frame dimension warning on keyboard focus; the same warning exists in the earlier delivery-only final18 evidence. Editing, keyboard dismissal, scrolling and navigation complete successfully and screenshots show readable controls. SwiftData's test-schema checksum diagnostics also recur in the unit harness. Neither is counted as an error-free runtime claim; physical carrier/Mail sending, VoiceOver gestures and the existing physical-only photo-protection check are not exercised by these simulator runs.

Final26 (`verified26.xcresult`): **16 passed, 0 failed, 0 skipped; no runtime warnings** — all eight native message flows and eight native integration groups, including both original gesture states. Commands use `xcodebuild test -project FarrierFlow.xcodeproj -scheme FarrierFlow -derivedDataPath .derivedData/release-sync -parallel-testing-enabled NO -maximum-parallel-testing-workers 1 -collect-test-diagnostics never`. For verified26 add the26 destination above, `-only-testing:FarrierFlowTests/AppointmentMessageShareSheetTests -only-testing:FarrierFlowUITests/AppointmentMessageUITests -resultBundlePath output/appointment-message-finalization/verified26.xcresult`. For restored18 use the18 destination and restrict the UI selector to `AppointmentMessageUITests/testMessageUsesPushedNavigationAndConciseLabels`; verified18 used the entire UI class. final18 used `-only-testing:FarrierFlowTests` plus the entire UI class before the semantic back lookup correction.

Final catalog compile exited0 (`xcrun xcstringstool compile FarrierFlow/Resources/Localizable.xcstrings --output-directory output/appointment-message-finalization/catalog`). Strict duplicate-key parsing, preservation of every HEAD entry and all compiler-extracted message keys pass; 101 additions since published HEAD. Final diff/13-path allowlist audit passes; no schema, dependency, secret, generated artifact or local ledger is staged. The two concurrent configuration paths remain unstaged and unchanged by this work. No unresolved feature finding remains. Source-built Light/default and Dark/largest-text images were inspected on both runtimes; separate PNGs are retained under verified18/restored18/verified26-attachments. No task-owned test/build/app process remains; the simulator may be reused immediately for the authorized summary unit. Publication is authorized; no App Store release is included.
