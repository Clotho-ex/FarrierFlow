# FarrierFlow Agent Instructions

## Required Context

Before planning or implementing any task, read:

- `PRODUCT.md`
- `DESIGN.md`
- `ARCHITECTURE.md`
- `DATA_MODEL.md`
- `ROADMAP.md`

Identify the currently authorized roadmap slice and implement only that slice
unless the user explicitly authorizes a different scope. If these documents
contradict one another, stop and report the contradiction instead of silently
choosing an interpretation.

Deferred roadmap features must not receive placeholder screens, models,
directories, services, or abstractions.

## Platform

- Native SwiftUI application.
- Deployment target: iOS 18.0.
- Build against the latest stable iOS 26 SDK.
- Swift 6 with strict concurrency checking.
- iPhone only for the first release.
- Do not add third-party dependencies without explicit approval.

## Product

FarrierFlow is a local-first business application for independent farriers.

The core workflow will eventually be:

Appointment → horse history → completed work → hoof photographs → invoice → payment status → next appointment.

Optimize for speed, reliability, outdoor readability, and one-handed use.

## Native Interface

Prefer standard SwiftUI components:

- TabView
- NavigationStack
- List
- Form
- Section
- ToolbarItem
- Menu
- Picker
- DatePicker
- searchable
- swipeActions
- sheet
- alert
- confirmationDialog
- ContentUnavailableView

Do not create custom tab bars, navigation bars, back buttons, form controls, or manually simulated Liquid Glass.

Standard components should inherit the correct appearance automatically on iOS 18 and iOS 26.

Use iOS 26-only APIs only as optional enhancements behind availability checks.

## Design

The app should feel professional, durable, calm, native, and field-ready.

Avoid:

- Western or rustic themes
- Excessive horseshoe imagery
- Gradients
- Nested cards
- Glass content cards
- Oversized dashboard headings
- Decorative icon containers
- Generic SaaS dashboard styling
- Invented navigation patterns

Support:

- Light and Dark Mode
- Dynamic Type
- VoiceOver
- Reduce Motion
- Increased Contrast

## Astartes — UI/UX Polish Subagent

Whenever the user asks for a UI/UX check, UI check, UX check, UI/UX review or
audit, polish review, or an equivalent usability/design assessment, the
coordinating agent must summon the Astartes subagent. Do this for
each requested check, without requiring the user to name the subagent.

Use `.agents/agents/astartes.md` as its role brief. With the collaboration
tools, call `spawn_agent` with `task_name: "astartes"` and instruct it to
read that file. If the same named subagent already exists in the current chat,
use `followup_task` to give it the new check. Pass the user's scope, relevant
screens or journeys, available screenshots, source paths, current changes,
and any constraints. When the user requests a UI fix, have Astartes check the
entire app for the same problem and fix verified matches. Respect explicit
limits on the scope of a review or implementation.

The specialist must analyze the experience and propose concrete fixes in the
style defined by its brief. A request to check, analyze, review, or recommend
fixes is read-only. Apply changes only when the user also requests
implementation, such as "check and fix" or "apply these fixes," and only within
the authorized scope. When fixes are authorized, the coordinating agent owns
integration, validation, and the final report. Review the specialist's findings
against current evidence before presenting or applying them.

This routing rule applies to the coordinating agent only; the specialist
must not summon another copy of itself. If subagent tools are unavailable,
apply the same role brief directly and disclose that fallback. The role is
stored in the repository; a live subagent session is created or resumed when
a check is requested.

### UI delivery

A feature or screen is ready for handoff once its user-facing states match
FarrierFlow’s design system and the surrounding screens. Check the actual
journey, including loading, empty, error, and disabled states it can reach.
Verify layout and touch behavior at normal and accessibility text sizes as
appropriate. Use progress indicators for work the user needs to wait for.
Keep short background checks quiet and show actionable status when it changes.
Record any required physical-device checks that still need to happen.

## Architecture

Organize source code by feature.

Views should render state and send actions. Do not place persistence, financial calculations, notification logic, or file management directly inside SwiftUI view bodies.

Keep business rules in small, testable types.

Do not add speculative abstractions, unnecessary protocols, or dependency injection frameworks.

## Persistence

Use SwiftData as the local source of truth.

Model these relationships correctly:

- A client can own multiple horses.
- A client can have horses at multiple barns.
- A barn can contain horses owned by multiple clients.
- A horse has one client and one current barn.
- An appointment belongs to one barn and contains one or more horses.

Do not attach a barn directly to one client.

## Workflow

Before implementation:

1. Inspect the existing project.
2. State which files will change.
3. Implement one complete vertical slice.
4. Build the project.
5. Run relevant tests.
6. Verify persistence after relaunch.
7. Report the commands and results.

Do not modify unrelated files or silently expand the requested scope.

A task is not complete until the application builds and relevant tests pass.

## Resource-constrained verification policy

The development machine is an 8 GB M3 MacBook Air.

Local execution must prioritize system responsiveness and avoid sustained memory
pressure.

### During implementation

For each individual edit or small group of related edits:

1. Run only the smallest relevant focused test target.
2. Do not run both iOS 18 and iOS 26.
3. Do not run UI tests unless the change directly affects UI behavior.
4. Do not run a complete build when the focused test command already compiles
   the affected target.
5. Do not run independent commands concurrently.
6. Confirm the previous command and all child processes have exited before
   starting another command.

### Checkpoint verification

Run one broader unit/integration suite only after a coherent implementation
checkpoint is complete.

Use one platform for intermediate verification. Prefer the primary iOS 26
destination unless the change specifically concerns iOS 18 compatibility or
migration.

### Final slice verification only

Run the following only after implementation and focused reviews are complete:

1. Full iOS 18 unit/integration suite
2. Full iOS 26 unit/integration suite
3. Focused iOS 18 UI flow
4. Full iOS 26 UI suite
5. Migration and persistent-reopening gates
6. iOS 18 build
7. iOS 26 build
8. `git diff --check`

Run these serially. Never use parallel test workers, simulator clones,
concurrent destinations, or overlapping `xcodebuild` processes.

### Command configuration

For test commands:

- set parallel testing to disabled
- use a maximum of one parallel testing worker
- target one simulator destination
- do not boot additional simulators
- do not retry timed-out tests until surviving processes are inspected and
  terminated

### Xcode build cache and artifact cleanup

- For fixes and audits, run command-line Xcode builds and tests from the
  checkout root with `-derivedDataPath "$PWD/.derivedData"`. Reuse this cache
  across runs and destinations. Use a separate cache only when the task
  requires an isolated checkout or build environment.
- Put temporary `.xcresult` bundles and temporary source or `.xcodeproj`
  copies in a task-specific scratch directory. Record test outcomes, save any
  needed diagnostics, and export screenshots before removing those bundles and
  copies. Clean up once the last build or test exits, including after a failure.
- Keep `SourcePackages` package checkouts, release archives and exports, and
  screenshots. Limit cleanup to temporary files created for the current task.

### Simulator cleanup

After every simulator build, test, launch, or manual check, terminate all
task-owned simulator work: stop the app or test runner, shut down the simulator
used for the task, quit the Simulator application, and confirm no task-owned
`xcodebuild`, `xctest`, or `XCTRunner` process remains. Do this before reporting
a verification result or ending the task.

### Resource-stop condition

Before starting a command, check for an existing `xcodebuild`, `xctest`, or
active simulator test runner.

If memory pressure is already elevated or swap is increasing:

- do not start another command
- terminate stale test/build processes
- shut down unused simulators
- report that verification was deferred due to local resource pressure

A full verification suite must not be repeated unless source code changed after
the previous successful run.

## Slice Driver Skill

- Invoke `$farrierflow-slice-driver` when implementing or continuing one
  explicitly approved FarrierFlow Slice task or smaller implementation unit.
- `.agents/workflow/CURRENT_UNIT.md` is untracked local workflow state. Keep it
  current while the skill drives the approved unit, and never commit it.
- Obtain explicit user approval before pushing the committed unit or starting
  the next unit.
