//
//  RootView.swift
//  FarrierFlow
//
//  Created by Yusufcan Var on 26.07.2026.
//

import Foundation
import AuthenticationServices
import Combine
import OSLog
import SwiftData
import SwiftUI
import UIKit

struct RootView: View {
    private static let logger = Logger(
        subsystem: "com.farrierflow.yusufcan.FarrierFlow",
        category: "PhotographReconciliation"
    )

    @Environment(PhotographLibrary.self) private var photographLibrary
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(\.modelContext) private var context
    @Environment(\.backupSync) private var backupSync
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appExperience) private var experience
    @State private var workflowActions: AppWorkflowActions
    @State private var setupModel = OwnerSetupReadinessModel()
    @State private var onboarding: OnboardingExperienceModel
    @State private var showsBackupInvitation = false
    @State private var hasPresentedInitialContent = false
    @State private var hasForegroundAccess = false
    private let onboardingDefaults: UserDefaults

    init(onboardingDefaults: UserDefaults = .standard) {
        self.onboardingDefaults = onboardingDefaults
        _workflowActions = State(initialValue: AppWorkflowActions(preferences: onboardingDefaults))
        _onboarding = State(
            initialValue: OnboardingExperienceModel(defaults: onboardingDefaults)
        )
    }

    var body: some View {
        Group {
            switch setupModel.loadState {
            case .loading:
                ProgressView("Loading FarrierFlow…")
            case .failed:
                ContentUnavailableView {
                    Label("FarrierFlow Unavailable", systemImage: "exclamationmark.circle")
                } description: {
                    Text("FarrierFlow couldn’t load your business setup.")
                } actions: {
                    Button("Retry", action: resolveInitialSetup)
                }
            case .loaded:
                if experience?.role == .horseOwner {
                    ClientCompanionView()
                } else if experience != nil, experience?.role == nil {
                    AppExperienceView()
                } else if onboarding.step != .completed {
                    OnboardingFlowView(
                        model: onboarding,
                        setupModel: setupModel
                    )
                } else {
                    switch SubscriptionRootRules.state(
                        hasIdentity: setupModel.hasValidIdentity,
                        hasExistingBusinessData: setupModel.hasExistingBusinessData
                    ) {
                    case .ownerSetup:
                        OwnerSetupView(model: setupModel) { }
                    case .app:
                        appTabs
                    }
                }
            }
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .environment(onboarding)
        .environment(\.appStartupReady, hasPresentedInitialContent)
        .task {
            resolveInitialSetup()
        }
        .background {
            if setupModel.loadState == .loaded, !hasPresentedInitialContent {
                InitialContentPresentation { hasPresentedInitialContent = true }
            }
        }
        .background {
            if hasPresentedInitialContent, experience?.role != .horseOwner, experience == nil || experience?.role == .farrier { backgroundServices }
        }
        .sheet(isPresented: $showsBackupInvitation) {
            BackupSyncSheet().dynamicTypeSize(dynamicTypeSize)
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)
            .filter { backupSync?.runtime?.acceptsSaveNotification($0) == true }) {
            backupSync?.runtime?.didSave($0)
        }
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            if experience?.role != .horseOwner { Task { await backupSync?.appleCredentialStateDidChange() } }
        }
        .onChange(of: experience?.role) { _, role in
            showsBackupInvitation = false
            backupSync?.setBusinessActive(role == .farrier)
            resolveInitialSetup()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if let access = ForegroundSyncAccess.change(for: phase, protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable) {
                if access { hasForegroundAccess = true }
                else { suspendForegroundSync() }
            }
        }
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in
            resolveInitialSetup()
        }
        .onChange(of: backupSync?.runtime?.restoredBusinessVersion) { _, version in
            guard version != nil else { return }
            resolveInitialSetup()
            onboarding.cloudBusinessDidRestore(hasValidBusinessProfile: setupModel.hasValidIdentity)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)
        ) { _ in
            suspendForegroundSync()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )
        ) { _ in
            if scenePhase == .active { hasForegroundAccess = true }
            guard hasPresentedInitialContent, experience?.role != .horseOwner else { return }
            Task { await reconcilePhotographs() }
        }
    }

    private var backgroundServices: some View {
        Color.clear
            .accessibilityHidden(true)
            .task {
                analyticsClient.start()
                subscription.start()
                await reconcilePhotographs()
            }
            .task(id: hasForegroundAccess) {
                if hasForegroundAccess { await backupSync?.resumeFromBackground() }
            }
            .task(id: backupSync?.authenticationObservationID) {
                await backupSync?.observeAuthentication()
            }
            .task {
                var previousConnection: Bool?
                for await connected in SyncConnectivity.changes() {
                    guard !Task.isCancelled else { return }
                    if connected, previousConnection == false { await backupSync?.connectionBecameAvailable() }
                    previousConnection = connected
                }
            }
            .task(id: cloudObservationScope) {
                if cloudObservationScope.active { await backupSync?.observeWorkspace() }
            }
            .task(id: backupInvitationReady) {
                if backupInvitationReady, backupSync?.consumeInvitation() == true {
                    showsBackupInvitation = true
                }
            }
    }

    private var cloudObservationScope: CloudObservationScope {
        .init(account: backupSync?.session?.accountID, workspace: backupSync?.runtime?.workspaceID,
              active: hasForegroundAccess && backupSync?.isForegroundSyncAllowed == true)
    }

    private func suspendForegroundSync() {
        hasForegroundAccess = false
        backupSync?.suspendForBackground()
    }

    private var backupInvitationReady: Bool {
        onboarding.step == .completed && setupModel.hasValidIdentity &&
            onboardingDefaults.bool(forKey: "backupSync.newBusinessSetup") &&
            backupSync?.shouldOfferInvitation == true
    }

    private var appTabs: some View {
        @Bindable var workflowActions = workflowActions
        let tabSelection = Binding(
            get: { workflowActions.selectedTab },
            set: { workflowActions.selectTabFromTabBar($0) }
        )
        return TabView(selection: tabSelection) {
            Tab("Today", systemImage: "sun.max", value: .today) {
                TodayView()
            }

            Tab("Schedule", systemImage: "calendar", value: .schedule) {
                ScheduleView(
                    opensCompletedSchedule: $workflowActions.opensCompletedSchedule,
                    scheduleReselection: workflowActions.scheduleReselection
                )
            }

            Tab("Clients", systemImage: "person.2", value: .clients) {
                ClientListView()
            }
            Tab(
                "Business",
                systemImage: "briefcase",
                value: .business
            ) {
                BusinessView()
            }
        }
        .environment(\.selectedAppTab, $workflowActions.selectedTab)
        .environment(\.appWorkflowActions, workflowActions)
        .sensoryFeedback(.success, trigger: workflowActions.appointmentSaveFeedback)
        .sensoryFeedback(.selection, trigger: workflowActions.selectedTab)
    }

    private func resolveInitialSetup() {
        setupModel.load(in: context)
        if setupModel.loadState == .loaded {
            experience?.resolve(hasBusiness: setupModel.hasValidIdentity || setupModel.hasExistingBusinessData || onboardingDefaults.integer(forKey: "onboarding.completedVersion") > 0)
            backupSync?.setBusinessActive(experience == nil || experience?.role == .farrier)
            guard experience == nil || experience?.role == .farrier else { return }
            if !setupModel.hasValidIdentity && !setupModel.hasExistingBusinessData {
                onboardingDefaults.set(true, forKey: "backupSync.newBusinessSetup")
            }
            onboarding.resolve(
                hasValidBusinessProfile: setupModel.hasValidIdentity,
                hasExistingBusinessData: setupModel.hasExistingBusinessData,
                analyticsClient: analyticsClient
            )
        }
    }

    private func reconcilePhotographs() async {
        do {
            try await photographLibrary.prepareAndReconcile()
        } catch {
            Self.logger.error(
                "Photograph reconciliation deferred: \(error, privacy: .public)"
            )
        }
    }
}

enum ForegroundSyncAccess {
    static func change(for phase: ScenePhase, protectedDataAvailable: Bool) -> Bool? {
        switch phase {
        case .active: protectedDataAvailable
        case .background: false
        // The app switcher and system sheets can become inactive without leaving the app.
        case .inactive: nil
        @unknown default: nil
        }
    }
}

extension View {
    func onReturnFromBackground(_ action: @escaping () -> Void) -> some View {
        modifier(ReturnFromBackground(action: action))
    }
}

private struct ReturnFromBackground: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @State private var wasBackgrounded = false
    let action: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: phase, initial: true) { _, phase in
            if phase == .background {
                wasBackgrounded = true
            } else if phase == .active, wasBackgrounded {
                wasBackgrounded = false
                action()
            }
        }
    }
}

private struct CloudObservationScope: Hashable {
    let account: UUID?
    let workspace: UUID?
    let active: Bool
}

private struct RootPreview: View {
    private let containerResult: Result<ModelContainer, Error>

    init() {
        containerResult = Result { try ModelContainerFactory.preview() }
    }

    var body: some View {
        switch containerResult {
        case .success(let container):
            RootView()
                .modelContainer(container)
                .environment(
                    PhotographLibrary(
                        container: container,
                        fileStore: PhotographFileStore(
                            rootURL: FileManager.default.temporaryDirectory.appending(
                                path: "FarrierFlow-Preview-Photographs",
                                directoryHint: .isDirectory
                            )
                        )
                    )
                )
                .environment(
                    SubscriptionAccessModel(
                        client: StaticSubscriptionClient(isPro: true)
                    )
                )
        case .failure:
            ModelContainerFailureView()
        }
    }
}

@MainActor
struct StaticSubscriptionClient: SubscriptionClient {
    let isPro: Bool

    func customerInfo() async throws -> SubscriptionCustomerSnapshot {
        .init(hasActiveProEntitlement: isPro)
    }

    func offerings() async throws -> [SubscriptionPlan] {
        [
            .init(id: "annual", productID: SubscriptionProduct.yearly, kind: .annual, displayName: "Annual", localizedPrice: "$119.99", price: Decimal(string: "119.99"), currencyCode: "USD", subscriptionPeriod: "year", introductoryTrial: .init(duration: 2, unit: .week)),
            .init(id: "monthly", productID: SubscriptionProduct.monthly, kind: .monthly, displayName: "Monthly", localizedPrice: "$14.99", price: Decimal(string: "14.99"), currencyCode: "USD", subscriptionPeriod: "month", introductoryTrial: .init(duration: 2, unit: .week)),
        ]
    }

    func purchase(planID: String) async throws -> SubscriptionPurchaseResult {
        .init(customer: .init(hasActiveProEntitlement: isPro), wasCancelled: false)
    }

    func restorePurchases() async throws -> SubscriptionCustomerSnapshot {
        .init(hasActiveProEntitlement: isPro)
    }

    func customerInfoUpdates() async -> AsyncStream<SubscriptionCustomerSnapshot> {
        AsyncStream { $0.finish() }
    }
}

#Preview("Root — Populated") {
    RootPreview()
}
