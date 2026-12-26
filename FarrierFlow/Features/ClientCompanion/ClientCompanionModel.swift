import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Supabase
import SwiftData

@MainActor @Observable
final class ClientCompanionModel {
    enum SummaryLoadState: Equatable { case loading, unavailable, failed }
    enum HistoryDirection { case current, earlier, moreRecent }

    private struct HistoryCursor {
        let before: String
        let visitID: UUID
    }

    private struct HistoryPosition {
        let horseID: String
        var cursors: [HistoryCursor] = []
    }

    private(set) var session: CloudAccountSession?
    private(set) var deletion: CloudDeletionController?
    private(set) var feed = SharedClientFeed.empty
    private(set) var histories: [String: SharedHistoryPage] = [:]
    private(set) var openSummaries: [String: SharedVisitSummary] = [:]
    private(set) var summaryLoadStates: [String: SummaryLoadState] = [:]
    private(set) var photos: [String: Data] = [:]
    private(set) var failedPhotoPaths: Set<String> = []
    private(set) var ready = false
    private(set) var isBusy = false
    private(set) var isSigningIn = false
    private(set) var isRefreshing = false
    private(set) var hasLoadedFeed = false
    private(set) var isRecoveringSharedRecords = false
    private(set) var refreshID = UUID()
    private(set) var navigationResetID = UUID()
    private(set) var message: String?
    private(set) var active = false
    private(set) var client: SupabaseClient?
    @ObservationIgnored var deletionPeerCleanup: (@MainActor (UUID) async -> Bool)?
    @ObservationIgnored var recoverPeerDeletion: (@MainActor () async -> Void)?
    @ObservationIgnored private var transport: (any ClientSharingTransport)?
    @ObservationIgnored private var configure: (@MainActor () throws -> Void)?
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var visibleRecord: ClientCompanionRoute?
    @ObservationIgnored private var detailEpoch = UUID()
    private var historyPosition: HistoryPosition?
    @ObservationIgnored private var challenge: AppleSignInChallenge?
    private nonisolated struct PhotoRequest: Sendable {
        let id: UUID
        let photo: SharedPhoto
        let task: Task<Data, Error>
    }
    @ObservationIgnored private var photoRequests: [String: PhotoRequest] = [:]
    private var historyRequests = Set<String>()
    @ObservationIgnored private var refreshRequested = false
    private let preferences: UserDefaults
    var isConnected: Bool { session?.state == .connected && session?.accountID != nil && deletion?.isFenced != true }
    var accountState: CloudAccountSessionState { session?.state ?? .localOnly }

    init(preferences: UserDefaults = .standard, transport: (any ClientSharingTransport)? = nil, authentication: (any CloudAccountAuthentication)? = nil, deletion: CloudDeletionController? = nil) {
        self.preferences = preferences
        self.transport = transport
        self.deletion = deletion
        if let authentication {
            session = CloudAccountSession(authentication: authentication, preferences: preferences,
                localOnlyPreference: "clientCompanion.explicitlySignedOut", connected: { [weak self] _ in try self?.deletion?.resetClientCompletion() }, stopped: { [weak self] in self?.clear() })
        }
    }
    static func configured(container: ModelContainer, preferences: UserDefaults) -> ClientCompanionModel {
        let model = ClientCompanionModel(preferences: preferences)
        do {
            let info = Bundle.main.infoDictionary ?? [:]
            let config = try SupabaseConfiguration(infoDictionary: info)
            guard config.cloudDeletionIsAvailable(infoDictionary: info) else { throw ClientSharingError.unavailable }
            let confirmation = FunctionsClient(url: config.url.appending(path: "functions/v1"), headers: ["apikey": config.publishableKey])
            let deletionTransport = SupabaseCloudDeletionTransport(authenticated: { [weak model] in
                try await MainActor.run {
                    guard let client = model?.client else { throw AppleSignInServiceError.notSignedIn }
                    return client
                }
            }, confirmation: confirmation)
            model.deletion = CloudDeletionController(container: container,
                receipts: CloudDeletionReceiptStore(storage: SyncSessionKeychainStorage(service: "com.farrierflow.yusufcan.FarrierFlow.client-deletion")),
                transport: deletionTransport, usesBusinessJournal: false, stopped: { [weak model] in model?.clear() })
            model.configure = { [weak model] in
                guard let model else { return }
                let settings = URLSessionConfiguration.ephemeral
                settings.urlCache = nil
                settings.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                let client = SupabaseClient(supabaseURL: config.url, supabaseKey: config.publishableKey,
                    options: .init(auth: .init(storage: SyncSessionKeychainStorage(service: "com.farrierflow.yusufcan.FarrierFlow.client-session"),
                        storageKey: "client-session-v1", autoRefreshToken: false, emitLocalSessionAsInitialSession: true),
                        global: .init(session: URLSession(configuration: settings))))
                model.client = client
                model.transport = SupabaseClientSharingTransport(client: client, configuration: config)
                model.session = CloudAccountSession(authentication: AppleSignInService(client: client), preferences: preferences,
                    localOnlyPreference: "clientCompanion.explicitlySignedOut", connected: { [weak model] _ in try model?.deletion?.resetClientCompletion() },
                    stopped: { [weak model] in model?.clear() })
            }
        } catch {
            // Missing configuration remains unavailable; it never opens a different project or session namespace.
            model.configure = nil
        }
        return model
    }
    private func ensureConfigured() throws {
        if transport == nil {
            guard let configure else { throw ClientSharingError.unavailable }
            try configure()
            self.configure = nil
        }
    }
    func activate() { active = true }
    func foreground() async {
        guard active, !isSigningIn else { return }
        do {
            try ensureConfigured()
            await recoverPeerDeletion?()
            await recoverDeletion()
            guard active, !isSigningIn, deletion?.isFenced != true else { return }
            // Existing accounts remain manageable even if the capability probe is unavailable.
            await session?.restore()
            guard active, !isSigningIn else { return }
            await checkAvailability()
            if isConnected { await refresh() }
        } catch { message = String(localized: "Client sharing is unavailable. Try again later.") }
    }
    func checkAvailability() async {
        let generation = epoch
        do {
            try ensureConfigured()
            let capability = try await transport?.capabilities()
            guard epoch == generation, active else { return }
            ready = capability?.isSupported == true
            message = ready ? nil : String(localized: "Client sharing is unavailable. Try again later.")
        } catch {
            guard epoch == generation, active else { return }
            ready = false
            message = String(localized: "Client sharing is unavailable. Try again later.")
        }
    }
    func prepareAppleSignIn() -> AppleSignInChallenge? {
        guard ready, !isSigningIn, !isBusy, session?.isBusy == false, deletion?.isFenced != true else { return nil }
        do {
            let value = try AppleSignInChallenge()
            challenge = value
            isSigningIn = true
            return value
        }
        catch { signInFailed(); return nil }
    }
    func completeAppleSignIn(_ token: Data) async {
        guard let challenge else { return }
        self.challenge = nil
        defer { isSigningIn = false }
        message = nil
        await session?.signIn(identityToken: token, challenge: challenge)
        if isConnected { await refresh() }
        else { signInFailed() }
    }
    func signInFailed() {
        cancelAppleSignIn()
        message = String(localized: "Couldn’t sign in. Try again.")
    }
    func cancelAppleSignIn() {
        challenge = nil
        isSigningIn = false
    }
    func suspend() { active = false; clear() }
    func clear() {
        isRecoveringSharedRecords = false
        visibleRecord = nil
        historyPosition = nil
        clearSharedRecords()
        navigationResetID = UUID()
    }

    private func clearSharedRecords() {
        epoch = UUID()
        feed = .empty
        hasLoadedFeed = false
        histories = [:]
        openSummaries = [:]
        summaryLoadStates = [:]
        clearPhotos()
        historyRequests = []
        refreshRequested = false
        isRefreshing = false
        refreshID = UUID()
    }

    func showRecord(_ route: ClientCompanionRoute?) async {
        guard !Task.isCancelled else { return }
        let record: ClientCompanionRoute? = switch route {
        case .photo(let identity): .visit(identity.summary)
        default: route
        }
        if visibleRecord != record {
            if case .horse(let identity) = record, historyPosition?.horseID != identity.key {
                historyPosition = HistoryPosition(horseID: identity.key)
            }
            visibleRecord = record
            detailEpoch = UUID()
            histories = [:]
            openSummaries = [:]
            summaryLoadStates = [:]
            clearPhotos()
            historyRequests = []
            if isRefreshing { refreshRequested = true }
        }
        if refreshRequested, !isRefreshing, historyRequests.isEmpty {
            await refresh()
        }
        guard !Task.isCancelled, visibleRecord == record else { return }
        switch record {
        case .horse(let identity):
            if let horse = feed.horses.first(where: { $0.id == identity.key }) { await loadHistory(horse) }
        case .visit(let identity):
            await loadSummary(identity)
        default: break
        }
    }
    func refresh() async {
        guard active, isConnected, !Task.isCancelled, let transport else { return }
        if isRefreshing || !historyRequests.isEmpty {
            refreshRequested = true
            return
        }
        let generation = epoch
        isRefreshing = true
        defer { if epoch == generation { isRefreshing = false } }
        repeat {
            refreshRequested = false
            await refreshFeed(using: transport, generation: generation)
        } while refreshRequested && epoch == generation && active && isConnected && !Task.isCancelled
    }

    private func refreshFeed(using transport: any ClientSharingTransport, generation: UUID) async {
        let account = session?.accountID
        do {
            let result = try await transport.feed()
            try result.validate()
            let detail = detailEpoch
            let previousPhotos = photoManifests(feed: feed, histories: histories, summaries: openSummaries)
            var refreshedHistories: [String: SharedHistoryPage] = [:]
            var refreshedSummaries: [String: SharedVisitSummary] = [:]
            var refreshedStates: [String: SummaryLoadState] = [:]
            var detailMessage: String?
            switch visibleRecord {
            case .horse(let identity):
                if let horse = result.horses.first(where: { $0.id == identity.key }) {
                    do {
                        let cursor = historyPosition(for: horse).cursors.last
                        refreshedHistories[horse.id] = try await readHistory(horse, using: transport, after: cursor)
                    } catch {
                        detailMessage = String(localized: "Couldn’t load shared history. Try again.")
                    }
                }
            case .visit(let identity):
                if result.connections.contains(where: { $0.id == identity.connectionID }) {
                    do {
                        let summary = try await readSummary(identity, using: transport)
                        refreshedSummaries[identity.key] = summary
                        if summary == nil { refreshedStates[identity.key] = .unavailable }
                    } catch {
                        refreshedStates[identity.key] = .failed
                    }
                } else {
                    refreshedStates[identity.key] = .unavailable
                }
            default: break
            }
            try Task.checkCancellation()
            guard epoch == generation, active, isConnected, account == session?.accountID else { return }
            // A refresh that finishes after navigation can update the feed, but cannot
            // restore private records from the previously visible screen.
            if detail != detailEpoch {
                refreshedHistories = [:]
                refreshedSummaries = [:]
                refreshedStates = [:]
                detailMessage = nil
            }
            let authorized: [String: SharedPhoto]
            if case .visit = visibleRecord {
                authorized = photoManifests(feed: .empty, histories: [:], summaries: refreshedSummaries)
            } else {
                authorized = photoManifests(feed: result, histories: refreshedHistories, summaries: refreshedSummaries)
            }
            photos = photos.filter { authorized[$0.key] != nil && authorized[$0.key] == previousPhotos[$0.key] }
            failedPhotoPaths = failedPhotoPaths.filter { authorized[$0] != nil && authorized[$0] == previousPhotos[$0] }
            for (path, request) in photoRequests where authorized[path] != request.photo {
                request.task.cancel(); photoRequests[path] = nil
            }
            feed = result; histories = refreshedHistories; openSummaries = refreshedSummaries
            summaryLoadStates = refreshedStates
            hasLoadedFeed = true
            isRecoveringSharedRecords = false
            refreshID = UUID()
            message = detailMessage
        } catch {
            guard epoch == generation, active, isConnected, account == session?.accountID, !Task.isCancelled else { return }
            if Self.isTransientConnectionFailure(error) {
                // Keep navigation identities only. Require a fresh feed before opening any record again.
                isRecoveringSharedRecords = true
                clearSharedRecords()
            } else {
                clear()
            }
            message = String(localized: "Couldn’t refresh shared records. Reconnect and try again.")
        }
    }

    private static func isTransientConnectionFailure(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut,
             .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost:
            return true
        default:
            return false
        }
    }

    private func photoManifests(feed: SharedClientFeed, histories: [String: SharedHistoryPage],
                                summaries: [String: SharedVisitSummary]) -> [String: SharedPhoto] {
        (feed.summaries + histories.values.flatMap(\.summaries) + Array(summaries.values))
            .flatMap(\.horses).flatMap(\.photos).reduce(into: [:]) { $0[$1.path] = $1 }
    }
    func join(_ code: String) async -> Bool {
        guard !isBusy, active, isConnected, let transport else { return false }
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ClientInvitation.isValid(code) else { message = String(localized: "Check your invitation code and try again."); return false }
        let generation = epoch
        isBusy = true
        defer { isBusy = false }
        do {
            try await transport.claim(code)
            guard epoch == generation, active else { return false }
            await refresh()
            return true
        } catch {
            guard epoch == generation else { return false }
            message = error as? ClientSharingError == .rateLimited ? String(localized: "Too many attempts. Try again in ten minutes.") :
                String(localized: "This invitation is invalid, expired or already used. Ask your farrier for a new one.")
            return false
        }
    }
    func leave(_ connection: UUID) async {
        guard !isBusy, let transport else { return }
        isBusy = true
        clear()
        defer { isBusy = false }
        do {
            try await transport.leave(connection)
            if active, !Task.isCancelled { ActionCompletionFeedback.play() }
            await refresh()
        } catch {
            message = String(localized: "Couldn’t remove this connection. Try again.")
        }
    }
    func hasMoreRecentHistory(for horse: SharedHorse) -> Bool {
        !historyPosition(for: horse).cursors.isEmpty
    }

    func isLoadingHistory(for horse: SharedHorse) -> Bool {
        historyRequests.contains(horse.id)
    }

    func loadHistory(_ horse: SharedHorse, direction: HistoryDirection = .current) async {
        let identity = SharedHorseIdentity(connectionID: horse.connectionID, horseID: horse.horseID)
        guard active, isConnected, !isRefreshing, let transport, feed.horses.contains(where: { $0.id == horse.id }),
              visibleRecord == nil || visibleRecord == .horse(identity),
              !historyRequests.contains(horse.id) else { return }
        var position = historyPosition(for: horse)
        switch direction {
        case .current:
            guard histories[horse.id] == nil else { return }
        case .earlier:
            guard let page = histories[horse.id], page.hasMore, let before = page.nextBefore,
                  let visitID = page.nextBeforeVisitID else { return }
            position.cursors.append(HistoryCursor(before: before, visitID: visitID))
        case .moreRecent:
            guard position.cursors.popLast() != nil else { return }
        }
        let generation = epoch, refresh = refreshID, detail = detailEpoch
        historyRequests.insert(horse.id)
        defer {
            if epoch == generation, refreshID == refresh, detail == detailEpoch {
                historyRequests.remove(horse.id)
                if refreshRequested, historyRequests.isEmpty {
                    Task {
                        guard epoch == generation, refreshRequested else { return }
                        await self.refresh()
                    }
                }
            }
        }
        do {
            let page = try await readHistory(horse, using: transport, after: position.cursors.last)
            try Task.checkCancellation()
            guard epoch == generation, refreshID == refresh, detail == detailEpoch, active else { return }
            historyPosition = position
            histories[horse.id] = page
            message = nil
        } catch {
            guard epoch == generation, refreshID == refresh, detail == detailEpoch, !Task.isCancelled else { return }
            message = String(localized: "Couldn’t load shared history. Try again.")
        }
    }

    private func historyPosition(for horse: SharedHorse) -> HistoryPosition {
        if let historyPosition, historyPosition.horseID == horse.id { return historyPosition }
        return HistoryPosition(horseID: horse.id)
    }

    private func readHistory(_ horse: SharedHorse, using transport: any ClientSharingTransport,
                             after cursor: HistoryCursor?) async throws -> SharedHistoryPage {
        try Task.checkCancellation()
        let page = try await transport.history(horse, before: cursor?.before, visit: cursor?.visitID)
        guard page.summaries.count <= 20,
              !page.hasMore || (!page.summaries.isEmpty && page.nextBefore != nil && page.nextBeforeVisitID != nil) else {
            throw ClientSharingError.invalidResponse
        }
        var seen = Set<String>()
        for summary in page.summaries {
            try summary.validate()
            guard summary.connectionID == horse.connectionID,
                  summary.horses.contains(where: { $0.horseID == horse.horseID }),
                  seen.insert(summary.id).inserted else { throw ClientSharingError.invalidResponse }
        }
        return page
    }

    func loadSummary(_ identity: SharedVisitIdentity, force: Bool = false) async {
        guard active, isConnected, hasLoadedFeed, !isRefreshing, let transport,
              visibleRecord == nil || visibleRecord == .visit(identity) else { return }
        guard feed.connections.contains(where: { $0.id == identity.connectionID }) else {
            summaryLoadStates[identity.key] = .unavailable
            return
        }
        let key = identity.key
        guard summaryLoadStates[key] != .loading,
              force || (openSummaries[key] == nil && summaryLoadStates[key] == nil) else { return }
        let generation = epoch, refresh = refreshID, detail = detailEpoch
        summaryLoadStates[key] = .loading
        do {
            let result = try await readSummary(identity, using: transport)
            try Task.checkCancellation()
            guard epoch == generation, refreshID == refresh, detail == detailEpoch, active else { return }
            if visibleRecord == .visit(identity), openSummaries[key] != result { clearPhotos() }
            openSummaries[key] = result
            summaryLoadStates[key] = result == nil ? .unavailable : nil
        } catch {
            guard epoch == generation, refreshID == refresh, detail == detailEpoch else { return }
            if Task.isCancelled {
                summaryLoadStates[key] = nil
                return
            }
            if visibleRecord == .visit(identity) { clearPhotos() }
            openSummaries[key] = nil
            summaryLoadStates[key] = .failed
        }
    }

    private func readSummary(_ identity: SharedVisitIdentity, using transport: any ClientSharingTransport) async throws -> SharedVisitSummary? {
        guard let result = try await transport.summary(identity) else { return nil }
        try result.validate()
        guard result.id == identity.key else { throw ClientSharingError.invalidResponse }
        return result
    }
    func loadPhoto(_ photo: SharedPhoto, retry: Bool = false) async {
        guard active, isConnected, hasLoadedFeed, !Task.isCancelled, photoRequests[photo.path] == nil,
              hasPhoto(photo), let transport else { return }
        if retry {
            failedPhotoPaths.remove(photo.path)
            photos[photo.path] = nil
        } else {
            guard photos[photo.path] == nil, !failedPhotoPaths.contains(photo.path) else { return }
        }
        let generation = epoch, detail = detailEpoch, requestID = UUID()
        // The visit owns the request so a thumbnail can hand it off to the full photo.
        let work = Task { try await transport.photo(photo) }
        photoRequests[photo.path] = .init(id: requestID, photo: photo, task: work)
        defer { if photoRequests[photo.path]?.id == requestID { photoRequests[photo.path] = nil } }
        do {
            let data = try await work.value
            try photo.validate(data)
            guard epoch == generation, detail == detailEpoch, photoRequests[photo.path]?.id == requestID,
                  active, isConnected, hasPhoto(photo) else { return }
            if photos.values.reduce(0, { $0 + $1.count }) + data.count > 32_000_000 { photos = [:] }
            photos[photo.path] = data
        } catch {
            guard epoch == generation, detail == detailEpoch, photoRequests[photo.path]?.id == requestID,
                  active, isConnected, hasPhoto(photo) else { return }
            failedPhotoPaths.insert(photo.path)
        }
    }
    private func clearPhotos() {
        photos = [:]
        failedPhotoPaths = []
        for request in photoRequests.values { request.task.cancel() }
        photoRequests = [:]
    }

    private func hasPhoto(_ photo: SharedPhoto) -> Bool {
        if case .visit(let identity) = visibleRecord {
            return openSummaries[identity.key]?.horses.contains { $0.photos.contains(photo) } == true
        }
        return (feed.summaries + histories.values.flatMap(\.summaries) + Array(openSummaries.values))
            .contains { $0.horses.contains { $0.photos.contains(photo) } }
    }
    func cancelPreparedDeletion() async {
        do {
            try deletion?.cancelPrepared()
            guard active else { return }
            await foreground()
        } catch { message = String(localized: "Couldn’t cancel deletion. Check Account and try again.") }
    }
    func clearDeletedAccountSession(_ accountID: UUID) async -> Bool {
        do { try ensureConfigured() } catch { return false }
        guard let session else { return false }
        let cleared = await session.clearStoredAccount(ifMatching: accountID, cachedAccountID: client?.auth.currentSession?.user.id)
        return cleared || (client != nil && session.state == .signedOutWithUnconfirmedRevocation && client?.auth.currentSession == nil)
    }
    func completeDeletionSessionCleanup() async -> Bool {
        guard let deletion else { return true }
        while let accountID = deletion.accountNeedingSessionCleanup {
            let own = await clearDeletedAccountSession(accountID)
            let peer = await deletionPeerCleanup?(accountID) ?? true
            guard own && peer else {
                message = String(localized: "Your cloud request is saved. Local account cleanup needs another check. Retry from Account.")
                return false
            }
            do { try deletion.finishSessionCleanup(accountID: accountID) }
            catch {
                message = String(localized: "Local account cleanup could not be confirmed. Retry from Account.")
                return false
            }
        }
        return true
    }
    func recoverDeletion() async {
        await deletion?.resume()
        _ = await completeDeletionSessionCleanup()
    }
    func signOut() async { cancelAppleSignIn(); clear(); await session?.signOut() }
    func observeAuthentication() async {
        guard let client else { return }
        for await (event, value) in client.auth.authStateChanges {
            guard !Task.isCancelled else { return }
            if event == .signedOut || (value != nil && session?.accountID != nil && value?.user.id != session?.accountID) {
                session?.sessionWasInvalidated()
            }
        }
    }
    func revalidateAppleCredential() async {
        clear()
        session?.requireCredentialRevalidation()
        if active { await foreground() }
    }
}
