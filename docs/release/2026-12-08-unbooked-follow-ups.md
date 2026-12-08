# Unbooked follow-ups — December 8, 2026

The previous past-appointment review feature was committed and pushed to `origin/main` as `7b759c0ad7ec6529ef34f16d56cc34efb5fe5f03` under the user's explicit publication instruction. Remote SHA readback matched and the checkout was clean before this next feature began. This feature remains uncommitted.

## Behavior

Schedule's Scheduled scope offers a counted **Due soon / not booked** entry whenever follow-ups exist, independently of the appointment service filter. It remains available with no scheduled appointments. The native list groups past suggested dates and dates from today through seven calendar days ahead, ordered by suggested date and then horse name.

Suggestions use each horse's latest completed **serviced** visit's actual work day and current saved interval. The prior appointment supplies the suggested clock time; detached recorded work uses its own start time. Later Not Serviced attendance does not reset the last service date. Horses without service history, a usable interval, client or current service location are omitted. Any unfinished appointment (including a past appointment awaiting review) or in-progress visit suppresses another booking suggestion.

Rows show current horse/client/location, last service date, interval and suggested date. Schedule Appointment opens the existing editable appointment form. Past suggestions receive the existing ordinary start-date suggestion. Cancel preserves eligibility; Save creates the ordinary appointment and removes the horse from the list. No automatic booking, stored reminder state, notifications, schema, backend, dependency or subscription changes.

Selection reloads current persisted data. An optional immutable reference on the editor seed rechecks service, interval, client, location and unfinished bookings/work in a fresh context immediately before saving. Changed eligibility retains the draft and explains that it needs review. The check applies while the original horse remains selected; manually selecting other horses retains ordinary appointment-editor behavior.

The list and count refresh on relevant saves, foreground activation, calendar/significant-time changes and the next local day boundary. Read failures have an explicit unavailable state and Retry instead of appearing as a zero count. Dates use SwiftUI localized formats, new copy is catalogued, and rows support wrapping Dynamic Type and accessibility hints.

## Verification

Used installed SDK 27.0 with the existing iPhone 17e / iOS 26.5 and iPhone 16 Plus / iOS 18.0 simulator destinations, existing DerivedData, serial testing and one worker. Generated evidence is ignored under `output/unbooked-follow-ups/`.

- TDD: the initial behavioral run reproduced three missing-projection failures across five logical tests; a test-fixture actor annotation was corrected before this behavioral run. Model implementation made the focused model/editor/assistant checks pass.
- Added twelve logical model tests (with parameterized boundaries and cross-context races): overdue/today/+7/+8 days including a DST transition; latest actual service and Not Serviced attendance; past/future bookings; invalid intervals; current location/interval; read-only discovery; editable seed/save; persisted cross-context changes to booking, past booking, interval, service, location and detached in-progress work; store reopening; detached completed work/no history; invalid graph load failure; work-day versus completion/appointment date; and ordinary manual booking after deselection.
- Final iOS 26.5 run: **944 passed, zero failed, one existing physical-only photo-protection skip**, 945 total. This includes the full unit suite, all three new UI tests and the existing review-queue regression.
- Native UI covers cancel/reopen/save/relaunch and accurate counts, booked/outside-window exclusion, Dark Mode at largest Dynamic Type, and deleting the last booking while retaining follow-up discovery. Initial UI runs exposed test timing: a native link tap could miss, and the next draft was tapped before dismissal finished. Tests now use the existing bounded native press/wait approach and explicitly wait for sheet dismissal. Final iOS 26.5 tests all passed.
- Final iOS 18.0 focused model/editor/assistant plus the same four native UI checks: **60 passed, zero failed, zero skipped**. Existing Core Data model-checksum diagnostics also occur in the previous feature’s iOS 18 log; no schema changes or test failures were introduced.
- Native Light and largest-text Dark screenshots inspected: wrapping rows, visible booking action, readable dates/status and scrollable content. Explanation sits below the rows so it does not obscure the first horse at accessibility sizes.
- String catalog compiler dry-run and diff whitespace checks passed. Existing catalog entries were preserved verbatim; only eighteen new entries were added.

No physical iPhone binary or production account/data was used for this feature. No new commit, push, release or external service mutation. Final diff/whitespace and strict catalog JSON/duplicate-key/preserved-entry audits passed. Both task simulators are shut down and no task-owned app, runner, xctest or xcodebuild process remains.

## Publication — December 9, 2026

The user explicitly authorized committing and pushing the completed follow-up feature and refinements before appointment-message implementation. The published unit includes these reviewed source, test and documentation changes; generated evidence and the local workflow ledger remain excluded.
