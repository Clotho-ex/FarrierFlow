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
    case purchasing(planID: String)
    case restoring
}

nonisolated enum SubscriptionPlanLoadState: Equatable, Sendable {
    case loading
    case available
    case unavailable
}
