#if DEBUG
import Foundation
import SwiftData
import SwiftUI

struct UITestLaunchConfiguration {
    static let storeNameEnvironmentKey = "FARRIERFLOW_UI_TEST_STORE"
    static let screenshotModeEnvironmentKey = "FARRIERFLOW_SCREENSHOT_MODE"
    static let referenceDateEnvironmentKey = "FARRIERFLOW_UI_TEST_NOW"
    static let screenshotStageEnvironmentKey = "FARRIERFLOW_SCREENSHOT_STAGE"
    static let unitTestHostEnvironmentKey = "FARRIERFLOW_UNIT_TEST_HOST"
    static let cameraUnavailableEnvironmentKey =
        "FARRIERFLOW_UI_TEST_CAMERA_UNAVAILABLE"
    static let scenarioEnvironmentKey = "FARRIERFLOW_UI_TEST_SCENARIO"
    static let dynamicTypeSizeEnvironmentKey =
        "FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"
    static let colorSchemeEnvironmentKey =
        "FARRIERFLOW_UI_TEST_COLOR_SCHEME"
    static let subscriptionAccessEnvironmentKey =
        "FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"
    static let businessCurrencyEnvironmentKey =
        "FARRIERFLOW_UI_TEST_BUSINESS_CURRENCY"

    let storeURL: URL?
    let forcesCameraUnavailable: Bool
    let forcesDeletionSaveFailure: Bool
    let scenario: UITestScenario?
    let dynamicTypeSize: DynamicTypeSize?
    let colorScheme: ColorScheme?
    let subscriptionAccess: SubscriptionUITestAccess
    let businessCurrencyCode: String
    let isScreenshotMode: Bool
    let referenceDate: Date?
    let screenshotStage: ScreenshotFixtureStage?
    let launchMode: UITestLaunchMode

    var onboardingDefaults: UserDefaults? {
        guard let storeURL else { return nil }
        let suiteName = "FarrierFlow.UITests.\(storeURL.deletingPathExtension().lastPathComponent)"
        return UserDefaults(suiteName: suiteName)
    }

    init(processInfo: ProcessInfo = .processInfo) {
        var environment = processInfo.environment
        if environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil {
            environment[Self.unitTestHostEnvironmentKey] = "1"
        }
        self.init(
            environment: environment,
            applicationSupportURL: FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0]
        )
    }

    init(environment: [String: String], applicationSupportURL: URL) {
        forcesCameraUnavailable =
            environment[Self.cameraUnavailableEnvironmentKey] == "1"
        forcesDeletionSaveFailure = environment["FARRIERFLOW_UI_TEST_DELETE_FAILURE"] == "1"
        scenario = environment[Self.scenarioEnvironmentKey]
            .flatMap(UITestScenario.init(rawValue:))
        dynamicTypeSize = switch environment[
            Self.dynamicTypeSizeEnvironmentKey
        ] {
        case "accessibility5":
            .accessibility5
        default:
            nil
        }
        colorScheme = switch environment[
            Self.colorSchemeEnvironmentKey
        ] {
        case "dark":
            .dark
        case "light":
            .light
        default:
            nil
        }
        subscriptionAccess = environment[
            Self.subscriptionAccessEnvironmentKey
        ]
        .flatMap(SubscriptionUITestAccess.init(rawValue:)) ?? .full
        businessCurrencyCode = environment[
            Self.businessCurrencyEnvironmentKey
        ]
        .flatMap { BusinessCurrency.isSupported($0) ? $0.uppercased() : nil }
            ?? BusinessCurrency.unitedStatesDollar.rawValue
        let screenshotModeValue = environment[Self.screenshotModeEnvironmentKey]
        isScreenshotMode = screenshotModeValue == "1"
        referenceDate = environment[Self.referenceDateEnvironmentKey]
            .flatMap { ISO8601DateFormatter().date(from: $0) }
        screenshotStage = environment[Self.screenshotStageEnvironmentKey]
            .flatMap(ScreenshotFixtureStage.init(rawValue:))

        if let rawName = environment[Self.storeNameEnvironmentKey] {
            let allowed = CharacterSet.alphanumerics.union(
                CharacterSet(charactersIn: "-_")
            )
            let sanitized = rawName.unicodeScalars
                .filter(allowed.contains)
                .map(String.init)
                .joined()

            if sanitized.isEmpty {
                storeURL = nil
            } else {
                storeURL = applicationSupportURL
                    .appending(path: "UITests", directoryHint: .isDirectory)
                    .appending(path: "\(sanitized).store")
            }
        } else if environment[Self.unitTestHostEnvironmentKey] == "1" {
            storeURL = applicationSupportURL
                .appending(path: "UITests", directoryHint: .isDirectory)
                .appending(path: "UnitTestHost.store")
        } else {
            storeURL = nil
        }

        if screenshotModeValue != nil && !isScreenshotMode {
            launchMode = .invalidScreenshot
        } else if isScreenshotMode {
            let hasRequiredInputs = storeURL != nil
                && environment[Self.storeNameEnvironmentKey] != nil
                && scenario == .appStoreShowcase
                && referenceDate != nil
                && screenshotStage != nil
            launchMode = hasRequiredInputs ? .isolated : .invalidScreenshot
        } else {
            launchMode = storeURL == nil ? .production : .isolated
        }
    }

    @MainActor
    func prepare(_ container: ModelContainer) throws {
        guard let storeURL else { return }
        if let scenario {
            let photographRootURL = storeURL.deletingPathExtension()
                .appending(path: PhotographConstants.rootDirectoryName, directoryHint: .isDirectory)
            try UITestFixtures.seed(
                scenario,
                in: container,
                currencyCode: businessCurrencyCode,
                photographRootURL: photographRootURL,
                showcasePhotoSourceURL: isScreenshotMode
                    ? storeURL.deletingLastPathComponent().appending(
                        path: "ShowcaseHoofPhotos",
                        directoryHint: .isDirectory
                    )
                    : nil,
                now: referenceDate ?? .now,
                screenshotStage: screenshotStage
            )
            if scenario == .visitSummary, launchMode == .isolated,
               ProcessInfo.processInfo.environment["FARRIERFLOW_UI_TEST_UNREADABLE_SUMMARY_PHOTOS"] == "1" {
                let fileStore = PhotographFileStore(rootURL: photographRootURL)
                for photograph in try container.mainContext.fetch(FetchDescriptor<Photograph>()) {
                    try Data("Unreadable UI test photo".utf8).write(to: fileStore.canonicalURL(for: photograph.id))
                }
            }
            if scenario == .nextAppointment,
               ProcessInfo.processInfo.environment["FARRIERFLOW_UI_TEST_NEXT_APPOINTMENT_CARD"] == "1",
               let onboardingDefaults {
                let followUps = AppWorkflowActions(preferences: onboardingDefaults)
                let visits = try container.mainContext.fetch(FetchDescriptor<Visit>())
                for visit in visits where visit.completedAt != nil {
                    followUps.queueVisitFollowUp(visitID: visit.persistentModelID, in: container)
                }
            }
        } else {
            try UITestFixtures.seedOwnerIdentity(in: container)
        }
    }
}

enum UITestLaunchMode: Equatable {
    case production
    case isolated
    case invalidScreenshot
}

enum ScreenshotFixtureStage: String {
    case active
    case completed
}

enum UITestScenario: String {
    case visitWorkflow = "visit-workflow"
    case activeVisitPhoto = "active-visit-photo"
    case sameNameVisitPhotos = "same-name-visit-photos"
    case ambiguousVisitPhotos = "ambiguous-visit-photos"
    case sameNameBatchWork = "same-name-batch-work"
    case appStoreShowcase = "app-store-showcase"
    case todayStops = "today-stops"
    case todayStopsBoundary = "today-stops-boundary"
    case todayFeaturedBoundary = "today-featured-boundary"
    case todayEmpty = "today-empty"
    case todayReady = "today-ready"
    case todayFuture = "today-future"
    case todayComplete = "today-complete"
    case invoiceReady = "invoice-ready"
    case photoBatch = "photo-batch"
    case invoiceMatchingNames = "invoice-matching-names"
    case invoiceMatchingAtDifferentLocations = "invoice-matching-locations"
    case paymentPending = "payment-pending"
    case deletionReferences = "deletion-references"
    case nextAppointment = "next-appointment"
    case clientDirectory = "client-directory"
    case scheduleRows = "schedule-rows"
    case scheduleReview = "schedule-review"
    case unbookedFollowUps = "unbooked-follow-ups"
    case appointmentMessages = "appointment-messages"
    case appointmentMessagesSingleClient = "appointment-messages-single-client"
    case visitSummary = "visit-summary"
    case visitSummaryBilling = "visit-summary-billing"
    case visitSummarySingleClient = "visit-summary-single-client"
    case ownerSetup = "owner-setup"
}

nonisolated enum SubscriptionUITestAccess: String, Sendable {
    case full
    case readOnly = "read-only"
    case purchaseCancellation = "purchase-cancellation"
    case purchaseFailure = "purchase-failure"
    case restoreSuccess = "restore-success"
    case noTrial = "no-trial"
    case outage
    case updatePro = "update-pro"
    case verificationPending = "verification-pending"
}

nonisolated private enum SubscriptionUITestError: Error { case expected }

@MainActor
struct UITestSubscriptionClient: SubscriptionClient {
    let configuration: UITestLaunchConfiguration

    func customerInfo() async throws -> SubscriptionCustomerSnapshot {
        if configuration.subscriptionAccess == .verificationPending {
            try await Task.sleep(for: .seconds(300))
        }
        if configuration.subscriptionAccess == .outage {
            throw SubscriptionUITestError.expected
        }
        return .init(hasActiveProEntitlement: configuration.subscriptionAccess == .full)
    }

    func offerings() async throws -> [SubscriptionPlan] {
        if configuration.subscriptionAccess == .outage {
            throw SubscriptionUITestError.expected
        }
        let trial: SubscriptionTrial? = configuration.subscriptionAccess == .noTrial
            ? nil
            : .init(duration: 2, unit: .week)
        return [
            .init(
                id: "annual",
                productID: SubscriptionProduct.yearly,
                kind: .annual,
                displayName: "Annual",
                localizedPrice: "$119.99",
                localizedMonthlyEquivalent: "$10.00",
                price: Decimal(string: "119.99"),
                currencyCode: "USD",
                subscriptionPeriod: "year",
                introductoryTrial: trial
            ),
            .init(
                id: "monthly",
                productID: SubscriptionProduct.monthly,
                kind: .monthly,
                displayName: "Monthly",
                localizedPrice: "$14.99",
                price: Decimal(string: "14.99"),
                currencyCode: "USD",
                subscriptionPeriod: "month",
                introductoryTrial: trial
            ),
        ]
    }

    func purchase(planID: String) async throws -> SubscriptionPurchaseResult {
        switch configuration.subscriptionAccess {
        case .purchaseCancellation:
            .init(customer: .init(hasActiveProEntitlement: false), wasCancelled: true)
        case .purchaseFailure:
            throw SubscriptionUITestError.expected
        default:
            .init(customer: .init(hasActiveProEntitlement: true), wasCancelled: false)
        }
    }

    func restorePurchases() async throws -> SubscriptionCustomerSnapshot {
        let access = configuration.subscriptionAccess
        if access == .outage { throw SubscriptionUITestError.expected }
        return .init(hasActiveProEntitlement: access == .full || access == .restoreSuccess)
    }

    func customerInfoUpdates() async -> AsyncStream<SubscriptionCustomerSnapshot> {
        let emitsPro = configuration.subscriptionAccess == .updatePro
        return AsyncStream { continuation in
            if emitsPro {
                continuation.yield(.init(hasActiveProEntitlement: true))
            }
            continuation.finish()
        }
    }
}
#endif
