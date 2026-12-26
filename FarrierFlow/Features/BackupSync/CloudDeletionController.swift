import Foundation
import Observation
import SwiftData

nonisolated enum CloudDeletionRunState: Equatable, Sendable {
    case localOnly, awaitingApple, submitting, unconfirmed, pending, complete
}

@MainActor
@Observable
final class CloudDeletionController {
    private let store: SyncJournalStore
    private let usesBusinessJournal: Bool
    private var preparedWorkspace: UUID?
    private var preparedAccount: UUID?
    private let receipts: CloudDeletionReceiptStore
    private let transport: any CloudDeletionTransport
    private let stopped: @MainActor () -> Void
    @ObservationIgnored private var challenge: AppleSignInChallenge?
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var workspaceEpoch = UUID()
    private var retainedFence = false
    private(set) var accountNeedingSessionCleanup: UUID?
    private(set) var intent: CloudDeletionIntent?
    private(set) var receiptUnavailable = false
    private(set) var isChecking = false
    private(set) var state: CloudDeletionRunState = .localOnly
    var isFenced: Bool { receiptUnavailable || intent != nil || retainedFence || accountNeedingSessionCleanup != nil }
    var isBusy: Bool { state == .submitting || isChecking }
    var canStartSeparateBusiness: Bool {
        usesBusinessJournal && retainedFence && state == .complete && !isBusy &&
        intent == nil && accountNeedingSessionCleanup == nil && !receiptUnavailable
    }

    init(container: ModelContainer, receipts: CloudDeletionReceiptStore,
         transport: any CloudDeletionTransport, usesBusinessJournal: Bool = true, stopped: @escaping @MainActor () -> Void) {
        store = SyncJournalStore(container: container)
        self.usesBusinessJournal = usesBusinessJournal
        self.receipts = receipts
        self.transport = transport
        self.stopped = stopped
    }
    func finishSessionCleanup(accountID: UUID) throws {
        guard accountNeedingSessionCleanup == accountID else { throw CloudDeletionError.invalidPhase }
        try receipts.finishSessionCleanup(accountID: accountID)
        accountNeedingSessionCleanup = try receipts.pendingSessionCleanup()
    }

    func resetClientCompletion() throws {
        guard !usesBusinessJournal, state == .complete else { return }
        guard !receiptUnavailable, accountNeedingSessionCleanup == nil, intent == nil, try receipts.load() == nil else { throw CloudDeletionError.invalidPhase }
        preparedWorkspace = nil
        preparedAccount = nil
        challenge = nil
        state = .localOnly
    }

    func prepare(accountID: UUID) throws -> AppleSignInChallenge {
        guard !isBusy, state != .pending, state != .complete else { throw CloudDeletionError.invalidPhase }
        let workspace: UUID
        if usesBusinessJournal {
            guard let journal = try store.journal() else { throw SyncJournalStoreError.unbound }
            try journal.verifyBinding(accountID: accountID, workspaceID: journal.workspaceID)
            workspace = journal.workspaceID
        } else {
            guard preparedAccount == accountID || intent?.accountID == accountID, let context = preparedWorkspace ?? intent?.workspaceID else { throw CloudDeletionError.invalidPhase }
            workspace = context
        }
        let prepared = try receipts.prepare(accountID: accountID, workspaceID: workspace)
        guard prepared.phase == .prepared || prepared.phase == .sent else { throw CloudDeletionError.invalidPhase }
        let challenge = try AppleSignInChallenge()
        epoch = UUID()
        intent = prepared
        self.challenge = challenge
        state = .awaitingApple
        stopped()
        return challenge
    }

    func cancelWorkspacePreparation() { workspaceEpoch = UUID() }

    func prepareWorkspace(accountID: UUID, deviceID: UUID? = nil) async throws {
        guard !isBusy else { throw CloudDeletionError.invalidPhase }
        if usesBusinessJournal, let journal = try store.journal() {
            try journal.verifyBinding(accountID: accountID, workspaceID: journal.workspaceID)
            return
        }
        guard !retainedFence, !receiptUnavailable else { throw CloudDeletionError.invalidPhase }
        if let intent, intent.accountID != accountID { throw SyncJournalError.accountMismatch }
        isChecking = true
        defer { isChecking = false }
        let generation = epoch
        let workspaceGeneration = workspaceEpoch
        let device = try deviceID ?? SyncDeviceIdentity.loadOrCreate()
        let context = try await transport.workspace(deviceID: device)
        try check(generation)
        guard workspaceEpoch == workspaceGeneration else { throw CancellationError() }
        guard context.accountID == accountID else { throw SyncJournalError.accountMismatch }
        if let intent, intent.workspaceID != context.workspaceID { throw SyncJournalError.accountMismatch }
        // Bind for deletion only. No local records are staged or uploaded.
        if usesBusinessJournal { try store.bind(accountID: accountID, workspaceID: context.workspaceID, deviceID: device) }
        else { preparedWorkspace = context.workspaceID; preparedAccount = accountID }
    }
    func cancelPrepared() throws {
        guard let intent else { return }
        try receipts.cancelPrepared(intent)
        epoch = UUID()
        challenge = nil
        self.intent = nil
        receiptUnavailable = false
        state = .localOnly
    }
    func cancelAuthorization() throws {
        guard let intent else { return }
        if intent.phase == .prepared { try cancelPrepared() }
        else {
            epoch = UUID()
            challenge = nil
            state = .unconfirmed
        }
    }
    func submit(identityToken: Data, authorizationCode: Data) async {
        guard let challenge else { return }
        await send { [transport] intent in
            try await transport.request(intent, identityToken: identityToken,
                authorizationCode: authorizationCode, challenge: challenge)
        }
    }

    func submitWithoutApple() async {
        await send { [transport] intent in try await transport.requestWithoutApple(intent) }
    }

    private func send(_ request: (CloudDeletionIntent) async throws -> CloudDeletionStatus) async {
        guard state == .awaitingApple, let intent else { return }
        let generation = epoch
        self.challenge = nil
        state = .submitting
        do {
            try receipts.advance(intent, to: .sent)
            self.intent = try receipts.load()
            let status = try await request(intent)
            try check(generation)
            try accept(status, for: intent)
        } catch {
            guard epoch == generation else { return }
            state = .unconfirmed
        }
    }
    func refresh() async {
        guard !isBusy, let intent else { return }
        isChecking = true
        defer { isChecking = false }
        let generation = epoch
        stopped()
        do {
            let status = try await transport.status(intent)
            try check(generation)
            if status == .notFound {
                // An earlier timed-out request could still be exchanging its
                // Apple code. Not found is not proof that it can be cancelled.
                state = intent.phase == .prepared ? .awaitingApple : .unconfirmed
            } else { try accept(status, for: intent) }
        } catch {
            guard epoch == generation else { return }
            state = .unconfirmed
        }
    }
    func resume() async {
        guard !isBusy else { return }
        do {
            let retained = usesBusinessJournal ? try store.retainedDeletion() : nil
            retainedFence = retained != nil
            if let retained { try receipts.requireSessionCleanup(accountID: retained.accountID) }
            intent = try receipts.load()
            if let intent, intent.phase == .queued || intent.phase == .complete {
                try receipts.requireSessionCleanup(accountID: intent.accountID)
            }
            accountNeedingSessionCleanup = try receipts.pendingSessionCleanup()
            receiptUnavailable = false
            guard let intent else {
                if let retained {
                    stopped()
                    state = retained.completed ? .complete : .unconfirmed
                } else { state = .localOnly }
                return
            }
            stopped()
            if intent.phase == .complete {
                if try store.isBound(to: intent) { try accept(.complete(intent.operationID), for: intent) }
                else {
                    // Completed device receipts can outlive an app reinstall.
                    // Retire only confirmed completion, never an ambiguous send.
                    try receipts.retireCompleted(intent)
                    self.intent = nil
                    state = !usesBusinessJournal || retained?.completed == true ? .complete : (retained == nil ? .localOnly : .unconfirmed)
                }
            }
            else if intent.phase == .prepared { state = .awaitingApple }
            else { state = intent.phase == .queued ? .pending : .unconfirmed; await refresh() }
        } catch {
            // A locked/corrupt receipt must not cause automatic re-upload.
            receiptUnavailable = true
            stopped()
            state = .unconfirmed
        }
    }
    private func accept(_ status: CloudDeletionStatus, for intent: CloudDeletionIntent) throws {
        switch status {
        case .pending(let id), .complete(let id):
            guard id == intent.operationID else { throw CloudDeletionError.invalidResponse }
        case .notFound: throw CloudDeletionError.invalidResponse
        }
        // Persist the identity before a completed receipt can be retired; both role sessions must be cleared.
        try receipts.requireSessionCleanup(accountID: intent.accountID)
        accountNeedingSessionCleanup = try receipts.pendingSessionCleanup()
        if try store.isBound(to: intent) { try store.recordCloudDeletion(intent, status: status) }
        let phase: CloudDeletionPhase
        switch status {
        case .pending: phase = .queued
        case .complete: phase = .complete
        case .notFound: throw CloudDeletionError.invalidResponse
        }
        try receipts.advance(intent, to: phase)
        self.intent = try receipts.load()
        guard self.intent != nil else { throw CloudDeletionError.receiptNotStored }
        let retained = usesBusinessJournal ? try store.retainedDeletion() : nil
        retainedFence = retained != nil
        if phase == .complete {
            try receipts.retireCompleted(intent)
            self.intent = nil
        }
        state = phase == .complete ?
            (!usesBusinessJournal || retained?.completed == true ? .complete : (retained == nil ? .localOnly : .unconfirmed)) : .pending
        stopped()
    }
    private func check(_ generation: UUID) throws {
        try Task.checkCancellation()
        guard epoch == generation else { throw CancellationError() }
    }
}
