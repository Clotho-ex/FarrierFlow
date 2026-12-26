//
//  FarrierFlowApp.swift
//  FarrierFlow
//
//  Created by Yusufcan Var on 26.07.2026.
//

import Foundation
import Observation
import SwiftData
import SwiftUI
import UIKit

@main
struct FarrierFlowApp: App {
    private let dependenciesResult: Result<WorkspaceLaunch, Error>
    private let uiTestDynamicTypeSize: DynamicTypeSize?
    private let uiTestColorScheme: ColorScheme?
    private let uiTestReferenceDate: Date?

    init() {
        if #unavailable(iOS 26) {
            // Older UIKit-backed alerts do not inherit SwiftUI’s tint.
            UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = .label
        }
        #if DEBUG
        let uiTestConfiguration = UITestLaunchConfiguration()
        uiTestDynamicTypeSize = uiTestConfiguration.dynamicTypeSize
        uiTestColorScheme = uiTestConfiguration.colorScheme
        uiTestReferenceDate = uiTestConfiguration.referenceDate
        #else
        uiTestDynamicTypeSize = nil
        uiTestColorScheme = nil
        uiTestReferenceDate = nil
        #endif
        dependenciesResult = Result {
            #if DEBUG
            switch uiTestConfiguration.launchMode {
            case .isolated:
                guard let storeURL = uiTestConfiguration.storeURL,
                      let onboardingDefaults = uiTestConfiguration.onboardingDefaults else {
                    throw ScreenshotLaunchError.invalidConfiguration
                }
                try FileManager.default.createDirectory(
                    at: storeURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let testDirectory = storeURL.deletingPathExtension()
                let manager = try BusinessWorkspaceManager(
                    directory: testDirectory.appending(path: "Businesses", directoryHint: .isDirectory),
                    originalStoreURL: storeURL,
                    originalPhotos: PhotographFileStore(applicationSupportURL: testDirectory),
                    originalPreferences: onboardingDefaults
                ) {
                    let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
                    try uiTestConfiguration.prepare(container)
                    return container
                }
                let workspace = manager.active
                let container = workspace.container
                let backup = workspace.isOriginal
                    ? try BackupSyncUITestFixtures.make(container: container, preferences: workspace.preferences)
                    : BackupSyncUITestFixtures.makeSeparateBusiness(preferences: workspace.preferences)
                let dependencies = AppDependencies(
                    container: container,
                    analyticsClient: NoOpAnalyticsClient(),
                    photographLibrary: PhotographLibrary(
                        container: container,
                        fileStore: workspace.photoStore,
                        saving: { context in
                            if uiTestConfiguration.forcesDeletionSaveFailure {
                                throw PhotographLibraryError.persistenceFailed
                            }
                            try DomainGraphValidator.save(context)
                        }
                    ),
                    subscriptionAccessModel: SubscriptionAccessModel(
                        client: UITestSubscriptionClient(configuration: uiTestConfiguration)
                    ),
                    onboardingDefaults: workspace.preferences,
                    cloudEnabled: false,
                    backupSyncOverride: backup
                )
                return WorkspaceLaunch(manager: manager, initialDependencies: dependencies)
            case .invalidScreenshot:
                throw ScreenshotLaunchError.invalidConfiguration
            case .production:
                break
            }
            #endif
            let applicationSupportURL = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let manager = try BusinessWorkspaceManager(
                directory: applicationSupportURL.appending(path: "Businesses", directoryHint: .isDirectory),
                originalStoreURL: ModelContainerFactory.productionStoreURL,
                originalPhotos: PhotographFileStore(applicationSupportURL: applicationSupportURL),
                originalPreferences: .standard,
                openOriginal: ModelContainerFactory.production
            )
            let workspace = manager.active
            let dependencies = AppDependencies(
                container: workspace.container,
                analyticsClient: AnalyticsClientComposition.make(),
                photographLibrary: PhotographLibrary(
                    container: workspace.container,
                    fileStore: workspace.photoStore
                ),
                subscriptionAccessModel: SubscriptionAccessModel(
                    client: RevenueCatSubscriptionClientComposition.make()
                ),
                onboardingDefaults: workspace.preferences
            )
            return WorkspaceLaunch(manager: manager, initialDependencies: dependencies)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch dependenciesResult {
                case .success(let launch):
                    let dependencies = launch.dependencies
                    RootView(onboardingDefaults: dependencies.onboardingDefaults)
                        .modelContainer(dependencies.container)
                        .environment(\.analyticsClient, dependencies.analyticsClient)
                        .environment(dependencies.photographLibrary)
                        .uiTestDynamicTypeSize(uiTestDynamicTypeSize)
                        .uiTestColorScheme(uiTestColorScheme)
                        .uiTestAppClock(referenceDate: uiTestReferenceDate)
                        .environment(dependencies.subscriptionAccessModel)
                        .environment(\.backupSync, dependencies.backupSyncModel)
                        .environment(\.businessWorkspace, launch.manager)
                        .environment(\.appExperience, dependencies.experience)
                        .environment(\.clientCompanion, dependencies.clientCompanion)
                        .uiTestContactActionCapture()
                        .id(ObjectIdentifier(dependencies.container))
                        .onChange(of: launch.manager.active.id) { _, _ in
                            launch.activateWorkspace()
                        }
                case .failure:
                    ModelContainerFailureView()
                }
            }
            .fontDesign(.rounded)
            .foregroundStyle(ColorTokens.textPrimary)
            .tint(ColorTokens.brandActionText)
            .farrierFlowScreenBackground()
        }
    }
}

@MainActor
@Observable
private final class WorkspaceLaunch {
    let manager: BusinessWorkspaceManager
    private(set) var dependencies: AppDependencies

    init(manager: BusinessWorkspaceManager, initialDependencies: AppDependencies) {
        self.manager = manager
        dependencies = initialDependencies
    }

    func activateWorkspace() {
        let workspace = manager.active
        guard dependencies.container !== workspace.container else { return }
        let cloudEnabled = dependencies.cloudEnabled
        var backupOverride: BackupSyncModel?
        #if DEBUG
        if !cloudEnabled {
            backupOverride = BackupSyncUITestFixtures.makeSeparateBusiness(preferences: workspace.preferences)
        }
        #endif
        dependencies = AppDependencies(container: workspace.container, analyticsClient: dependencies.analyticsClient,
            photographLibrary: PhotographLibrary(container: workspace.container, fileStore: workspace.photoStore),
            subscriptionAccessModel: dependencies.subscriptionAccessModel, onboardingDefaults: workspace.preferences,
            cloudEnabled: cloudEnabled, backupSyncOverride: backupOverride)
    }
}

private extension View {
    @ViewBuilder
    func uiTestDynamicTypeSize(_ size: DynamicTypeSize?) -> some View {
        if let size {
            environment(\.dynamicTypeSize, size)
        } else {
            self
        }
    }

    @ViewBuilder
    func uiTestColorScheme(_ colorScheme: ColorScheme?) -> some View {
        if let colorScheme {
            preferredColorScheme(colorScheme)
        } else {
            self
        }
    }

    @ViewBuilder
    func uiTestAppClock(referenceDate: Date?) -> some View {
        if let referenceDate {
            environment(\.appClock, .fixed(referenceDate))
        } else {
            self
        }
    }
}

#if DEBUG
private enum ScreenshotLaunchError: Error {
    case invalidConfiguration
}
#endif

@MainActor
private struct AppDependencies {
    let container: ModelContainer
    let analyticsClient: any AnalyticsClient
    let photographLibrary: PhotographLibrary
    let subscriptionAccessModel: SubscriptionAccessModel
    let onboardingDefaults: UserDefaults
    let backupSyncModel: BackupSyncModel
    let experience: AppExperienceModel
    let clientCompanion: ClientCompanionModel
    let cloudEnabled: Bool

    init(container: ModelContainer, analyticsClient: any AnalyticsClient,
         photographLibrary: PhotographLibrary, subscriptionAccessModel: SubscriptionAccessModel,
         onboardingDefaults: UserDefaults, cloudEnabled: Bool = true,
         backupSyncOverride: BackupSyncModel? = nil) {
        self.container = container
        self.analyticsClient = analyticsClient
        self.photographLibrary = photographLibrary
        self.subscriptionAccessModel = subscriptionAccessModel
        self.onboardingDefaults = onboardingDefaults
        self.cloudEnabled = cloudEnabled
        #if DEBUG
        if !cloudEnabled, ProcessInfo.processInfo.environment["FARRIERFLOW_CLIENT_FIXTURE"] == nil {
            onboardingDefaults.set(AppExperience.farrier.rawValue, forKey: "app.experience")
        }
        #endif
        #if DEBUG
        let clientFixture: ClientCompanionModel?
        do { clientFixture = cloudEnabled ? nil : try ClientCompanionUITestFixtures.make(container: container, preferences: onboardingDefaults) }
        catch {
            clientFixture = nil
            assertionFailure("Could not prepare isolated client UI fixture")
        }
        #else
        let clientFixture: ClientCompanionModel? = nil
        #endif
        experience = AppExperienceModel(preferences: onboardingDefaults)
        clientCompanion = clientFixture ?? (cloudEnabled ? .configured(container: container, preferences: onboardingDefaults) : ClientCompanionModel(preferences: onboardingDefaults))
        backupSyncModel = backupSyncOverride ?? (cloudEnabled ? BackupSyncModel.configured(container: container,
            library: photographLibrary, preferences: onboardingDefaults) : BackupSyncModel())
        if cloudEnabled {
            let backup = backupSyncModel, companion = clientCompanion
            backup.deletionPeerCleanup = { [weak companion] id in await companion?.clearDeletedAccountSession(id) ?? false }
            companion.deletionPeerCleanup = { [weak backup] id in await backup?.clearDeletedAccountSession(id) ?? false }
            backup.recoverPeerDeletion = { [weak companion] in await companion?.recoverDeletion() }
            companion.recoverPeerDeletion = { [weak backup] in await backup?.refreshCloudDeletion() }
        }
        #if DEBUG
        if !cloudEnabled {
            backupSyncModel.sharingFixtureAllowsWrites = ClientCompanionUITestFixtures.farrierAllowsSharingWrites
            do { backupSyncModel.sharingFixture = try ClientCompanionUITestFixtures.farrierAccess(container: container) }
            catch { assertionFailure("Could not prepare isolated farrier sharing fixture") }
        }
        #endif
    }
}
