# Unbooked follow-ups

The Schedule screen offers a counted “Due soon / not booked” entry across all horses, independent of appointment service filters. A dedicated native list shows past suggested dates and dates through seven calendar days from today. Suggestions use the latest completed serviced work date and the horse’s current saved interval. Not Serviced visits do not reset that date. Horses without usable service history/intervals or with unfinished appointments or visits are excluded. This also keeps unresolved past bookings in the review queue rather than suggesting duplicates.

Each row shows horse, current client and service location, last service, interval and suggested date. Selecting a horse opens the existing editable appointment form at its current location. An overdue date receives the ordinary next available start suggestion. Nothing is booked automatically. Fresh reads at selection and save reject a new booking, newer service or changed interval/location while retaining the draft.

Implementation: feature-owned immutable projection/model, optional guarded seed on the existing appointment editor, native Schedule entry/list, deterministic fixtures and focused regressions. No schema, backend, dependency, notifications or subscription changes.

Validation: rules/model boundaries and DST, cross-context changes and save races; existing assistant/editor regressions; native scheduling/cancellation/relaunch and accessible Light/Dark layouts on iOS26.5 and18.0; final unit tests, catalog validation and diff review. New feature stays local for review.
