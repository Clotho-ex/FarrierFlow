import Testing
@testable import FarrierFlow

@Suite("Subscription access model", .serialized)
@MainActor
struct SubscriptionAccessModelTests {
    @Test(arguments: [SubscriptionAccess.loading, .free, .pro, .unavailable])
    func everySubscriptionStateAllowsBusinessWork(access: SubscriptionAccess) {
        #expect(access.allowsMutations)
    }

    @Test func activeProEntitlementGrantsProAccess() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: true))
        let model = SubscriptionAccessModel(client: client)
        await model.refresh()
        #expect(model.access == .pro)
        #expect(model.allowsMutations)
    }

    @Test func unrelatedEntitlementDoesNotGrantPro() {
        #expect(!SubscriptionCustomerRules.snapshot(activeEntitlementIDs: ["other"]).hasActiveProEntitlement)
        #expect(SubscriptionCustomerRules.snapshot(activeEntitlementIDs: ["other", "pro"]).hasActiveProEntitlement)
    }

    @Test func confirmedInactiveEntitlementGrantsFreeAccess() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        let model = SubscriptionAccessModel(client: client)
        await model.refresh()
        #expect(model.access == .free)
        #expect(model.allowsMutations)
    }

    @Test func initialCustomerFailureKeepsFullAppAvailable() async {
        let client = TestSubscriptionClient(customerError: TestError.failed)
        let model = SubscriptionAccessModel(client: client)
        await model.refresh()
        #expect(model.access == .unavailable)
        #expect(model.allowsMutations)
        #expect(model.errorMessage != nil)
    }

    @Test func refreshFailureRetainsLastConfirmedProAccess() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: true))
        let model = SubscriptionAccessModel(client: client)
        await model.refresh()
        client.setCustomerError(TestError.failed)
        await model.refresh()
        #expect(model.access == .pro)
        #expect(model.errorMessage != nil)
    }

    @Test func validOfferingLoadsAnnualThenMonthly() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.annual])
        let model = SubscriptionAccessModel(client: client)
        await model.refresh()
        #expect(model.plans.map(\.kind) == [.annual, .monthly])
        #expect(model.planLoadState == .available)
        #expect(model.paywallIsAvailable)
    }

    @Test func concurrentRefreshKeepsPlansLoadingAndMakesOneOfferingsRequest() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.annual])
        client.suspendOfferings()
        let model = SubscriptionAccessModel(client: client)

        let firstRefresh = Task { await model.refresh() }
        await eventually { client.offeringsRequestCount == 1 }
        #expect(model.access == .free)
        #expect(model.planLoadState == .loading)

        let secondRefresh = Task { await model.refresh() }
        await Task.yield()
        await Task.yield()
        #expect(client.offeringsRequestCount == 1)

        client.resumeOfferings()
        await firstRefresh.value
        await secondRefresh.value

        #expect(model.planLoadState == .available)
        #expect(model.paywallIsAvailable)
    }

    @Test func missingOrDuplicatePlanMakesPaywallUnavailable() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.monthly])
        let model = SubscriptionAccessModel(client: client)
        await model.refresh()
        #expect(model.plans.isEmpty)
        #expect(model.planLoadState == .unavailable)
        #expect(!model.paywallIsAvailable)
        #expect(model.errorMessage != nil)
    }

    @Test func successfulPurchaseUsesReturnedCustomerInfo() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.annual])
        client.setPurchaseResult(.init(customer: .init(hasActiveProEntitlement: true), wasCancelled: false))
        let model = SubscriptionAccessModel(client: client)
        let analytics = AnalyticsSpy()
        await model.refresh()
        await model.purchase(planID: Self.monthly.id, analyticsClient: analytics)
        #expect(model.access == .pro)
        #expect(model.operation == .idle)
        #expect(model.errorMessage == nil)
        #expect(client.purchasedPlanIDs == [Self.monthly.id])
        #expect(analytics.events == [
            .subscriptionPurchaseStarted(.monthly),
            .subscriptionPurchaseCompleted(.monthly),
        ])
    }

    @Test func cancelledPurchaseReturnsToIdleWithoutError() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.annual])
        client.setPurchaseResult(.init(customer: .init(hasActiveProEntitlement: false), wasCancelled: true))
        let model = SubscriptionAccessModel(client: client)
        let analytics = AnalyticsSpy()
        await model.refresh()
        await model.purchase(planID: Self.annual.id, analyticsClient: analytics)
        #expect(model.access == .free)
        #expect(model.operation == .idle)
        #expect(model.errorMessage == nil)
        #expect(analytics.events == [
            .subscriptionPurchaseStarted(.annual),
            .subscriptionPurchaseCancelled(.annual),
        ])
    }

    @Test func purchaseFailureRetainsConfirmedAccessAndShowsError() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.annual])
        client.setPurchaseError(TestError.failed)
        let model = SubscriptionAccessModel(client: client)
        let analytics = AnalyticsSpy()
        await model.refresh()

        await model.purchase(planID: Self.monthly.id, analyticsClient: analytics)

        #expect(model.access == .free)
        #expect(model.operation == .idle)
        #expect(model.errorMessage != nil)
        #expect(analytics.events == [.subscriptionPurchaseStarted(.monthly)])
    }

    @Test func purchaseWithoutActiveEntitlementDoesNotReportCompletion() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setPlans([Self.monthly, Self.annual])
        client.setPurchaseResult(.init(customer: .init(hasActiveProEntitlement: false), wasCancelled: false))
        let model = SubscriptionAccessModel(client: client)
        let analytics = AnalyticsSpy()
        await model.refresh()

        await model.purchase(planID: Self.annual.id, analyticsClient: analytics)

        #expect(analytics.events == [.subscriptionPurchaseStarted(.annual)])
    }

    @Test func restoreGrantsProOnlyFromReturnedCustomerInfo() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setRestoreCustomer(.init(hasActiveProEntitlement: true))
        let model = SubscriptionAccessModel(client: client)
        let analytics = AnalyticsSpy()
        await model.refresh()
        await model.restorePurchases(analyticsClient: analytics)
        #expect(model.access == .pro)
        #expect(model.operation == .idle)
        #expect(analytics.events == [.subscriptionRestoreCompleted])
        #expect(model.recoveryFeedback == .restored)
    }

    @Test func restoreWithoutActivePurchaseReportsTheResult() async {
        let client = TestSubscriptionClient()
        let model = SubscriptionAccessModel(client: client)
        await model.restorePurchases()

        #expect(model.access == .free)
        #expect(model.recoveryFeedback == .noActivePurchase)
        #expect(model.operation == .idle)
        #expect(model.errorMessage == nil)
    }

    @Test func retryReportsFailureAndSuccessfulRecovery() async {
        let client = TestSubscriptionClient(customerError: TestError.failed)
        let model = SubscriptionAccessModel(client: client)
        await model.retry()
        #expect(model.access == .unavailable)
        #expect(model.recoveryFeedback == .refreshFailed)

        client.setCustomerError(nil)
        client.setPlans([Self.monthly, Self.annual])
        client.suspendOfferings()
        let retry = Task { await model.retry() }
        await eventually { client.offeringsRequestCount == 2 }
        #expect(model.operation == .refreshing)
        #expect(model.recoveryFeedback == nil)
        client.resumeOfferings()
        await retry.value

        #expect(model.access == .free)
        #expect(model.paywallIsAvailable)
        #expect(model.recoveryFeedback == .refreshed)
        #expect(model.operation == .idle)
    }

    @Test func restoreFailureDoesNotReportCompletion() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        client.setRestoreError(TestError.failed)
        let model = SubscriptionAccessModel(client: client)
        let analytics = AnalyticsSpy()
        await model.refresh()

        await model.restorePurchases(analyticsClient: analytics)

        #expect(model.errorMessage != nil)
        #expect(model.recoveryFeedback == .restoreFailed)
        #expect(analytics.events.isEmpty)
    }

    @Test func startCreatesOneListenerAndAppliesUpdatesWithoutRefetch() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: false))
        let model = SubscriptionAccessModel(client: client)
        model.start()
        model.start()
        await eventually { client.listenerCount == 1 && model.access == .free }
        client.emit(.init(hasActiveProEntitlement: true))
        await eventually { model.access == .pro }
        #expect(client.customerRequestCount == 1)
        #expect(client.offeringsRequestCount == 0)
        #expect(model.planLoadState == .loading)
    }

    @Test func startupAndPaywallSharePendingVerificationWithoutGrantingEarlyAccess() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: true))
        client.setPlans([Self.monthly, Self.annual])
        client.suspendCustomerInfo()
        let model = SubscriptionAccessModel(client: client)
        model.start()
        await eventually { client.customerRequestCount == 1 }
        #expect(model.access == .loading)
        #expect(model.allowsMutations)

        let paywallRefresh = Task { await model.refresh() }
        await Task.yield()
        await Task.yield()
        #expect(client.customerRequestCount == 1)
        #expect(client.offeringsRequestCount == 0)

        client.resumeCustomerInfo()
        await paywallRefresh.value
        #expect(model.access == .pro)
        #expect(model.allowsMutations)
        #expect(client.offeringsRequestCount == 1)
        #expect(model.paywallIsAvailable)
    }

    @Test func updateStreamAppliesExpiration() async {
        let client = TestSubscriptionClient(customer: .init(hasActiveProEntitlement: true))
        let model = SubscriptionAccessModel(client: client)
        model.start()
        await eventually { model.access == .pro }
        client.emit(.init(hasActiveProEntitlement: false))
        await eventually { model.access == .free }
        #expect(model.allowsMutations)
    }

    private static let monthly = SubscriptionPlan(id: "monthly-package", productID: SubscriptionProduct.monthly, kind: .monthly, displayName: "Monthly", localizedPrice: "$14.99", subscriptionPeriod: "month")
    private static let annual = SubscriptionPlan(id: "annual-package", productID: SubscriptionProduct.yearly, kind: .annual, displayName: "Annual", localizedPrice: "$119.99", subscriptionPeriod: "year")

    private func eventually(_ condition: @escaping @MainActor () async -> Bool) async {
        for _ in 0..<200 {
            if await condition() { return }
            await Task.yield()
        }
        Issue.record("Condition was not met")
    }
}

private enum TestError: Error { case failed }

@MainActor
private final class TestSubscriptionClient: SubscriptionClient, @unchecked Sendable {
    private var customer: SubscriptionCustomerSnapshot
    private var customerError: Error?
    private var offeredPlans: [SubscriptionPlan] = []
    private var purchaseResult = SubscriptionPurchaseResult(customer: .init(hasActiveProEntitlement: false), wasCancelled: false)
    private var purchaseError: Error?
    private var restoreCustomer = SubscriptionCustomerSnapshot(hasActiveProEntitlement: false)
    private var restoreError: Error?
    private var continuation: AsyncStream<SubscriptionCustomerSnapshot>.Continuation?
    private var suspendsCustomerInfo = false
    private var customerContinuations: [CheckedContinuation<SubscriptionCustomerSnapshot, Error>] = []
    private var suspendsOfferings = false
    private var offeringsContinuations: [CheckedContinuation<[SubscriptionPlan], Error>] = []
    private(set) var customerRequestCount = 0
    private(set) var offeringsRequestCount = 0
    private(set) var listenerCount = 0
    private(set) var purchasedPlanIDs: [String] = []

    init(customer: SubscriptionCustomerSnapshot = .init(hasActiveProEntitlement: false), customerError: Error? = nil) {
        self.customer = customer
        self.customerError = customerError
    }

    func customerInfo() async throws -> SubscriptionCustomerSnapshot {
        customerRequestCount += 1
        if suspendsCustomerInfo {
            return try await withCheckedThrowingContinuation { customerContinuations.append($0) }
        }
        if let customerError { throw customerError }
        return customer
    }
    func offerings() async throws -> [SubscriptionPlan] {
        offeringsRequestCount += 1
        guard suspendsOfferings else { return offeredPlans }
        return try await withCheckedThrowingContinuation { continuation in
            offeringsContinuations.append(continuation)
        }
    }
    func purchase(planID: String) async throws -> SubscriptionPurchaseResult {
        purchasedPlanIDs.append(planID)
        if let purchaseError { throw purchaseError }
        return purchaseResult
    }
    func restorePurchases() async throws -> SubscriptionCustomerSnapshot {
        if let restoreError { throw restoreError }
        return restoreCustomer
    }
    func customerInfoUpdates() async -> AsyncStream<SubscriptionCustomerSnapshot> {
        let (stream, continuation) = AsyncStream<SubscriptionCustomerSnapshot>.makeStream()
        self.continuation = continuation
        listenerCount += 1
        return stream
    }
    func setCustomerError(_ error: Error?) { customerError = error }
    func suspendCustomerInfo() { suspendsCustomerInfo = true }
    func resumeCustomerInfo() {
        suspendsCustomerInfo = false
        let continuations = customerContinuations
        customerContinuations.removeAll()
        for continuation in continuations { continuation.resume(returning: customer) }
    }
    func setPlans(_ plans: [SubscriptionPlan]) { offeredPlans = plans }
    func suspendOfferings() { suspendsOfferings = true }
    func resumeOfferings() {
        suspendsOfferings = false
        let continuations = offeringsContinuations
        offeringsContinuations.removeAll()
        for continuation in continuations {
            continuation.resume(returning: offeredPlans)
        }
    }
    func setPurchaseResult(_ result: SubscriptionPurchaseResult) { purchaseResult = result }
    func setPurchaseError(_ error: Error?) { purchaseError = error }
    func setRestoreCustomer(_ customer: SubscriptionCustomerSnapshot) { restoreCustomer = customer }
    func setRestoreError(_ error: Error?) { restoreError = error }
    func emit(_ customer: SubscriptionCustomerSnapshot) { continuation?.yield(customer) }
}
