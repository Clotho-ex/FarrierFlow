import Testing
@testable import FarrierFlow

@Suite("Subscription-independent root state")
struct SubscriptionRootStateTests {
    @Test(arguments: [
        (false, false, SubscriptionRootState.ownerSetup),
        (true, false, .app),
        (false, true, .app),
        (true, true, .app),
    ])
    func rootState(hasIdentity: Bool, hasExistingBusinessData: Bool, expected: SubscriptionRootState) {
        #expect(SubscriptionRootRules.state(
            hasIdentity: hasIdentity,
            hasExistingBusinessData: hasExistingBusinessData
        ) == expected)
    }
}
