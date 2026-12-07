# Full Free Access Implementation Plan

**Goal:** Full app use remains free indefinitely, with optional Pro invitations after saved completed work, as explicitly authorized December 4, 2026.

**Architecture:** Keep RevenueCat entitlement and purchase/restore truth unchanged. Central access policy permits all business mutations for every subscription state. First-run setup completes without a store screen; legacy interrupted subscription steps advance safely. Today shows an inline invitation after a completed visit, below work actions, with persistent one-time dismissal. Pro supports ongoing development and confers no exclusive current workflow.

**Scope:** Subscription access/root rules, onboarding model/view, Today projection/view, shared subscription copy, relevant tests/string catalog, and current policy documentation. Preserve existing uncommitted release work. No schema, backend, dependencies, pricing, billing configuration, commit, push, upload or release.

- [x] Add regression assertions for free/loading/unavailable access and direct onboarding completion; verify failures against existing code.
- [x] Remove root/onboarding purchase gates while preserving first-use setup, interruption and restoration behavior.
- [x] Add a tested persisted invitation rule; project completed visits in Today and render a dismissible invitation after work. Opening Pro also consumes the invitation. Loading/unavailable/Pro states do not prompt.
- [x] Make subscription copy truthful about optional support and ongoing free use. Retain purchase, cancel, failure, restore, retry, Manage Subscription, localized prices and legal links.
- [x] Update existing onboarding/subscription UI tests for the new flow; test free invoice/payment persistence and invitation dismissal/relaunch.
- [x] Run focused tests, then serial iOS 18/26 unit suites, focused iOS 18 UI and iOS 26 UI validation. Reuse .derivedData/release-sync and the ordinary iPhone simulators; never use restore-acceptance simulators or physical devices. Validate string catalog and diff, inspect task-only changes and clean up task-owned processes.

**Review focus:** Fresh installs and old persisted paywalls; loading/outage/expiration without losing editability; no prompt before completed work; dismissal/relaunch and Pro suppression; purchase cancellation/outage preserves usable free app.
