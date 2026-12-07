# Full free access — December 4, 2026

Status: implementation and local verification complete. Historical uncommitted work is preserved. No commit, upload, submission or release has been performed.

## Implemented behavior

- All current business workflows remain available indefinitely without Pro. Loading, unavailable, inactive and expired subscription states allow the same business mutations as Pro. RevenueCat continues to report actual entitlement; free users are not marked as paying customers.
- Business setup opens Today directly. A valid legacy onboarding subscription marker completes onboarding without a purchase; an invalid profile returns to business setup. Existing records and the SwiftData schema are unchanged.
- Today offers one inline Pro invitation after a saved completed Visit, below work actions. It is suppressed during an active Visit, for Pro customers, and while subscription status is loading or unavailable.
- Not Now permanently dismisses the invitation in local UserDefaults. Opening Pro also consumes the invitation, so closing or canceling it does not produce another prompt. The optional upgrade sheet has a native Done action and supports normal dismissal.
- Pro copy explicitly describes optional support for ongoing development and says every current feature remains free. Localized StoreKit prices/trials, purchase, restore, retry and Manage Subscription remain intact. No pricing, hosted billing, backend or dependency configuration changed.

## Files

The implementation is in SubscriptionAccess/SubscriptionRootRules, RootView, OnboardingExperienceModel/OnboardingFlowView, TodayModel/TodayView, SubscriptionUpgradeInvitation and SubscriptionView. The obsolete subscription welcome and read-only notice views were removed. The string catalog, current policy documents and directly affected tests were updated. VisitEditorView also moves its work-item sheet onto the navigation root to keep confirmation state stable; no removal rules changed.

## Verification

| Check | Result | Evidence under `output/free-access-2026-12-04/` |
| --- | --- | --- |
| Regression RED against old policy | Expected failure: 20 tests, 16 issues demonstrating the old hard gates | `red.log`, `red.xcresult` |
| Focused iOS 26.5 unit tests | 49 passed | `focused.log`, `focused.xcresult` |
| Full iOS 18.0 unit/integration suite | 922 passed, 0 failed, 1 existing device-only skip | `unit-ios18.log`, `unit-ios18.xcresult` |
| Full iOS 26.5 unit/integration suite | 922 passed, 0 failed, 1 existing device-only skip | `unit-ios26.log`, `unit-ios26.xcresult` |
| Focused iOS 18 UI flows | All 19 selected methods have passing evidence across initial run and targeted reruns | `ui-ios18*` |
| Full iOS 26.5 UI coverage | All 218 current methods have passing evidence; initial 212 passed/6 failed, followed by 6 passed/0 failed | `ui-ios26*`, `ui26-final-six*`, `ui-ios26-coverage.json` |
| iOS 18 work-item presentation regressions | 2 passed, normal and largest text; 21 unique iOS 18 UI methods now have passing evidence | `ui18-work-item-final*`, `ui-ios18-coverage.json` |
| Release simulator builds | Passed for iOS 18 and iOS 26 destinations | `release-ios18*`, `release-ios26*` |
| Signed generic iPhone Release build | Passed; deep/strict signature, production configuration and bundled privacy passed | `release-iphone*`, `package-verification.json`, `release-config.json` |
| String catalog | Compile dry-run passed; no duplicate JSON keys | `catalog-check/` |
| Historical work preservation | Non-task tracked diffs match the initial snapshot byte-for-byte | `baseline.diff`, `baseline/`, `task.diff` |

The existing skipped test is `restoredPhotoUsesCompleteProtectionOnPhysicalDevice`, which requires physical-iPhone file-protection readback. This task does not change photo storage or file protection.

Initial iOS 18 UI failures were test-driver issues: a native location menu did not activate; the horse-name accessibility frame included its label so repeated center taps did not focus its input; and the cancellation test retained an old assertion that Today must be absent behind the now-optional upgrade sheet. The driver now waits for menu destinations, reuses the existing suite's lower input tap positions, selects Next Appointment's Not Now by its explicit identifier, and verifies the actual dismiss control and continued free editing. Targeted reruns passed.

The free operational test creates an Invoice, navigates horse history and photos, shares its PDF, records a Cash payment, relaunches and verifies the Paid state and retained appointments. The full free customer journey creates the client, service location, horse, appointment and service, completes a Visit, dismisses the follow-up assistant and verifies invoice-ready work survives relaunch. Fresh setup is also verified during a subscription outage and a deliberately pending verification request.

The full iOS 26 UI invocation initially completed with 212 passes and six failures. Two failures were stale assertions: the appointment warning already describes retained recorded work, and free users now see scheduling guidance. One batch-work restoration test timed out inside XCTest event synthesis; its fresh rerun passed all persistence assertions without changing the test or business code. Three removal tests exposed a real presentation issue: lifecycle logs showed WorkItemEditorView losing its SwiftUI identity as the dismissal environment changed, closing its native confirmation. Moving only the work-item sheet presenter from the conditional Form to VisitEditorView's stable NavigationStack root preserved the editor and its alert. Query/alert-host experiments did not help and were reverted. All temporary diagnostics were removed; existing native cancellation, confirmation, replacement and price-edit regressions verify the fix. Evidence includes `ui26-removal-lifecycle*`, `removal-observation.log`, and `ui26-final-six*`. All six rerun methods passed; the two affected work-item regressions also passed on iOS 18. The coverage manifests list every unique passing method. This is passing evidence across runs, not a claim that the initial full invocation passed.

The largest-text Dark Mode invitation screenshot was exported and visually inspected in `pro-invitation-visual/`; its text remains scrollable and both 44-point actions are reachable.

## Commands and environments

All Xcode test runs use `FarrierFlow.xcodeproj`, scheme `FarrierFlow`, `.derivedData/release-sync`, one destination, `-parallel-testing-enabled NO` and `-maximum-parallel-testing-workers 1`. After the initial RED run, `-disableAutomaticPackageResolution -collect-test-diagnostics never` preserve existing resolved dependencies and omit unnecessary sysdiagnose collection on assertion failures. Each Xcode log begins with its exact command line.

- iOS 18: iPhone 16 Plus, `11EABFF8-E255-42EE-9CBC-475D2949623C`.
- iOS 26.5: iPhone 17e, `B0549D0D-FF80-4C6B-BE64-1D66CD676D63`.
- Unit suites use `-only-testing:FarrierFlowTests`.
- The focused iOS 18 UI run selects SubscriptionFlowUITests, SubscriptionReadOnlyUITests and OwnerSetupUITests' free customer journey, largest accessibility size and landscape paths. Subsequent commands select only failed methods after their drivers changed.
- The full iOS 26 UI run uses `-only-testing:FarrierFlowUITests`.
- Release builds use `xcodebuild build -configuration Release` for both simulator IDs above and `generic/platform=iOS`; the exact invocations are in `release-ios18.log`, `release-ios26.log` and `release-iphone.log`. No archive/export/upload was performed.
- Packaged validation uses `scripts/validate-release-sync.py`, `codesign --verify --deep --strict`, `plutil -lint`, privacy-source equality and `git diff --check`; `package-verification.json` records checked exit codes.
- Catalog: `xcrun xcstringstool compile --dry-run --output-directory output/free-access-2026-12-04/catalog-check FarrierFlow/Resources/Localizable.xcstrings`.

The current checkout is `/Users/prometheus/Desktop/Folders/FarrierFlow` on `main`. Historical uncommitted release work was snapshotted before editing and preserved. Only ordinary test simulators and isolated test stores were used; restore-acceptance simulators, physical phones and production data were not touched. A new distributed app build is required for these changes to reach App Store users.

Existing warnings remain: the @Entry appointmentSaved closure-comparison advisory and AppIntents metadata extraction skipped because the app has no AppIntents dependency. Simulator automation also logs duplicate WebCore/WebKit accessibility classes. No temporary diagnostic code remains. Both task test simulators are shut down, with no task-owned build, test or log process retained.
