#if DEBUG
import CryptoKit
import Foundation
import Supabase
import SwiftData
import Synchronization
import UIKit

@MainActor enum ClientCompanionUITestFixtures {
    static func make(container: ModelContainer, preferences: UserDefaults) throws -> ClientCompanionModel? {
        guard let mode = ProcessInfo.processInfo.environment["FARRIERFLOW_CLIENT_FIXTURE"], mode != "chooser", !mode.hasPrefix("farrier") else { return nil }
        preferences.set(AppExperience.horseOwner.rawValue, forKey: "app.experience")
        let transport = try ClientCompanionFixtureTransport(empty: mode == "empty",
            failsFeedAfterFirstHistory: mode == "offline-retry", failsFirstSummary: mode == "summary-retry",
            firstPhotoFailureDelay: mode == "photo-retry" ? .seconds(8) : nil,
            firstFeedDelay: mode == "slow-feed" ? .seconds(8) : nil)
        let authentication = ClientCompanionFixtureAuthentication()
        let ownerAuthentication: any CloudAccountAuthentication = mode == "sign-in"
            ? ClientCompanionSignInFixture(account: authentication.id) : authentication
        var stop: (@MainActor () -> Void)?
        let deletion = CloudDeletionController(container: container,
            receipts: CloudDeletionReceiptStore(storage: ClientCompanionFixtureStorage()),
            transport: ClientCompanionDeletionFixture(account: authentication.id), usesBusinessJournal: false, stopped: { stop?() })
        let model = ClientCompanionModel(preferences: preferences, transport: transport, authentication: ownerAuthentication, deletion: deletion)
        stop = { [weak model] in model?.clear() }
        if mode == "revocation" {
            Task { [weak model] in
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                model?.session?.sessionWasInvalidated()
            }
        }
        if mode == "sign-in" {
            Task { [weak model] in
                for _ in 0..<50 {
                    if model?.ready == true { break }
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                }
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                guard let model, model.prepareAppleSignIn() != nil else { return }
                await model.completeAppleSignIn(Data("fixture".utf8))
            }
        }
        return model
    }
    static var farrierAllowsSharingWrites: Bool {
        ProcessInfo.processInfo.environment["FARRIERFLOW_CLIENT_FIXTURE"] != "farrier-invite-syncing"
    }

    static func farrierAccess(container: ModelContainer) throws -> FarrierSharingAccess? {
        guard let mode = ProcessInfo.processInfo.environment["FARRIERFLOW_CLIENT_FIXTURE"], mode.hasPrefix("farrier") else { return nil }
        let records = try SyncGraphCodec.capture(in: ModelContext(container))
        var journal = SyncJournal(accountID: UUID(), workspaceID: UUID(), deviceID: UUID())
        while let batch = try journal.stage(records) { try journal.acknowledge(operationID: batch.operationID, revision: journal.cursor + 1) }
        let transport = try ClientCompanionFixtureTransport(records: records, ownerConnected: !mode.hasPrefix("farrier-invite"),
            failReviewCheck: mode == "farrier-review-retry")
        return FarrierSharingAccess(journal: journal, transport: transport)
    }
}

nonisolated struct ClientCompanionFixtureAuthentication: CloudAccountAuthentication {
    let id = UUID()
    func currentAccountID() async throws -> UUID { id }
    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async throws -> UUID { id }
    func signOut() async throws {}
}

private actor ClientCompanionSignInFixture: CloudAccountAuthentication {
    let account: UUID
    private var hasSignedIn = false

    init(account: UUID) { self.account = account }

    func currentAccountID() async throws -> UUID {
        guard hasSignedIn else { throw AppleSignInServiceError.notSignedIn }
        return account
    }

    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async throws -> UUID {
        try await Task.sleep(for: .seconds(5))
        hasSignedIn = true
        return account
    }

    func signOut() async throws { hasSignedIn = false }
}

actor ClientCompanionFixtureTransport: ClientSharingTransport {
    let connection = UUID(), secondConnection = UUID(), horse = UUID(), secondHorse = UUID(), appointment = UUID(), visit = UUID()
    let revision = UUID(), assetID = UUID(), workspace = UUID()
    var ownerConnected: Bool
    var capabilityFailures = 0
    var ownerInvitation: [UUID]?
    var empty: Bool
    let bytes: Data
    let records: [SyncRecord]
    var currentStage: SharedPublicationStage?
    var finalized = false
    var revokeCount = 0
    var feedDelay: CheckedContinuation<Void, Never>?
    var delaysFeed = false
    var feedCalls = 0
    private var nextFeedError: (any Error)?
    private var failsFeedAfterFirstHistory: Bool
    private var failsFirstSummary: Bool
    private(set) var historyCalls = 0
    private(set) var summaryCalls = 0
    private(set) var photoCalls = 0
    private var firstPhotoFailureDelay: Duration?
    private let firstFeedDelay: Duration?
    var uploadFails = false
    var verificationFails = false
    var stageConflict = false
    var finalizeConflict = false
    var publicationVersion: Int64 = 0
    private var publicationChecksUntilFailure: Int?
    var stagedOperation: UUID?
    var stageCalls = 0
    var verifiedCount = 0
    var historyCount = 1
    let extraVisits = (0..<30).map { _ in UUID() }
    let extraAssets = (0..<30).map { _ in UUID() }
    var delaysPhoto = false
    var photoDelay: CheckedContinuation<Void, Never>?
    var photoWasCancelled = false
    init(empty: Bool = false, records: [SyncRecord] = [], ownerConnected: Bool = true,
         failReviewCheck: Bool = false, failsFeedAfterFirstHistory: Bool = false,
         failsFirstSummary: Bool = false, firstPhotoFailureDelay: Duration? = nil,
         firstFeedDelay: Duration? = nil) throws {
        self.empty = empty; self.records = records; self.ownerConnected = ownerConnected
        self.publicationChecksUntilFailure = failReviewCheck ? 1 : nil
        self.failsFeedAfterFirstHistory = failsFeedAfterFirstHistory
        self.failsFirstSummary = failsFirstSummary
        self.firstPhotoFailureDelay = firstPhotoFailureDelay
        self.firstFeedDelay = firstFeedDelay
        // A synthetic hoof-care image generated entirely in the isolated test process.
        bytes = try MainActor.assumeIsolated {
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240), format: format).image { context in
                UIColor.systemGray4.setFill(); context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
                UIColor.systemGray2.setFill(); UIBezierPath(ovalIn: CGRect(x: 100, y: 35, width: 125, height: 170)).fill()
            }
            guard let data = image.jpegData(compressionQuality: 0.8) else { throw ClientSharingError.invalidResponse }
            return data
        }
    }
    func setFeedDelay(_ delay: Bool) { delaysFeed = delay }
    func releaseFeed() { delaysFeed = false; feedDelay?.resume(); feedDelay = nil }
    func failNextFeed(with error: any Error) { nextFeedError = error }
    func setUploadFailure(_ value: Bool) { uploadFails = value }
    func setVerificationFailure(_ value: Bool) { verificationFails = value }
    func advancePublicationVersion() { publicationVersion += 1 }
    func setStageConflict(_ value: Bool) { stageConflict = value }
    func setFinalizeConflict(_ value: Bool) { finalizeConflict = value }
    func setHistoryCount(_ value: Int) { historyCount = value }
    func setPhotoDelay(_ value: Bool) { delaysPhoto = value }
    func releasePhoto() { delaysPhoto = false; photoDelay?.resume(); photoDelay = nil }
    func failNextCapabilityCheck() { capabilityFailures += 1 }
    func capabilities() async throws -> SharingCapabilities {
        if capabilityFailures > 0 {
            capabilityFailures -= 1
            throw URLError(.notConnectedToInternet)
        }
        return .init(protocolVersion: 1, invitationLifetimeDays: 7, ready: true, deletionCleanupVersion: 1)
    }
    private func photoValue(index: Int = 0) -> SharedPhoto {
        let id = index == 0 ? assetID : extraAssets[index - 1]
        return .init(id: id, path: "\(workspace.uuidString.lowercased())/\(id.uuidString.lowercased()).jpg",
            digest: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(), byteCount: bytes.count,
            pixelWidth: 320, pixelHeight: 240, createdAt: 1_797_000_000)
    }
    private func summaryValue(index: Int = 0) -> SharedVisitSummary {
        .init(connectionID: connection, visitID: index == 0 ? visit : extraVisits[index - 1], revisionID: revision, businessName: "Carter Farrier Care", clientName: "Alex Carter",
            startedAt: 1_797_000_000 - Double(index * 86400), location: "North Field", horses: [
                .init(horseID: horse, name: "Milo", wasServiced: true, services: ["Trim"],
                    note: "Milo was comfortable today. Keep an eye on the left front hoof.", photos: [photoValue(index: index)], includesNextAppointment: false, nextAppointment: nil)
            ])
    }
    func feed() async throws -> SharedClientFeed {
        feedCalls += 1
        if feedCalls == 1, let firstFeedDelay { try await Task.sleep(for: firstFeedDelay) }
        if delaysFeed { await withCheckedContinuation { feedDelay = $0 } }
        if let nextFeedError {
            self.nextFeedError = nil
            throw nextFeedError
        }
        if empty { return .empty }
        return .init(connections: [.init(id: connection, businessName: "Carter Farrier Care"), .init(id: secondConnection, businessName: "West Lane Farriery")],
            horses: [.init(connectionID: connection, horseID: horse, name: "Milo", summaryCount: 1),
                .init(connectionID: secondConnection, horseID: secondHorse, name: "Willow", summaryCount: 0)],
            appointments: [.init(connectionID: connection, appointmentID: appointment, startDate: Date().addingTimeInterval(604800).timeIntervalSince1970,
                location: "North Field", horseIDs: [horse])], summaries: (0..<min(historyCount,20)).map { summaryValue(index: $0) }, updatedAt: Date().timeIntervalSince1970)
    }
    func claim(_ code: String) async throws {
        guard code.hasSuffix(String(repeating: "a", count: 64)) else { throw ClientSharingError.invalidInvitation }
        empty = false
    }
    func leave(_ connection: UUID) async throws { empty = true; revokeCount += 1 }
    func history(_ horse: SharedHorse, before: String?, visit: UUID?) async throws -> SharedHistoryPage {
        historyCalls += 1
        guard !empty, horse.connectionID == connection else { return .init(summaries: [], hasMore: false, nextBefore: nil, nextBeforeVisitID: nil) }
        if failsFeedAfterFirstHistory {
            failsFeedAfterFirstHistory = false
            nextFeedError = URLError(.networkConnectionLost)
        }
        let offset = before.flatMap(Int.init) ?? 0
        let end = min(offset + 10, historyCount)
        let values = offset < end ? (offset..<end).map { summaryValue(index: $0) } : []
        return .init(summaries: values, hasMore: end < historyCount, nextBefore: String(end), nextBeforeVisitID: values.last?.visitID)
    }
    func summary(_ identity: SharedVisitIdentity) async throws -> SharedVisitSummary? {
        summaryCalls += 1
        if failsFirstSummary {
            failsFirstSummary = false
            throw URLError(.networkConnectionLost)
        }
        guard !empty, identity.connectionID == connection else { return nil }
        return (0..<historyCount).map { summaryValue(index: $0) }.first { $0.visitID == identity.visitID }
    }
    func photo(_ photo: SharedPhoto) async throws -> Data {
        photoCalls += 1
        if let firstPhotoFailureDelay {
            try await Task.sleep(for: firstPhotoFailureDelay)
            self.firstPhotoFailureDelay = nil
            throw URLError(.networkConnectionLost)
        }
        if delaysPhoto { await withCheckedContinuation { photoDelay = $0 } }
        photoWasCancelled = Task.isCancelled
        return bytes
    }
    func verify(_ asset: SharedPublicationStage.Asset, manifest: SharedPublicationInput.Photo) async throws {
        verifiedCount += 1
        if verificationFails { throw ClientSharingError.invalidResponse }
    }
    func connections(workspace: UUID, client: UUID) async throws -> [FarrierClientConnection] {
        if !ownerConnected, ownerInvitation == nil { return [] }
        return [.init(id: connection, clientID: client, status: ownerConnected ? "connected" : "pending", createdAt: Date().timeIntervalSince1970,
            expiresAt: ownerConnected ? nil : Date().addingTimeInterval(604800).timeIntervalSince1970, horseIDs: ownerInvitation ?? records.filter { $0.kind == .horse && $0.fields["client"] == .string(client.uuidString.lowercased()) }.map(\.id))]
    }
    func invite(workspace: UUID, client: UUID, horses: [UUID]) async throws -> FarrierInvitation {
        ownerInvitation = horses
        return .init(connectionID: connection, code: "FF-\(UUID().uuidString)." + String(repeating: "a", count: 64), expiresAt: Date().addingTimeInterval(604800).timeIntervalSince1970)
    }
    func revoke(_ connection: UUID) async throws { empty = true; ownerConnected = false; ownerInvitation = nil; revokeCount += 1 }
    func publicationState(connection: UUID, visit: UUID) async throws -> SharedPublicationState {
        if let remaining = publicationChecksUntilFailure {
            publicationChecksUntilFailure = remaining > 0 ? remaining - 1 : nil
            if remaining == 0 { throw URLError(.notConnectedToInternet) }
        }
        return .init(version: publicationVersion)
    }
    func publications(_ connection: UUID) async throws -> [SharedPublicationListing] { [] }
    func unpublish(_ listing: SharedPublicationListing, connection: UUID) async throws {}
    func stage(_ input: SharedPublicationInput) async throws -> SharedPublicationStage {
        stageCalls += 1
        if stageConflict { throw PostgrestError(details: nil, hint: nil, code: "40001", message: "Synthetic source conflict") }
        if let currentStage, stagedOperation == input.operationID { return currentStage }
        guard input.expectedPublicationVersion == publicationVersion else { throw PostgrestError(details: nil, hint: nil, code: "40001", message: "Synthetic review conflict") }
        stagedOperation = input.operationID
        let stage = SharedPublicationStage(revisionID: revision, expectedVersion: publicationVersion, status: "staged", assets: input.horses.flatMap(\.photos).map { photo in
            let id = UUID()
            return .init(photoID: photo.photoID, id: id, path: "\(workspace.uuidString.lowercased())/\(id.uuidString.lowercased()).jpg",
                digest: photo.digest, byteCount: photo.byteCount, uploaded: false)
        })
        currentStage = stage
        return stage
    }
    func upload(_ asset: SharedPublicationStage.Asset, data: Data) async throws { if uploadFails { throw URLError(.notConnectedToInternet) } }
    func finalize(_ revision: UUID) async throws -> SharedPublicationReceipt { if finalizeConflict { throw PostgrestError(details: nil, hint: nil, code: "40001", message: "Synthetic version conflict") }; if !finalized { publicationVersion += 1 }; finalized = true; return .init(revisionID: revision, version: publicationVersion, publishedAt: Date().timeIntervalSince1970) }
    func abandon(_ revision: UUID) async throws { currentStage = nil }
    func cleanup(_ workspace: UUID) async throws {}
}
private nonisolated final class ClientCompanionFixtureStorage: AuthLocalStorage, Sendable {
    private let contents = Mutex<[String: Data]>([:])
    func store(key: String, value: Data) throws { contents.withLock { $0[key] = value } }
    func retrieve(key: String) throws -> Data? { contents.withLock { $0[key] } }
    func remove(key: String) throws { contents.withLock { $0[key] = nil } }
}
private actor ClientCompanionDeletionFixture: CloudDeletionTransport {
    let account: UUID
    let workspace = UUID()
    private var operation: UUID?
    init(account: UUID) { self.account = account }
    func workspace(deviceID: UUID) async throws -> CloudDeletionWorkspace { .init(accountID: account, workspaceID: workspace) }
    func request(_ intent: CloudDeletionIntent, identityToken: Data, authorizationCode: Data,
                 challenge: AppleSignInChallenge) async throws -> CloudDeletionStatus { operation = intent.operationID; return .pending(intent.operationID) }
    func requestWithoutApple(_ intent: CloudDeletionIntent) async throws -> CloudDeletionStatus { operation = intent.operationID; return .pending(intent.operationID) }
    func status(_ intent: CloudDeletionIntent) async throws -> CloudDeletionStatus {
        operation == intent.operationID ? .complete(intent.operationID) : .notFound
    }
}
#endif
