import Foundation

nonisolated enum SubscriptionAccess: Equatable, Sendable {
    case loading
    case free
    case pro
    case unavailable

    var allowsMutations: Bool {
        // Pro is optional support. Billing and verification never restrict business work.
        true
    }
}

nonisolated enum SubscriptionOperation: Equatable, Sendable {
    case idle
    case refreshing
    case purchasing(planID: String)
    case restoring
}

nonisolated enum SubscriptionPlanLoadState: Equatable, Sendable {
    case loading
    case available
    case unavailable
}

nonisolated enum SubscriptionRecoveryFeedback: Equatable, Sendable {
    case refreshed
    case refreshFailed
    case restored
    case noActivePurchase
    case restoreFailed

    var message: LocalizedStringResource {
        switch self {
        case .refreshed: "Subscription status updated."
        case .refreshFailed: "Couldn’t refresh subscription information. Try again."
        case .restored: "FarrierFlow Pro restored."
        case .noActivePurchase: "No active FarrierFlow Pro subscription was found."
        case .restoreFailed: "FarrierFlow couldn’t restore purchases. Try again."
        }
    }

    var isFailure: Bool {
        self == .refreshFailed || self == .restoreFailed
    }
}
