import Foundation
import Testing
@testable import FarrierFlow

@Suite("Onboarding experience")
@MainActor
struct OnboardingExperienceModelTests {
    @Test
    func freshInstallResumesBriefingWithoutReportingDuplicateStarts() throws {
        try withDefaults { defaults in
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            model.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            #expect(model.step == .briefing)
            #expect(reopened.step == .briefing)
            #expect(reopened.navigationPath.isEmpty)
            #expect(analytics.events == [.onboardingStarted])
        }
    }

    @Test
    func briefingLeadsToBusinessAndResumesSavedIdentityForReview() throws {
        try withDefaults { defaults in
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            model.briefingDidFinish(analyticsClient: analytics)
            model.briefingDidFinish(analyticsClient: analytics)
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: true, analyticsClient: analytics)
            #expect(reopened.step == .business)
            #expect(reopened.navigationPath == [.business])
            #expect(analytics.events == [.onboardingStarted, .onboardingBriefingCompleted])
        }
    }

    @Test
    func businessSetupEntersAppWithoutPurchaseAndReportsCompletionOnce() throws {
        try withDefaults { defaults in
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            model.briefingDidFinish(analyticsClient: analytics)
            model.businessSetupDidFinish(hasValidBusinessProfile: true, analyticsClient: analytics)
            model.businessSetupDidFinish(hasValidBusinessProfile: true, analyticsClient: analytics)
            #expect(model.step == .completed)
            #expect(model.navigationPath.isEmpty)
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: true, analyticsClient: analytics)
            #expect(reopened.step == .completed)
            #expect(analytics.events == [
                .onboardingStarted, .onboardingBriefingCompleted,
                .businessSetupCompleted, .onboardingCompleted,
            ])
        }
    }

    @Test
    func invalidBusinessDoesNotFinishSetup() throws {
        try withDefaults { defaults in
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false)
            model.briefingDidFinish()
            model.businessSetupDidFinish(hasValidBusinessProfile: false)
            #expect(model.step == .business)
        }
    }

    @Test
    func nativeBackNavigationPersistsBriefingAndDoesNotRepeatFunnelEvents() throws {
        try withDefaults { defaults in
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            model.briefingDidFinish(analyticsClient: analytics)
            model.navigationPathDidChange([])
            #expect(model.step == .briefing)
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: true, analyticsClient: analytics)
            #expect(reopened.navigationPath.isEmpty)
            reopened.briefingDidFinish(analyticsClient: analytics)
            reopened.businessSetupDidFinish(hasValidBusinessProfile: true, analyticsClient: analytics)
            #expect(analytics.events == [
                .onboardingStarted, .onboardingBriefingCompleted,
                .businessSetupCompleted, .onboardingCompleted,
            ])
        }
    }

    @Test(arguments: [(true, false), (false, true)])
    func existingWorkspaceBypassesOnboardingWithoutFunnelEvents(hasProfile: Bool, hasData: Bool) throws {
        try withDefaults { defaults in
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: hasProfile, hasExistingBusinessData: hasData,
                          analyticsClient: analytics)
            #expect(model.step == .completed)
            #expect(analytics.events.isEmpty)
        }
    }

    @Test(arguments: ["welcome", "workflow"])
    func legacyFirstRunStepsResumeBriefing(step: String) throws {
        try withDefaults { defaults in
            defaults.set(step, forKey: "onboarding.currentStep")
            defaults.set(1, forKey: "onboarding.inProgressVersion")
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false)
            #expect(model.step == .briefing)
            #expect(model.navigationPath.isEmpty)
        }
    }

    @Test(arguments: [true, false])
    func legacyPaywallResumesWithoutAPurchaseGate(hasProfile: Bool) throws {
        try withDefaults { defaults in
            defaults.set("subscription", forKey: "onboarding.currentStep")
            defaults.set(1, forKey: "onboarding.inProgressVersion")
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: hasProfile, analyticsClient: analytics)
            #expect(model.step == (hasProfile ? .completed : .business))
            #expect(model.navigationPath == (hasProfile ? [] : [.business]))
            #expect(analytics.events.isEmpty)
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: hasProfile)
            #expect(reopened.step == model.step)
        }
    }

    @Test
    func staleUnversionedStepRestartsBriefing() throws {
        try withDefaults { defaults in
            defaults.set("subscription", forKey: "onboarding.currentStep")
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: true)
            #expect(model.step == .briefing)
        }
    }

    @Test
    func cloudBusinessRestoreCompletesAlreadyStartedBriefingWithoutPurchase() throws {
        try withDefaults { defaults in
            let analytics = AnalyticsSpy()
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false, analyticsClient: analytics)
            model.cloudBusinessDidRestore(hasValidBusinessProfile: false)
            #expect(model.step == .briefing)
            model.cloudBusinessDidRestore(hasValidBusinessProfile: true)
            #expect(model.step == .completed)
            #expect(analytics.events == [.onboardingStarted])
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: true)
            #expect(reopened.step == .completed)
        }
    }

    @Test
    func completedVersionRemainsIndependentFromBusinessRecords() throws {
        try withDefaults { defaults in
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false)
            model.briefingDidFinish()
            model.businessSetupDidFinish(hasValidBusinessProfile: true)
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: false)
            #expect(reopened.step == .completed)
        }
    }

    @Test(arguments: [SubscriptionAccess.loading, .free, .pro, .unavailable])
    func proInvitationWaitsForCompletedWorkAndVerifiedFreeStatus(access: SubscriptionAccess) throws {
        try withDefaults { defaults in
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: true)
            #expect(!model.shouldInviteToPro(access: access, hasCompletedWork: false))
            #expect(model.shouldInviteToPro(access: access, hasCompletedWork: true) == (access == .free))
        }
    }

    @Test
    func proInvitationDoesNotAppearDuringOnboarding() throws {
        try withDefaults { defaults in
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: false)
            #expect(!model.shouldInviteToPro(access: .free, hasCompletedWork: true))
        }
    }

    @Test
    func proInvitationDismissalSurvivesRelaunchAndSubscriptionChanges() throws {
        try withDefaults { defaults in
            let model = OnboardingExperienceModel(defaults: defaults)
            model.resolve(hasValidBusinessProfile: true)
            #expect(model.shouldInviteToPro(access: .free, hasCompletedWork: true))
            model.dismissProInvitation()
            #expect(!model.shouldInviteToPro(access: .free, hasCompletedWork: true))
            let reopened = OnboardingExperienceModel(defaults: defaults)
            reopened.resolve(hasValidBusinessProfile: true)
            #expect(!reopened.shouldInviteToPro(access: .pro, hasCompletedWork: true))
            #expect(!reopened.shouldInviteToPro(access: .free, hasCompletedWork: true))
        }
    }

    @Test
    func firstUseHintsRemainDismissedAfterRelaunch() throws {
        try withDefaults { defaults in
            let model = OnboardingExperienceModel(defaults: defaults)
            #expect(model.showsInvoiceCreationHint)
            #expect(model.showsPaymentRecordingHint)
            model.markInvoiceCreationHintSeen()
            model.markPaymentRecordingHintSeen()
            let reopened = OnboardingExperienceModel(defaults: defaults)
            #expect(!reopened.showsInvoiceCreationHint)
            #expect(!reopened.showsPaymentRecordingHint)
        }
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suiteName = "OnboardingExperienceModelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try body(defaults)
    }
}
