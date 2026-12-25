import Foundation
import Observation
import Synchronization

nonisolated protocol CloudAccountAuthentication: Sendable {
    func currentAccountID() async throws -> UUID
    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async throws -> UUID
    func signOut() async throws
}

nonisolated enum CloudAccountSessionState: Equatable, Sendable {
    case localOnly, working, connected, waitingForConnection, needsMatchingAccount, failed
    case signedOutWithUnconfirmedRevocation
}

@MainActor
@Observable
final class CloudAccountSession {
    private let authentication: any CloudAccountAuthentication
    private let preferences: UserDefaults
    private let connected: @MainActor (UUID) throws -> Void
    private let stopped: @MainActor () -> Void
    private nonisolated let request = Mutex<Task<UUID, Error>?>(nil)
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var isSigningOut = false
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private(set) var needsCredentialRevalidation = false
    private let preferenceKey: String
    private static let localOnlyPreference = "backupSync.explicitlySignedOut"

    static func prefersLocalOnly(in preferences: UserDefaults) -> Bool {
        preferences.bool(forKey: localOnlyPreference)
    }

    static func hasEnabledBackup(in preferences: UserDefaults) -> Bool {
        (preferences.object(forKey: localOnlyPreference) as? Bool) == false
    }

    static func chooseLocalOnly(in preferences: UserDefaults) {
        preferences.set(true, forKey: localOnlyPreference)
    }

    private(set) var accountID: UUID?
    private(set) var state: CloudAccountSessionState = .localOnly
    var isBusy: Bool { state == .working }

    init(authentication: any CloudAccountAuthentication, preferences: UserDefaults,
         localOnlyPreference: String = "backupSync.explicitlySignedOut",
         connected: @escaping @MainActor (UUID) throws -> Void,
         stopped: @escaping @MainActor () -> Void) {
        self.authentication = authentication
        self.preferences = preferences
        self.preferenceKey = localOnlyPreference
        self.connected = connected
        self.stopped = stopped
    }

    func restore(keepingConnection: Bool = false) async {
        guard !isBusy, !isRestoring, !Task.isCancelled else { return }
        guard !preferences.bool(forKey: preferenceKey) else {
            needsCredentialRevalidation = false
            accountID = nil
            stopped()
            state = .localOnly
            return
        }
        needsCredentialRevalidation = false
        let retainedAccount = keepingConnection && state == .connected ? accountID : nil
        let generation: UUID
        if retainedAccount != nil {
            epoch = UUID()
            generation = epoch
        } else {
            generation = begin()
        }
        isRestoring = true
        defer { if epoch == generation { isRestoring = false } }
        let authentication = authentication
        let task = Task { try await authentication.currentAccountID() }
        request.withLock { $0 = task }
        await complete(task, generation: generation, retainedAccount: retainedAccount)
    }

    func suspendRestoration() {
        guard isRestoring else { return }
        isRestoring = false
        epoch = UUID()
        request.withLock { $0?.cancel(); $0 = nil }
        if state == .working { state = .localOnly }
    }

    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async {
        guard !isBusy, !isRestoring else { return }
        let generation = begin()
        let authentication = authentication
        let task = Task { try await authentication.signIn(identityToken: identityToken, challenge: challenge) }
        request.withLock { $0 = task }
        await complete(task, generation: generation)
    }

    func authenticateForDeletion(identityToken: Data, challenge: AppleSignInChallenge,
                                 expectedAccountID: UUID) async throws {
        guard !isBusy, !isRestoring else { throw CloudDeletionError.invalidPhase }
        let generation = begin()
        let authentication = authentication
        let task = Task { try await authentication.signIn(identityToken: identityToken, challenge: challenge) }
        request.withLock { $0 = task }
        defer {
            if epoch == generation {
                request.withLock { $0 = nil }
                accountID = nil
                state = .localOnly
            }
        }
        let id = try await task.value
        guard epoch == generation else { throw CancellationError() }
        try Task.checkCancellation()
        guard id == expectedAccountID else {
            await signOut()
            throw SyncJournalError.accountMismatch
        }
        // Only refresh credentials for the fenced deletion request. Never
        // activate sync or undo the user's local-only preference here.
    }

    func signOut() async {
        needsCredentialRevalidation = false
        isRestoring = false
        let pending = request.withLock { value in
            let old = value
            value = nil
            return old
        }
        epoch = UUID()
        let generation = epoch
        isSigningOut = true
        defer { if epoch == generation { isSigningOut = false } }
        accountID = nil
        stopped()
        preferences.set(true, forKey: preferenceKey)
        state = .working
        pending?.cancel()
        // Complete cleanup of an earlier exchange before clearing the session.
        // This also protects against authentication adapters ignoring cancellation.
        if let pending { _ = await pending.result }
        do {
            try await authentication.signOut()
            guard epoch == generation else { return }
            state = .localOnly
        } catch {
            guard epoch == generation else { return }
            state = .signedOutWithUnconfirmedRevocation
        }
    }

    func sessionWasInvalidated() {
        needsCredentialRevalidation = false
        isRestoring = false
        accountID = nil
        stopped()
        // SDK sign-out notifications do not replace the explicit operation's
        // final result, especially if network revocation cannot be confirmed.
        guard !isSigningOut else { return }
        epoch = UUID()
        request.withLock { $0?.cancel(); $0 = nil }
        preferences.set(true, forKey: preferenceKey)
        state = .localOnly
    }

    func clearStoredAccount(ifMatching deletedID: UUID, cachedAccountID: UUID? = nil) async -> Bool {
        guard !isBusy, !isSigningOut else { return false }
        let generation = epoch
        let storedID: UUID
        if let known = cachedAccountID ?? accountID { storedID = known }
        else {
            do { storedID = try await authentication.currentAccountID() }
            catch AppleSignInServiceError.notSignedIn { return epoch == generation }
            catch { return false }
        }
        guard epoch == generation else { return false }
        guard storedID == deletedID else {
            if accountID == deletedID { suspendActivation() }
            return true
        }
        await signOut()
        return state == .localOnly
    }

    func suspendActivation() {
        guard !isSigningOut else { stopped(); return }
        isRestoring = false
        epoch = UUID()
        request.withLock { $0?.cancel(); $0 = nil }
        needsCredentialRevalidation = false
        accountID = nil
        state = .localOnly
        stopped()
    }

    func requireCredentialRevalidation() {
        guard !isSigningOut else { return }
        needsCredentialRevalidation = true
        accountID = nil
        stopped()
    }

    private func begin() -> UUID {
        epoch = UUID()
        accountID = nil
        stopped()
        state = .working
        return epoch
    }

    private func complete(_ task: Task<UUID, Error>, generation: UUID, retainedAccount: UUID? = nil) async {
        defer {
            if epoch == generation { request.withLock { $0 = nil } }
        }
        do {
            var current = task
            while true {
                let id = try await current.value
                guard epoch == generation else { return }
                try Task.checkCancellation()
                if needsCredentialRevalidation {
                    // A change received during authentication makes that result stale.
                    // Consume before awaiting so another change schedules another check.
                    needsCredentialRevalidation = false
                    let authentication = authentication
                    current = Task { try await authentication.currentAccountID() }
                    request.withLock { $0 = current }
                    continue
                }
                if let retainedAccount, id != retainedAccount { throw SyncJournalError.accountMismatch }
                try connected(id)
                accountID = id
                preferences.set(false, forKey: preferenceKey)
                state = .connected
                return
            }
        } catch {
            guard epoch == generation else { return }
            accountID = nil
            stopped()
            if error is CancellationError || error as? AppleSignInServiceError == .notSignedIn { state = .localOnly }
            else if error as? SyncJournalError == .accountMismatch { state = .needsMatchingAccount }
            else if error is URLError { state = .waitingForConnection }
            else { state = .failed }
        }
    }

    deinit {
        request.withLock { $0?.cancel(); $0 = nil }
    }
}
