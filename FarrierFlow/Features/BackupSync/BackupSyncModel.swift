import AuthenticationServices
import Foundation
import Observation
import Supabase
import SwiftData
import SwiftUI

@MainActor
@Observable
final class BackupSyncModel {
    private(set) var session: CloudAccountSession?
    private(set) var runtime: BackupSyncRuntime?
    private(set) var deletion: CloudDeletionController?
    let deletionAvailable: Bool
    private(set) var businessActive = true
    private(set) var isForegroundSyncAllowed = true
    private(set) var authenticationObservationID = UUID()
    @ObservationIgnored var deletionPeerCleanup: (@MainActor (UUID) async -> Bool)?
    @ObservationIgnored var recoverPeerDeletion: (@MainActor () async -> Void)?
    @ObservationIgnored private var client: SupabaseClient?
    @ObservationIgnored private var factory: (@MainActor () throws -> BackupSyncComponents)?
    @ObservationIgnored private var preferences: UserDefaults?
    @ObservationIgnored private let journalStore: SyncJournalStore?
    @ObservationIgnored private var challenge: AppleSignInChallenge?
    @ObservationIgnored private var deletionPrompt = false
    @ObservationIgnored private var deletionPreparationID: UUID?
    @ObservationIgnored private var foregroundGeneration = UUID()
    private(set) var isRequestingApple = false
    private(set) var hasCheckedStoredSession = false
    var alert: FeatureAlert?

    var isAvailable: Bool { session != nil || factory != nil }
    var isBusy: Bool { isRequestingApple || session?.isBusy == true || deletion?.isBusy == true }
    var accountState: CloudAccountSessionState { session?.state ?? .localOnly }
    var protectionStatus: SyncProtectionStatus? { runtime?.status }
    var shouldOfferInvitation: Bool {
        guard hasCheckedStoredSession, isAvailable, !isBusy, accountState == .localOnly,
              deletion?.isFenced != true,
              let preferences else { return false }
        return !CloudAccountSession.prefersLocalOnly(in: preferences) &&
            !preferences.bool(forKey: "backupSync.invitationSeen")
    }

    init(session: CloudAccountSession? = nil, runtime: BackupSyncRuntime? = nil,
         client: SupabaseClient? = nil, preferences: UserDefaults? = nil,
         journalStore: SyncJournalStore? = nil, deletion: CloudDeletionController? = nil,
         deletionAvailable: Bool = false) {
        self.session = session
        self.runtime = runtime
        self.client = client
        self.preferences = preferences
        self.journalStore = journalStore
        self.deletion = deletion
        self.deletionAvailable = deletionAvailable
    }

    func prepareCloudDeletion() -> AppleSignInChallenge? {
        guard deletionAvailable, !isBusy, let deletion,
              let account = deletion.intent?.accountID ?? session?.accountID,
              accountState == .connected || deletion.intent?.phase == .sent || deletion.intent?.phase == .prepared,
              ensureComponents() else { return nil }
        do {
            let value = try deletion.prepare(accountID: account)
            challenge = value
            deletionPrompt = true
            isRequestingApple = true
            alert = nil
            return value
        } catch { cloudDeletionFailed(); return nil }
    }

    func beginCloudDeletion() async -> Bool {
        guard deletionAvailable, !isBusy, let deletion,
              let account = deletion.intent?.accountID ?? session?.accountID,
              accountState == .connected || deletion.intent != nil, ensureComponents() else { return false }
        isRequestingApple = true
        let preparationID = UUID()
        deletionPreparationID = preparationID
        defer {
            if deletionPreparationID == preparationID {
                deletionPreparationID = nil
                isRequestingApple = false
            }
        }
        do {
            try await deletion.prepareWorkspace(accountID: account)
            guard deletionPreparationID == preparationID else { return false }
            return true
        } catch {
            guard deletionPreparationID == preparationID else { return false }
            if session?.accountID == account, accountState == .connected, !deletion.isFenced {
                do { try runtime?.connect(accountID: account) }
                catch { cloudDeletionFailed(); return false }
            }
            if !(error is CancellationError) { cloudDeletionFailed() }
            return false
        }
    }

    func completeCloudDeletion(identityToken: Data, authorizationCode: Data) async {
        guard deletionPrompt, isRequestingApple, let deletion, let challenge,
              let intent = deletion.intent, let session else { cloudDeletionFailed(); return }
        deletionPrompt = false
        self.challenge = nil
        isRequestingApple = false
        do {
            try await session.authenticateForDeletion(identityToken: identityToken, challenge: challenge,
                expectedAccountID: intent.accountID)
        } catch {
            do { try deletion.cancelAuthorization() }
            catch { cloudDeletionFailed() }
            cloudDeletionFailed()
            return
        }
        await deletion.submit(identityToken: identityToken, authorizationCode: authorizationCode)
        await completeDeletionSessionCleanup()
    }

    func cancelCloudDeletion() async {
        deletionPrompt = false
        challenge = nil
        isRequestingApple = false
        do {
            try deletion?.cancelAuthorization()
            if deletion?.isFenced != true { await restore() }
        } catch { cloudDeletionFailed() }
    }

    func completeCloudDeletionWithoutApple() async {
        guard deletionAvailable, !isBusy, let deletion,
              let account = deletion.intent?.accountID ?? session?.accountID,
              accountState == .connected || deletion.intent != nil, ensureComponents() else { return }
        cancelAppleSignIn()
        do {
            _ = try deletion.prepare(accountID: account)
            await deletion.submitWithoutApple()
            await completeDeletionSessionCleanup()
        } catch { cloudDeletionFailed() }
    }

    func cloudDeletionFailed() {
        deletionPrompt = false
        challenge = nil
        isRequestingApple = false
        alert = FeatureAlert(title: BackupSyncCopy.deletionFailureTitle, message: BackupSyncCopy.deletionFailure)
    }

    func refreshCloudDeletion() async {
        guard !isRequestingApple else { return }
        await deletion?.resume()
        await completeDeletionSessionCleanup()
    }

    static func configured(container: ModelContainer, library: PhotographLibrary,
                           preferences: UserDefaults) -> BackupSyncModel {
        do {
            let config = try SupabaseConfiguration(infoDictionary: Bundle.main.infoDictionary ?? [:])
            let model = BackupSyncModel(preferences: preferences,
                journalStore: SyncJournalStore(container: container),
                deletionAvailable: config.cloudDeletionIsAvailable(infoDictionary: Bundle.main.infoDictionary ?? [:]))
            let confirmation = FunctionsClient(url: config.url.appending(path: "functions/v1"),
                headers: ["apikey": config.publishableKey])
            let deletionTransport = SupabaseCloudDeletionTransport(authenticated: { [weak model] in
                try await MainActor.run {
                    guard let client = model?.client else { throw AppleSignInServiceError.notSignedIn }
                    return client
                }
            }, confirmation: confirmation)
            model.deletion = CloudDeletionController(container: container, receipts: CloudDeletionReceiptStore(),
                transport: deletionTransport, stopped: { [weak model] in model?.runtime?.stop() })
            model.factory = { [weak model] in
                let deviceID = try SyncDeviceIdentity.loadOrCreate()
                let client = SupabaseClient(supabaseURL: config.url, supabaseKey: config.publishableKey,
                    options: .init(auth: .init(storage: SyncSessionKeychainStorage(),
                        autoRefreshToken: false, emitLocalSessionAsInitialSession: true)))
                let runtime = BackupSyncRuntime(container: container,
                    transport: SupabaseSyncTransport(client: client),
                    photoTransport: SupabasePhotoTransport(client: client), library: library, deviceID: deviceID)
                let session = CloudAccountSession(authentication: AppleSignInService(client: client),
                    preferences: preferences, connected: { [weak runtime, weak model] id in
                        guard model?.businessActive == true else { throw CancellationError() }
                        try runtime?.connect(accountID: id)
                    },
                    stopped: { [weak runtime] in runtime?.stop() })
                return BackupSyncComponents(session: session, runtime: runtime, client: client)
            }
            return model
        } catch {
            // An unavailable cloud configuration/Keychain cannot prevent use
            // of the existing local business store or subscription features.
            return BackupSyncModel()
        }
    }

    func setBusinessActive(_ active: Bool) {
        businessActive = active
        if !active { session?.suspendActivation(); runtime?.stop() }
    }

    func suspendForBackground() {
        isForegroundSyncAllowed = false
        foregroundGeneration = UUID()
        runtime?.suspendForBackground()
        session?.suspendRestoration()
    }

    func resumeFromBackground() async {
        let generation = foregroundGeneration
        await restore(keepingConnection: !isForegroundSyncAllowed)
        guard businessActive, !Task.isCancelled, foregroundGeneration == generation else { return }
        isForegroundSyncAllowed = true
        if deletion?.isFenced != true { runtime?.resumeFromBackground() }
    }

    func restore(keepingConnection: Bool = false) async {
        guard businessActive, !Task.isCancelled else { return }
        defer { hasCheckedStoredSession = true }
        guard !isRequestingApple else { return }
        await recoverPeerDeletion?()
        await deletion?.resume()
        await completeDeletionSessionCleanup()
        guard businessActive, !Task.isCancelled, deletion?.isFenced != true else { return }
        if let preferences, CloudAccountSession.prefersLocalOnly(in: preferences) { return }
        if let journalStore {
            do {
                // Keychain credentials can outlive an uninstall. Automatic
                // restore also needs consent or a binding in this app's data.
                let enabled = preferences.map { CloudAccountSession.hasEnabledBackup(in: $0) } ?? false
                if !enabled {
                    guard try journalStore.journal() != nil else { return }
                }
            } catch {
                alert = FeatureAlert(title: BackupSyncCopy.statusFailureTitle, message: BackupSyncCopy.statusFailure)
                return
            }
        }
        guard ensureComponents() else { return }
        await session?.restore(keepingConnection: keepingConnection)
    }

    func prepareAppleSignIn() -> AppleSignInChallenge? {
        guard isAvailable, !isBusy, deletion?.isFenced != true else { return nil }
        guard ensureComponents() else { return nil }
        alert = nil
        do {
            let value = try AppleSignInChallenge()
            challenge = value
            isRequestingApple = true
            return value
        } catch { nativeSignInFailed(); return nil }
    }

    func completeAppleSignIn(identityToken: Data) async {
        guard !deletionPrompt, let challenge, let session else { nativeSignInFailed(); return }
        self.challenge = nil
        isRequestingApple = false
        await session.signIn(identityToken: identityToken, challenge: challenge)
    }

    func cancelAppleSignIn() {
        let needsRevalidation = session?.needsCredentialRevalidation == true
        deletionPreparationID = nil
        deletion?.cancelWorkspacePreparation()
        challenge = nil
        isRequestingApple = false
        deletionPrompt = false
        if needsRevalidation {
            Task { [weak self] in await self?.restore() }
        }
    }

    func nativeSignInFailed() {
        cancelAppleSignIn()
        alert = FeatureAlert(title: LocalizedStringResource("backupSync.signInFailure.title", defaultValue: "Couldn’t Sign In"),
            message: LocalizedStringResource("backupSync.signInFailure.message", defaultValue: "Your records are still on this iPhone. Try signing in again when you have an internet connection."))
    }

    func signOut() async {
        cancelAppleSignIn()
        await session?.signOut()
        await runtime?.waitUntilIdle()
    }

    func clearDeletedAccountSession(_ accountID: UUID) async -> Bool {
        guard ensureComponents(), let session else { return false }
        let cleared = await session.clearStoredAccount(ifMatching: accountID, cachedAccountID: client?.auth.currentSession?.user.id)
        return cleared || (client != nil && session.state == .signedOutWithUnconfirmedRevocation && client?.auth.currentSession == nil)
    }

    func completeDeletionSessionCleanup() async {
        guard let deletion else { return }
        while let accountID = deletion.accountNeedingSessionCleanup {
            let own = await clearDeletedAccountSession(accountID)
            let peer = await deletionPeerCleanup?(accountID) ?? true
            guard own && peer else { deletionSessionCleanupFailed(); return }
            do { try deletion.finishSessionCleanup(accountID: accountID) }
            catch { deletionSessionCleanupFailed(); return }
        }
    }

    private func deletionSessionCleanupFailed() {
        guard deletion?.state == .complete else { cloudDeletionFailed(); return }
        alert = FeatureAlert(title: "Couldn’t Finish Account Cleanup",
            message: "Your cloud account was deleted. Try finishing account cleanup again.")
    }

    #if DEBUG
    @ObservationIgnored var sharingFixture: FarrierSharingAccess?
    @ObservationIgnored var sharingFixtureAllowsWrites = true
    #endif
    var sharingScope: SharingScope {
        SharingScope(state: accountState, accountID: session?.accountID, workspaceID: runtime?.workspaceID,
            isFenced: deletion?.isFenced == true || !businessActive,
            hasConflicts: (protectionStatus?.conflictCount ?? 0) > 0)
    }

    struct SharingScope: Equatable {
        let state: CloudAccountSessionState
        let accountID: UUID?
        let workspaceID: UUID?
        let isFenced: Bool
        let hasConflicts: Bool
    }

    var canCreateSharedRecords: Bool {
        #if DEBUG
        if sharingFixture != nil { return sharingFixtureAllowsWrites }
        #endif
        return isForegroundSyncAllowed && accountState == .connected && !sharingScope.isFenced && protectionStatus?.isActiveDataProtected == true
    }

    func sharingAccess(requireProtected: Bool = true) throws -> FarrierSharingAccess {
        #if DEBUG
        if let sharingFixture {
            guard !requireProtected || sharingFixtureAllowsWrites else { throw ClientSharingError.syncRequired }
            return sharingFixture
        }
        #endif
        guard businessActive, isForegroundSyncAllowed, accountState == .connected, deletion?.isFenced != true, let runtime, let client,
              session?.accountID == runtime.accountID else { throw ClientSharingError.syncRequired }
        let journal = try runtime.sharingJournal(requireProtected: requireProtected)
        let configuration = try SupabaseConfiguration(infoDictionary: Bundle.main.infoDictionary ?? [:])
        return FarrierSharingAccess(journal: journal, transport: SupabaseClientSharingTransport(client: client, configuration: configuration))
    }

    func appointmentWasSaved() {
        guard businessActive, accountState == .connected, deletion?.isFenced != true else { return }
        runtime?.requestSync()
    }

    func syncAppointmentsBeforeChangingMode() async -> Bool {
        guard businessActive, accountState == .connected, deletion?.isFenced != true,
              let runtime else { return true }
        return await runtime.syncPendingAppointments()
    }

    func continueLocally() async {
        cancelAppleSignIn()
        if let preferences { CloudAccountSession.chooseLocalOnly(in: preferences) }
        if session != nil { await signOut() }
    }

    func consumeInvitation() -> Bool {
        guard shouldOfferInvitation, let preferences else { return false }
        preferences.set(true, forKey: "backupSync.invitationSeen")
        return true
    }

    func retry() async {
        guard !isBusy else { return }
        if deletion?.isFenced == true { await refreshCloudDeletion(); return }
        if accountState == .connected { runtime?.requestSync() }
        else { await restore() }
    }

    func prepareInvoiceRecovery() async throws -> SyncInvoiceRecoveryModel {
        guard deletion?.isFenced != true, accountState == .connected, let runtime else {
            throw SyncJournalError.accountMismatch
        }
        return try await runtime.prepareRecovery(currentAccount: { [weak self] in
            guard self?.accountState == .connected, self?.deletion?.isFenced != true else { return nil }
            return self?.session?.accountID
        })
    }

    func connectionBecameAvailable() async {
        guard isForegroundSyncAllowed, !isRequestingApple else { return }
        if deletion?.isFenced == true { await refreshCloudDeletion(); return }
        if accountState == .connected { runtime?.requestSync() }
        else if accountState == .waitingForConnection { await restore() }
    }

    func sessionWasInvalidated() {
        cancelAppleSignIn()
        session?.sessionWasInvalidated()
    }

    func appleCredentialStateDidChange() async {
        // Confirm the credential state before discarding the saved session.
        // Failed verification pauses sync but leaves credentials available to retry.
        session?.requireCredentialRevalidation()
        await restore()
    }

    func observeAuthentication() async {
        guard let client else { return }
        for await (event, value) in client.auth.authStateChanges {
            guard !Task.isCancelled else { return }
            if event == .signedOut { sessionWasInvalidated() }
            else if let expected = session?.accountID, let value, expected != value.user.id {
                await signOut()
            }
        }
    }

    private func ensureComponents() -> Bool {
        if session != nil { return true }
        guard let factory else { return false }
        do {
            let components = try factory()
            session = components.session
            runtime = components.runtime
            client = components.client
            self.factory = nil
            authenticationObservationID = UUID()
            return true
        } catch {
            nativeSignInFailed()
            return false
        }
    }

    func observeWorkspace() async {
        guard isForegroundSyncAllowed, deletion?.isFenced != true, let client, let runtime, accountState == .connected,
              let account = session?.accountID, let workspace = runtime.workspaceID else { return }
        let channel = client.channel("ff-workspace:" + workspace.uuidString.lowercased()) { $0.isPrivate = true }
        let events = channel.broadcastStream(event: "changed")
        let statuses = channel.statusChange
        let rejoined = Task { [weak self] in
            for await status in statuses {
                guard !Task.isCancelled, let self,
                      self.session?.accountID == account, self.runtime?.workspaceID == workspace else { return }
                // Rejoining can miss broadcasts; fetch the authorized cursor
                // regardless of the payload or advertised revision.
                if status == .subscribed { self.runtime?.scheduleSync() }
            }
        }
        do {
            try await channel.subscribeWithError()
            for await event in events {
                try Task.checkCancellation()
                guard isForegroundSyncAllowed, session?.accountID == account, runtime.workspaceID == workspace else { break }
                let revision = event["payload"]?.objectValue?["revision"]?.intValue.map(Int64.init)
                runtime.scheduleSync(afterRevision: revision)
            }
        } catch {
            // Realtime is a hint, not durability. Foreground/reconnect/retry
            // still refetch the journal; never mark records protected here.
        }
        rejoined.cancel()
        await client.removeChannel(channel)
        await rejoined.value
    }
}

@MainActor
private struct BackupSyncComponents {
    let session: CloudAccountSession
    let runtime: BackupSyncRuntime
    let client: SupabaseClient
}

extension EnvironmentValues {
    @Entry var backupSync: BackupSyncModel? = nil
}
