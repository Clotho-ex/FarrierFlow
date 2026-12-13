# Visit-summary refinements

User-approved scope: editable summary-only client notes; large photo review and self-contained horse/date PDF captions; one reachable Preview action with included-content counts; selected-content freshness. User additionally requests removing the repeated Photos/Photo1 rows and opening added photos by tapping a thumbnail, with multiple photos visually stacked as cards.

Use the existing native pushed preparation/preview stack. One photo shows one thumbnail; several show up to three real thumbnails with restrained offsets/rotation and a count. The whole row opens a pushed, swipeable photo gallery. Gallery selection remains explicit and off initially, with horse/date/position and an Include in Summary switch. Original images remain protected and read-only. No repeated numbered photo rows in content selection.

Client-note text is a transient copy of saved work notes, editable for each selected horse even when no saved note exists. Explicit inclusion remains required. Blank approved text blocks preview with inline guidance. Preserve edits through preview/gallery/share cancellation, deselection/reselection and source reload; confirm discarding edits on exit or recipient change. Changed source notes clear approval but preserve custom wording. Structured safety/client/barn notes never enter draft generation.

A feature-specific reviewed projection compares selected identities, ownership, performed work, included notes/photos and optionally next bookings; unrelated changes do not invalidate the PDF. Deleted/unavailable/completed-state-invalid source remains blocked. PDF photo pages carry the horse name/date and paginate long captions without clipping.

- [x] Reproduce current whole-source invalidation and missing thumbnail/gallery/toolbar behavior with focused tests and a multi-photo synthetic fixture.
- [x] Implement note state, scoped source projection, PDF content/caption layout and focused model/PDF regressions.
- [x] Extract the already tested native back guard for reuse; implement compact summary controls, note editing/protection, stack/gallery and native UI regressions.
- [x] Run focused checks26/18, coherent unit integration checkpoint, fresh Light/Dark actual AX/native/PDF captures, localization and full diff audit; clean task processes. Keep all changes local/uncommitted.

The read-only client companion is a distinct product/architecture task. Secure invitations with accounts and automatic updates are approved. The separately reviewed design is docs/superpowers/specs/2026-12-12-client-companion-design.md; its detailed project design and implementation are now approved. Farriers explicitly choose what is shared; private business and safety data remain inaccessible to clients.
