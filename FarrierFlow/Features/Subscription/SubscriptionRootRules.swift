nonisolated enum SubscriptionRootState: Equatable {
    case ownerSetup
    case app
}

nonisolated enum SubscriptionRootRules {
    static func state(
        hasIdentity: Bool,
        hasExistingBusinessData: Bool
    ) -> SubscriptionRootState {
        hasIdentity || hasExistingBusinessData ? .app : .ownerSetup
    }
}
