#if DEBUG
import Foundation
import Supabase
import SwiftData
import Synchronization

@MainActor
enum BackupSyncUITestFixtures {
    static func makeSeparateBusiness(preferences: UserDefaults) -> BackupSyncModel {
        let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: UUID()),
            preferences: preferences, connected: { _ in }, stopped: {})
        return BackupSyncModel(session: session, preferences: preferences)
    }

    static func make(container: ModelContainer, preferences: UserDefaults) throws -> BackupSyncModel? {
        let environment = ProcessInfo.processInfo.environment
        let scenario = environment[UITestLaunchConfiguration.scenarioEnvironmentKey]
        let state = environment["FARRIERFLOW_UI_TEST_CLOUD_STATE"]
        if scenario == "owner-setup", state == "retained-session" {
            return try retainedSession(container: container, preferences: preferences)
        }
        if scenario == "app-store-showcase", state == "signing-in" {
            let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: UUID()),
                preferences: preferences, connected: { _ in }, stopped: {})
            let model = BackupSyncModel(session: session, preferences: preferences)
            _ = model.prepareAppleSignIn()
            return model
        }
        guard scenario == "app-store-showcase", let state,
              ["connected", "foreground-resume", "invoicing-phone", "pending", "unconfirmed", "history", "recovery", "offline", "sync-failed", "conflicts",
               "appointment-conflict"].contains(state) else { return nil }
        let account = UUID(), workspace = UUID()
        let store = SyncJournalStore(container: container)
        let device = UUID()
        try store.bind(accountID: account, workspaceID: workspace, deviceID: device)
        if state == "foreground-resume" || state == "invoicing-phone" {
            let baseline = try seedSyncedBaseline(store: store, workspace: workspace)
            let records = baseline.mutations.compactMap(\.record)
            let isInvoicingPhone = state == "invoicing-phone"
            let runtime = BackupSyncRuntime(container: container,
                transport: RecoveryUITestTransport(workspace: workspace, records: records,
                    primary: isInvoicingPhone ? device : UUID()),
                photoTransport: RecoveryUITestPhotos(), library: .init(container: container,
                    fileStore: .init(rootURL: FileManager.default.temporaryDirectory.appending(path: "UI-Foreground-\(account)"))), deviceID: device)
            let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: account,
                restoreDelay: isInvoicingPhone ? nil : .seconds(3)),
                preferences: preferences, connected: { try runtime.connect(accountID: $0) }, stopped: { runtime.stop() })
            return BackupSyncModel(session: session, runtime: runtime, preferences: preferences)
        }
        if state == "conflicts" || state == "appointment-conflict" {
            if state == "appointment-conflict" {
                try seedAppointmentConflict(in: container.mainContext, store: store, workspace: workspace)
            } else {
                let initial = try seedSyncedBaseline(store: store, workspace: workspace)
                let clients = try container.mainContext.fetch(FetchDescriptor<Client>())
                let mutations = initial.mutations.filter { $0.kind == .client }.map { mutation in
                    var fields = mutation.record?.fields ?? [:]
                    fields["phone"] = .string("555-Cloud")
                    return SyncMutation(id: mutation.id, kind: .client, expectedRevision: 1,
                        record: .init(id: mutation.id, kind: .client, fields: fields))
                }
                clients.forEach { $0.phone = "555-iPhone" }
                try DomainGraphValidator.save(container.mainContext)
                try store.receive(.init(workspaceID: workspace, revision: 2, mutations: mutations))
            }
            let runtime = BackupSyncRuntime(container: container, transport: UnavailableUITestSyncTransport(),
                photoTransport: RecoveryUITestPhotos(), library: .init(container: container,
                    fileStore: .init(rootURL: FileManager.default.temporaryDirectory.appending(path: "UI-Conflicts-\(account)"))), deviceID: device)
            try runtime.refreshStatus()
            if state == "appointment-conflict" { try runtime.connect(accountID: account) }
            let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: account),
                preferences: preferences, connected: { _ in }, stopped: { runtime.stop() })
            return BackupSyncModel(session: session, runtime: runtime, preferences: preferences)
        }
        if state == "offline" || state == "sync-failed" {
            let failure: any Error = state == "offline" ? URLError(.notConnectedToInternet) : SyncTransportError.invalidResponse
            let runtime = BackupSyncRuntime(container: container, transport: UnavailableUITestSyncTransport(failure: failure),
                photoTransport: RecoveryUITestPhotos(), library: .init(container: container,
                    fileStore: .init(rootURL: FileManager.default.temporaryDirectory.appending(path: "UI-Offline-\(account)"))), deviceID: device)
            let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: account),
                preferences: preferences, connected: { id in try runtime.connect(accountID: id) }, stopped: { runtime.stop() })
            return BackupSyncModel(session: session, runtime: runtime, preferences: preferences)
        }
        if state == "history" || state == "recovery" {
            let records = try SyncGraphCodec.capture(in: container.mainContext)
            let invoiceIDs = records.filter { $0.kind == .invoice }.map(\.id)
            guard !invoiceIDs.isEmpty else { throw InvoiceHistoryError.invoiceUnavailable }
            if state == "history" {
                let archive = try InvoiceHistoryArchive(accountID: account, workspaceID: workspace,
                    capturedAt: Date(), reason: .numberCollision, sourceOperationID: nil,
                    records: records, invoiceIDs: invoiceIDs)
                try store.update { try $0.addArchive(archive) }
                return BackupSyncModel(preferences: preferences)
            }
            let replacement = Dictionary(uniqueKeysWithValues: records.map { ($0.id, UUID()) })
            let cloud = records.map { record in
                var fields = record.fields
                for (key, value) in fields {
                    if case .string(let text) = value, let id = UUID(uuidString: text), let mapped = replacement[id] {
                        fields[key] = .string(mapped.uuidString.lowercased())
                    }
                }
                return SyncRecord(id: replacement[record.id] ?? record.id, kind: record.kind, fields: fields)
            }
            let transport = RecoveryUITestTransport(workspace: workspace, records: cloud)
            let runtime = BackupSyncRuntime(container: container, transport: transport,
                photoTransport: RecoveryUITestPhotos(), library: .init(container: container,
                    fileStore: .init(rootURL: FileManager.default.temporaryDirectory.appending(path: "UI-Recovery-\(account)"))), deviceID: device)
            let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: account),
                preferences: preferences, connected: { id in try runtime.connect(accountID: id) }, stopped: { runtime.stop() })
            guard let batch = try store.stage() else { throw SyncJournalError.invalidMutation }
            try store.recordConfirmedRejection(operationID: batch.operationID, reason: .invoiceNumberCollision)
            return BackupSyncModel(session: session, runtime: runtime, preferences: preferences)
        }
        let receipts = CloudDeletionReceiptStore(storage: DeletionUITestStorage())
        if state != "connected" {
            let intent = try receipts.prepare(accountID: account, workspaceID: workspace)
            try receipts.advance(intent, to: state == "pending" ? .queued : .sent)
            if state == "pending" { try store.recordCloudDeletion(intent, status: .pending(intent.operationID)) }
        }
        // Match a running app after deletion, when its runtime still exists but the local journal is fenced.
        let runtime = state == "pending" ? BackupSyncRuntime(container: container, transport: UnavailableUITestSyncTransport(),
            photoTransport: RecoveryUITestPhotos(), library: .init(container: container,
                fileStore: .init(rootURL: FileManager.default.temporaryDirectory.appending(path: "UI-Deletion-\(account)"))),
            deviceID: device) : nil
        let deletion = CloudDeletionController(container: container, receipts: receipts,
            transport: DeletionUITestTransport(completes: state == "pending"), stopped: { runtime?.stop() })
        let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: account),
            preferences: preferences, connected: { _ in }, stopped: { runtime?.stop() })
        return BackupSyncModel(session: session, runtime: runtime, preferences: preferences,
            deletion: deletion, deletionAvailable: true)
    }

    private static func retainedSession(container: ModelContainer, preferences: UserDefaults) throws -> BackupSyncModel {
        let cloud = try ModelContainerFactory.inMemoryTest()
        cloud.mainContext.insert(BusinessProfile(name: "Previous Backup"))
        cloud.mainContext.insert(Client(name: "Previously Recorded Client"))
        try DomainGraphValidator.save(cloud.mainContext)
        let transport = RecoveryUITestTransport(workspace: UUID(),
            records: try SyncGraphCodec.capture(in: cloud.mainContext))
        let runtime = BackupSyncRuntime(container: container, transport: transport,
            photoTransport: RecoveryUITestPhotos(), library: .init(container: container,
                fileStore: .init(rootURL: FileManager.default.temporaryDirectory.appending(path: "UI-Retained-Session-\(UUID())"))),
            deviceID: UUID())
        let session = CloudAccountSession(authentication: DeletionUITestAuthentication(account: UUID()),
            preferences: preferences, connected: { try runtime.connect(accountID: $0) }, stopped: { runtime.stop() })
        return BackupSyncModel(session: session, runtime: runtime,
            preferences: preferences, journalStore: SyncJournalStore(container: container))
    }

    private static func seedSyncedBaseline(store: SyncJournalStore, workspace: UUID) throws -> SyncBatch {
        guard let batch = try store.stage() else { throw SyncJournalError.invalidMutation }
        try store.acknowledge(operationID: batch.operationID, revision: 1)
        try store.receive(.init(workspaceID: workspace, revision: 1, mutations: batch.mutations))
        return batch
    }

    private static func seedAppointmentConflict(in context: ModelContext,
                                               store: SyncJournalStore, workspace: UUID) throws {
        let client = Client(name: "Review Client")
        let phoneBarn = Barn(name: "Phone Test Barn")
        let cloudBarn = Barn(name: "Cloud Test Barn")
        context.insert(client)
        context.insert(phoneBarn)
        context.insert(cloudBarn)
        let horse = Horse(name: "Review Horse", client: client, currentBarn: phoneBarn)
        context.insert(horse)
        client.horses.append(horse)
        phoneBarn.horses.append(horse)
        try DomainGraphValidator.save(context)
        let batch = try seedSyncedBaseline(store: store, workspace: workspace)
        guard let horseID = horse.syncID, let cloudBarnID = cloudBarn.syncID,
              let record = batch.mutations.first(where: { $0.id == horseID })?.record else {
            throw SyncJournalError.invalidMutation
        }

        let appointment = Appointment(startDate: .now, barn: phoneBarn)
        context.insert(appointment)
        phoneBarn.appointments.append(appointment)
        let member = AppointmentHorse(appointment: appointment, horse: horse)
        context.insert(member)
        appointment.appointmentHorses.append(member)
        horse.appointmentHorses.append(member)
        try DomainGraphValidator.save(context)

        var fields = record.fields
        fields["currentBarn"] = .string(cloudBarnID.uuidString.lowercased())
        let move = SyncMutation(id: horseID, kind: .horse, expectedRevision: 1,
            record: .init(id: horseID, kind: .horse, fields: fields))
        do {
            try store.receive(.init(workspaceID: workspace, revision: 2, mutations: [move]))
            throw SyncJournalError.invalidMutation
        } catch SyncJournalError.unresolvedConflicts {
            // The cloud move leaves the phone-only appointment at a different barn.
        }
    }
}

private actor UnavailableUITestSyncTransport: SyncTransport {
    private let failure: any Error

    init(failure: any Error = URLError(.notConnectedToInternet)) {
        self.failure = failure
    }

    func bootstrap(deviceID: UUID) async throws -> SyncWorkspaceInfo {
        try await Task.sleep(for: .seconds(2))
        throw failure
    }
    func push(_ batch: SyncBatch) throws -> SyncPushReceipt { throw failure }
    func pull(workspaceID: UUID, cursor: Int64) throws -> SyncPullPage { throw failure }
}

nonisolated private struct DeletionUITestAuthentication: CloudAccountAuthentication {
    let account: UUID
    var restoreDelay: Duration? = nil
    func currentAccountID() async throws -> UUID {
        if let restoreDelay { try await Task.sleep(for: restoreDelay) }
        return account
    }
    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async throws -> UUID {
        throw CloudDeletionError.unavailable
    }
    func signOut() async throws {}
}

private actor RecoveryUITestTransport: SyncTransport {
    let workspace: UUID
    let records: [SyncRecord]
    private let primary: UUID
    private var changes: [SyncRemoteTransaction] = []
    init(workspace: UUID, records: [SyncRecord], primary: UUID = UUID()) {
        self.workspace = workspace
        self.records = records
        self.primary = primary
    }
    func bootstrap(deviceID: UUID) -> SyncWorkspaceInfo {
        .init(workspaceID: workspace, deviceID: deviceID, invoicingDeviceID: primary,
            invoicingGeneration: 2, revision: Int64(changes.count + 1), minimumProtocolVersion: 2)
    }
    func push(_ batch: SyncBatch) throws -> SyncPushReceipt {
        if batch.mutations.contains(where: { $0.kind == .invoice && $0.record != nil }) {
            throw SyncTransportError.confirmedRejection(.invoiceNumberCollision)
        }
        let revision = Int64(changes.count + 2)
        changes.append(.init(workspaceID: workspace, revision: revision, mutations: batch.mutations))
        return .init(operationID: batch.operationID, revision: revision)
    }
    func pull(workspaceID: UUID, cursor: Int64) -> SyncPullPage {
        let initial = SyncRemoteTransaction(workspaceID: workspace, revision: 1,
            mutations: records.map { .init(id: $0.id, kind: $0.kind, expectedRevision: 0, record: $0) })
        return .init(workspaceID: workspace, cursor: Int64(changes.count + 1), hasMore: false,
            transactions: ([initial] + changes).filter { $0.revision > cursor },
            invoicingDeviceID: primary, invoicingGeneration: 2)
    }
}

private actor RecoveryUITestPhotos: SyncPhotoTransport {
    func manifest(workspaceID: UUID) throws -> [SyncPhotoManifestEntry] { throw SyncTransportError.unsupportedOperation }
    func upload(workspaceID: UUID, payload: SyncPhotoPayload) throws { throw SyncTransportError.unsupportedOperation }
    func download(workspaceID: UUID, photoID: UUID) throws -> Data { throw SyncTransportError.unsupportedOperation }
    func commit(workspaceID: UUID, payload: SyncPhotoPayload) throws -> SyncPhotoManifestEntry { throw SyncTransportError.unsupportedOperation }
    func delete(workspaceID: UUID, photoID: UUID) throws { throw SyncTransportError.unsupportedOperation }
}

private actor DeletionUITestTransport: CloudDeletionTransport {
    func requestWithoutApple(_ intent: CloudDeletionIntent) async throws -> CloudDeletionStatus {
        .pending(intent.operationID)
    }
    let completes: Bool
    private var checks = 0
    init(completes: Bool) { self.completes = completes }
    func request(_ intent: CloudDeletionIntent, identityToken: Data, authorizationCode: Data,
                 challenge: AppleSignInChallenge) async throws -> CloudDeletionStatus {
        throw CloudDeletionError.unavailable
    }
    func status(_ intent: CloudDeletionIntent) async throws -> CloudDeletionStatus {
        checks += 1
        guard completes else { return .notFound }
        return checks > 1 ? .complete(intent.operationID) : .pending(intent.operationID)
    }
}

nonisolated private final class DeletionUITestStorage: AuthLocalStorage, Sendable {
    private let values = Mutex<[String: Data]>([:])
    func store(key: String, value: Data) throws { values.withLock { $0[key] = value } }
    func retrieve(key: String) throws -> Data? { values.withLock { $0[key] } }
    func remove(key: String) throws { values.withLock { $0[key] = nil } }
}
#endif
