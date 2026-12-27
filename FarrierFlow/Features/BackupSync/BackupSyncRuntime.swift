import Foundation
import Observation
import OSLog
import Supabase
import SwiftData
import Synchronization

nonisolated enum BackupSyncRunState: Equatable, Sendable {
    case localOnly, pending, syncingRecords, syncingPhotos, upToDate
    case waitingForConnection, waitingForSavedChanges, needsReview, missingPhotos, updateRequired
    case failed(BackupSyncFailure)

    var failure: BackupSyncFailure? {
        if case .failed(let reason) = self { return reason }
        return nil
    }
}

nonisolated enum BackupSyncFailure: Equatable, Sendable {
    case accountAccess, differentAccount, cloudResponse, cloudRejected, cloudUnavailable
    case recordValidation, unreadableData, localStatus, deviceLocked, storageFull, timedOut, secureConnection
    case records, photos, invoicing
}

@MainActor
@Observable
final class BackupSyncRuntime {
    private static let logger = Logger(subsystem: "com.farrierflow.yusufcan.FarrierFlow", category: "BackupSync")
    private let container: ModelContainer
    private let deviceID: UUID
    private let store: SyncJournalStore
    private let transport: any SyncTransport
    private let coordinator: SyncCoordinator
    private let photographs: SyncPhotographTransfer
    private let automaticSyncDelay: Duration
    private nonisolated let tasks = Mutex<[UUID: Task<Void, Never>]>([:])
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var runningID: UUID?
    @ObservationIgnored private var scheduledID: UUID?
    @ObservationIgnored private var scheduledRevision: Int64?
    @ObservationIgnored private var lastPulledRevision: Int64?
    @ObservationIgnored private var requested = false
    @ObservationIgnored private var reviewing = false
    @ObservationIgnored private var suspendedInBackground = false
    @ObservationIgnored private var lastGraph: [SyncRecord] = []

    private(set) var accountID: UUID?
    private(set) var workspaceID: UUID?
    private(set) var state: BackupSyncRunState = .localOnly
    private(set) var status: SyncProtectionStatus?
    private(set) var recordsVersion = UUID()
    private(set) var photographsVersion = UUID()
    private(set) var restoredBusinessVersion: UUID?
    private(set) var invoicingDeviceID: UUID?
    private(set) var invoicingGeneration: Int64 = 0
    var isInvoicingPhone: Bool { accountID != nil && invoicingDeviceID == deviceID && invoicingGeneration > 0 }
    var canTakeOverInvoicing: Bool {
        accountID != nil && workspaceID != nil && invoicingDeviceID != nil &&
            !isInvoicingPhone && invoicingGeneration > 0 && runningID == nil && !reviewing &&
            !suspendedInBackground && status?.conflictCount == 0
    }

    func requestInvoicingTakeover() {
        guard canTakeOverInvoicing else { return }
        let id = UUID(), generation = epoch
        runningID = id
        state = .syncingRecords
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.tasks.withLock { $0[id] = nil } }
            do {
                try self.check(generation)
                try await self.coordinator.takeOverInvoicing()
                try self.check(generation)
                try self.refreshStatus()
                self.state = .pending
                if self.runningID == id { self.runningID = nil; self.requestSync() }
            } catch {
                guard self.epoch == generation, self.accountID != nil else { return }
                if self.runningID == id { self.runningID = nil }
                self.handleFailure(error, fallback: .invoicing)
            }
        }
        tasks.withLock { $0[id] = task }
    }

    init(container: ModelContainer, transport: any SyncTransport,
         photoTransport: any SyncPhotoTransport, library: PhotographLibrary, deviceID: UUID,
         automaticSyncDelay: Duration = .seconds(2)) {
        self.container = container
        self.deviceID = deviceID
        self.transport = transport
        self.automaticSyncDelay = automaticSyncDelay
        store = SyncJournalStore(container: container)
        coordinator = SyncCoordinator(container: container, transport: transport, deviceID: deviceID)
        photographs = SyncPhotographTransfer(store: store, library: library, transport: photoTransport)
    }

    func connect(accountID: UUID) throws {
        if let journal = try store.journal(), journal.accountID != accountID {
            throw SyncJournalError.accountMismatch
        }
        if self.accountID == accountID { requestSync(); return }
        stop()
        self.accountID = accountID
        state = .pending
        guard !suspendedInBackground else { return }
        coordinator.activate(accountID: accountID)
        requestSync()
    }

    func stop() {
        cancelSyncWork()
        accountID = nil
        reviewing = false
        lastGraph = []
        lastPulledRevision = nil
        state = .localOnly
    }

    func suspendForBackground() {
        guard !suspendedInBackground else { return }
        suspendedInBackground = true
        cancelSyncWork()
    }

    func resumeFromBackground() {
        guard suspendedInBackground else { return }
        suspendedInBackground = false
        guard let accountID, !reviewing else { return }
        coordinator.activate(accountID: accountID)
        let interrupted = tasks.withLock { Array($0.values) }
        requestSync(waitingFor: interrupted)
    }

    private func cancelSyncWork() {
        epoch = UUID()
        runningID = nil
        scheduledID = nil
        scheduledRevision = nil
        requested = false
        tasks.withLock { for task in $0.values { task.cancel() } }
        coordinator.deactivate()
    }

    func sharingJournal(requireProtected: Bool = true) throws -> SyncJournal {
        guard !suspendedInBackground, let accountID, let journal = try store.journal(), journal.accountID == accountID,
              try store.retainedDeletion() == nil, journal.conflicts.isEmpty,
              journal.deferredRemote == nil, journal.confirmedRejection == nil else {
            throw ClientSharingError.syncRequired
        }
        if requireProtected {
            let graph = try SyncGraphCodec.capture(in: ModelContext(container))
            guard try SyncProtectionStatus.make(current: graph, journal: journal).isActiveDataProtected else {
                throw ClientSharingError.syncRequired
            }
        }
        return journal
    }

    func syncPendingAppointments() async -> Bool {
        guard accountID != nil else { return true }
        guard !suspendedInBackground else { return false }
        do { try refreshStatus() }
        catch { return false }
        guard status?.hasPendingAppointmentChanges == true else { return true }
        let generation = epoch
        requestSync()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while epoch == generation, clock.now < deadline {
            if status?.hasPendingAppointmentChanges == false { return true }
            if runningID == nil { return false }
            do { try await Task.sleep(for: .milliseconds(150)) }
            catch { return false }
        }
        return epoch == generation && status?.hasPendingAppointmentChanges == false
    }

    func requestSync() {
        requestSync(waitingFor: [])
    }

    private func requestSync(waitingFor interrupted: [Task<Void, Never>]) {
        guard accountID != nil, !reviewing, !suspendedInBackground else { return }
        if let scheduledID {
            self.scheduledID = nil
            scheduledRevision = nil
            tasks.withLock { $0[scheduledID]?.cancel() }
        }
        requested = true
        guard runningID == nil else { return }
        let id = UUID()
        let generation = epoch
        runningID = id
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.tasks.withLock { $0[id] = nil } }
            for task in interrupted { await task.value }
            await self.run(generation: generation, id: id)
        }
        tasks.withLock { $0[id] = task }
    }

    func scheduleSync(afterRevision revision: Int64? = nil) {
        guard accountID != nil, !reviewing, !suspendedInBackground else { return }
        let revision = revision.flatMap { $0 > 0 ? $0 : nil }
        if let revision, let lastPulledRevision, revision <= lastPulledRevision { return }
        if scheduledID != nil {
            if let queued = scheduledRevision {
                scheduledRevision = revision.map { max(queued, $0) }
            }
            return
        }
        let id = UUID(), generation = epoch
        scheduledID = id
        scheduledRevision = revision
        let task = Task { [weak self, automaticSyncDelay] in
            defer { self?.tasks.withLock { $0[id] = nil } }
            do { try await Task.sleep(for: automaticSyncDelay) }
            catch { return }
            guard let self, self.epoch == generation, self.scheduledID == id else { return }
            let revision = self.scheduledRevision
            self.scheduledID = nil
            self.scheduledRevision = nil
            // A push can broadcast before its receipt arrives. The intervening
            // pull may already have covered that revision by the time this fires.
            if let revision, let cursor = self.lastPulledRevision, revision <= cursor { return }
            self.requestSync()
        }
        tasks.withLock { $0[id] = task }
    }

    func prepareRecovery(currentAccount: @escaping @MainActor () -> UUID?) async throws -> SyncInvoiceRecoveryModel {
        guard accountID != nil, !suspendedInBackground else { throw SyncJournalError.accountMismatch }
        reviewing = true
        cancelSyncWork()
        await waitUntilIdle()
        guard accountID != nil, currentAccount() == accountID, !suspendedInBackground else {
            throw SyncJournalError.accountMismatch
        }
        state = .needsReview
        return SyncInvoiceRecoveryModel(container: container, transport: transport, currentAccount: currentAccount)
    }

    func finishRecoveryReview() {
        guard reviewing, let accountID else { return }
        reviewing = false
        guard !suspendedInBackground else { return }
        coordinator.activate(accountID: accountID)
        requestSync()
    }

    /// Also joins cancelled generations, so late work cannot outlive its owner.
    func waitUntilIdle() async {
        while true {
            let outstanding = tasks.withLock { Array($0.values) }
            guard !outstanding.isEmpty else { return }
            for task in outstanding { await task.value }
        }
    }

    @discardableResult
    func refreshStatus() throws -> Bool {
        try refreshStatus(using: store.journal())
    }

    @discardableResult
    private func refreshStatus(using journal: SyncJournal?) throws -> Bool {
        let graph = try SyncGraphCodec.capture(in: ModelContext(container))
        workspaceID = journal?.workspaceID
        lastPulledRevision = journal?.accountID == accountID ? journal?.cursor : nil
        invoicingDeviceID = journal?.invoicingDeviceID
        invoicingGeneration = journal?.invoicingGeneration ?? 0
        status = try SyncProtectionStatus.make(current: graph, journal: journal)
        if state == .upToDate, status?.isActiveDataProtected != true { state = .pending }
        let changed = graph != lastGraph
        if changed {
            lastGraph = graph
            recordsVersion = UUID()
        }
        return changed
    }

    /// Filter synchronously at publication. SwiftUI may buffer a notification
    /// beyond the lifetime of an isolated archive/validation container, whose
    /// ModelContext.container getter then traps instead of returning nil.
    func acceptsSaveNotification(_ notification: Notification) -> Bool {
        guard let context = notification.object as? ModelContext,
              context.container === container else { return false }
        return true
    }

    func didSave(_ notification: Notification) {
        guard acceptsSaveNotification(notification) else { return }
        let identifiers = ModelSaveChanges.identifiers(in: notification)
        // Journal checkpoints are saves too. They must not create an endless
        // upload/checkpoint/upload cycle. Older runtimes may omit identifiers.
        if !identifiers.isEmpty {
            guard identifiers.contains(where: { $0.entityName != "SyncState" }) else { return }
        }
        // Local-only screens still need invalidation, but protection counts are
        // read on demand when Backup & Sync opens. Avoid capturing the entire
        // business graph on every save after sign-out.
        guard accountID != nil else {
            recordsVersion = UUID()
            return
        }
        guard !suspendedInBackground else { return }
        do {
            let changed = try refreshStatus()
            // Remote changes can save through the app context while this pass is
            // still recording its success or protecting photos. Only local
            // record changes need to queue another pass during that window.
            let hasLocalChanges = (status?.pendingRecordCount ?? 0) > 0
            let needsIdleRetry = runningID == nil && status?.isActiveDataProtected != true
            if hasLocalChanges || needsIdleRetry, changed || !identifiers.isEmpty { scheduleSync() }
        } catch {
            state = .failed(.localStatus)
        }
    }

    private func run(generation: UUID, id: UUID) async {
        defer { if runningID == id { runningID = nil } }
        while requested {
            guard epoch == generation, accountID != nil, runningID == id else { return }
            requested = false
            do {
                try check(generation)
                state = .syncingRecords
                try await coordinator.sync()
                try check(generation)
                guard let accountID, let journal = try store.journal() else { throw SyncJournalStoreError.unbound }
                try journal.verifyBinding(accountID: accountID, workspaceID: journal.workspaceID)
                try refreshStatus(using: journal)
                if coordinator.didRestoreBusinessProfile { restoredBusinessVersion = UUID() }
                guard !journal.pendingPhotoDeletionIDs.isEmpty || journal.baseline.contains(where: { $0.kind == .photograph }) else {
                    state = status?.isActiveDataProtected == true ? .upToDate : .pending
                    continue
                }
                state = .syncingPhotos
                let report = try await photographs.sync(accountID: accountID, checking: { [weak self] in
                    guard let self else { throw CancellationError() }
                    try self.check(generation)
                })
                try check(generation)
                try refreshStatus()
                photographsVersion = UUID()
                if !report.needsReviewIDs.isEmpty { state = .needsReview }
                else if !report.missingIDs.isEmpty { state = .missingPhotos }
                else { state = status?.isActiveDataProtected == true ? .upToDate : .pending }
            } catch {
                guard epoch == generation, accountID != nil else { return }
                handleFailure(error, fallback: state == .syncingPhotos ? .photos : .records)
                return
            }
        }
    }

    private func handleFailure(_ error: any Error, fallback: BackupSyncFailure) {
        guard !(error is CancellationError), !Task.isCancelled else { return }
        requested = false
        let urlCode = (error as? URLError)?.code
        if urlCode == .notConnectedToInternet || urlCode == .networkConnectionLost || urlCode == .dataNotAllowed {
            state = .waitingForConnection
        } else if error as? SyncJournalError == .unresolvedConflicts {
            state = .needsReview
        } else if error as? SyncGraphError == .unsavedChanges {
            state = .waitingForSavedChanges
        } else if case SyncTransportError.updateRequired = error {
            state = .updateRequired
        } else {
            state = .failed(failureReason(for: error, fallback: fallback))
        }

        do { try refreshStatus() }
        catch {
            // Keep the sync failure visible even if refreshing backup counts also fails.
            Self.logger.error("Could not refresh protection status after a failed sync.")
        }
    }

    private func failureReason(for error: any Error, fallback: BackupSyncFailure) -> BackupSyncFailure {
        if error as? SyncJournalError == .accountMismatch { return .differentAccount }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut: return .timedOut
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                return .secureConnection
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return .cloudUnavailable
            default: return fallback
            }
        }
        if let error = error as? AuthError {
            switch error {
            case .sessionMissing: return .accountAccess
            case .api(_, _, _, let response): return response.statusCode >= 500 ? .cloudUnavailable : .accountAccess
            default: return fallback
            }
        }
        if let error = error as? PostgrestError {
            switch error.code {
            case "42501", "PGRST301", "PGRST302", "PGRST303": return .accountAccess
            case "PGRST000", "PGRST001", "PGRST002", "PGRST003": return .cloudUnavailable
            default: return .cloudRejected
            }
        }
        if let error = error as? HTTPError {
            switch error.response.statusCode {
            case 401, 403: return .accountAccess
            case 429, 500...599: return .cloudUnavailable
            default: return .cloudRejected
            }
        }
        if error as? SyncTransportError == .invalidResponse { return .cloudResponse }
        if error is DecodingError { return .unreadableData }
        if error is DomainGraphViolation || error is SyncGraphError || error is SyncIdentityError {
            return .recordValidation
        }
        if error as? PhotographLibraryError == .protectedDataUnavailable { return .deviceLocked }
        if error as? PhotographLibraryError == .insufficientStorage { return .storageFull }
        return fallback
    }

    private func check(_ generation: UUID) throws {
        try Task.checkCancellation()
        guard accountID != nil, !suspendedInBackground, epoch == generation else { throw CancellationError() }
    }

    deinit {
        tasks.withLock { for task in $0.values { task.cancel() } }
    }
}
