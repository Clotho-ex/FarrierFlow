# UI/UX polish and saved appointment time zones

Today, Schedule, appointment details, client/horse/location records, invoicing,
and settings have clearer hierarchy and actions. Message Client prepares a
reviewable draft when the recipient is unambiguous and protects manual edits.
Sharing and backup show actual readiness. Schema V6 preserves V5 and adds an
optional saved appointment time zone; sync protocol 4 carries that zone and
protects it from older clients. Astartes is the repository's UI/UX specialist,
routed through AGENTS.md with a durable role brief.

## Hosted deployment — December 14, 2026

The user authorized deploying `supabase/updates/appointment_time_zones.sql`
before committing and pushing the changes. The prepared SQL was applied with
Supabase's migration tool; the tool manages the transaction in place of the
file's outer BEGIN/COMMIT. No customer records were rewritten or deleted.

| Project | Project reference | Migration version | Migration name |
| --- | --- | --- | --- |
| FarrierFlow Dev | `xufledziawaapvrifbfv` | `20261214063618` | `appointment_time_zones_sync_v4` |
| FarrierFlow Production | `msyoovsdvvjjifrzzzbq` | `20261214063657` | `appointment_time_zones_sync_v4` |

Both databases had the expected protocol-3 constraints and matching existing
function definitions before deployment. Development was upgraded and checked
before Production. Both migrations are recorded in hosted migration history.
The prepared update's SHA-256 is
`a8483ec2dbfdf14bd7c812510146b72823ce6deca20bb48327b9551d70850d23`.

The exact rollback-only `supabase/tests/appointment_time_zone_contract.sql`
passed against both hosted projects. Synthetic users, sessions, and records
were rolled back. Coverage includes saved-zone and planned-service round trips,
exact operation replay, older-client read/write fencing, and invalid-zone
rejection. Production also accepted legacy omitted/null zones and a valid IANA
zone through direct field validation.

Existing function privileges, security modes, empty search paths, table RLS,
and policy definitions were preserved. All four new v4 functions deny EXECUTE
to PUBLIC and anon and allow authenticated users. Production's existing default
privileges additionally grant service_role access to the public invoker wrappers.
Production advisors completed security, performance, and health checks with no
new warnings. The existing leaked-password-protection warning is unchanged:
https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection

Neither project has the separate client-sharing schema installed. This update
therefore skipped its optional sharing-projection replacements; it did not
install or enable sharing. Fresh sharing deployments use the updated declarative
schema. This receipt does not establish Apple sign-in or physical-device sync.

## Application validation

The implementation was validated before this deployment. Evidence is retained
locally under ignored `output/ui-polish-2026-12-14/verification.md` and its logs:

- Full iOS 18 and iOS 26 unit/integration suites: each 1,032 passed, zero failed,
  and one existing physical-device-only skip.
- iOS 26 UI coverage: 260 unique cases passed across the full run and corrective
  focused reruns. Initial full-run failures were resolved; the pass map records
  each successful case.
- Focused iOS 18 UI: saved-zone relaunch, message draft/share/cancel, direct
  Today Start Visit, past-review date accessibility, and both keyboard sizes passed.
- Migration and persistent reopening coverage passed on both OS versions.
- Live-project Debug builds passed on iOS 18 and iOS 26.
- Native PostgreSQL contracts covered existing-sharing upgrades, permission
  preservation, RLS, publication, deletion, and concurrent operations.

The pre-existing local project/Info.plist configuration and demo-data work are
excluded from this commit and preserved in the working tree. No App Store
upload, release, merge, or separate sharing deployment is part of this request.

Before committing, a source snapshot of the staged index was built successfully
with `xcodebuild build -scheme FarrierFlow -configuration Debug -destination
'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO`, using the existing package cache
and DerivedData. All staged app and test source files were checked against that
snapshot. This is an unsigned device build, not a physical-device installation.
The deployment step reused the completed application test evidence above and
added the hosted contracts and staged-source build; it did not rerun the full
application suites.

The staged-source build emitted warnings in unchanged AppWorkflowActions,
BackupSyncModel, and ClientCompanionUITestFixtures code, plus the App Intents
metadata-extraction notice. These files are unchanged in this commit.
