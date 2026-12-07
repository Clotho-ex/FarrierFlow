# Changelog

## 1.3.0 — Full access, free

Version 1.3.0, build 12, submitted for App Review on December 5, 2026. Release remains manual.

[App Store patch notes and submission receipt](docs/release/1.3.0-submission.md).

### Full access

- Every app feature is free indefinitely. No subscription is required to create or edit business records, plan appointments, record work and hoof photos, or manage invoices and payments.
- Business setup leads directly into the app. Existing users who previously stopped at the upgrade screen can continue into their work.
- Pro remains an optional way to support development. A dismissible invitation appears after a completed visit; dismissing it or opening Pro consumes that invitation on the device.
- Canceling Pro, an expired subscription, or an unavailable subscription check never blocks work.

### Usability

- Improved the visibility of unsaved changes while editing a visit.
- Expanded the Restore, Terms, and Privacy controls to accessible 44-point tap regions.
- Fixed a service-removal confirmation that could close unexpectedly while editing a visit.

### Validation

The free-access changes passed unit and UI verification on iOS 18 and iOS 26. Focused regressions and visual checks passed for the polish fixes. A backend and input-handling source security review found no confirmed vulnerabilities. See the linked local reports for exact coverage and limitations:

- [Free-access validation](docs/release/2026-12-04-free-access-validation.md)
- [Polish and security review](docs/release/2026-12-05-polish-fixes.md)
