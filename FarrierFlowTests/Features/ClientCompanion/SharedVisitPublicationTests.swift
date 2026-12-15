import Foundation
import ImageIO
import UniformTypeIdentifiers
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Reviewed client publications", .serialized) @MainActor
struct SharedVisitPublicationTests {
    @Test func projectionUsesSelectedSyncIdentitiesAndExcludesPrivateFields() throws {
        let f = try Fixture()
        defer { f.remove() }
        let request = try #require(f.model.request)
        let journal = try f.journal()
        let input = try SharedVisitPublicationProjection.make(request, connection: UUID(), expectedPublicationVersion: 0, journal: journal,
            derivatives: [:], in: f.container, operationID: UUID())
        let text = String(decoding: try JSONEncoder().encode(input), as: UTF8.self)
        #expect(input.horses.count == 2)
        #expect(input.horses.allSatisfy { $0.note == nil && $0.photos.isEmpty })
        for secret in ["workNotes", "safetyNotes", "amountMinorUnits", "email", "phone", "Front feet", "OTHER_HORSE_NOTE", "CLIENT_SECRET"] {
            #expect(!text.contains(secret))
        }
        let otherClients = journal.baseline.filter { $0.kind == .client && $0.id != f.client.syncID }
        #expect(otherClients.allSatisfy { input.expectedRevisions[$0.id.uuidString.lowercased()] == nil })
        let selectedMembers = try request.selectedHorses().map(\.id)
        let workIDs = try ModelContext(f.container).fetch(FetchDescriptor<VisitHorse>()).filter { selectedMembers.contains($0.persistentModelID) }
            .flatMap(\.workItems).compactMap(\.syncID)
        #expect(workIDs.allSatisfy { input.expectedRevisions[$0.uuidString.lowercased()] != nil })
    }
    @Test func someoneElseCannotPublishToAnAccount() throws {
        let f = try Fixture()
        defer { f.remove() }
        f.model.selectRecipient(.other)
        f.model.selectHorse(try #require(f.model.availableHorses.first), selected: true)
        let request = try #require(f.model.request)
        #expect(throws: ClientSharingError.invalidResponse) {
            try SharedVisitPublicationProjection.make(request, connection: UUID(), expectedPublicationVersion: 0, journal: f.journal(), derivatives: [:],
                in: f.container, operationID: UUID())
        }
    }
    @Test func derivativeCopiesPixelsAndKeepsOriginalBytesUntouched() throws {
        let f = try Fixture()
        defer { f.remove() }
        let journal = try f.journal()
        let photo = try #require(journal.baseline.first { $0.kind == .photograph })
        let original = try Data(contentsOf: f.library.fileStore.canonicalURL(for: photo.id))
        let originalSource = try #require(CGImageSourceCreateWithData(original as CFData, nil))
        let annotated = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(annotated, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImageFromSource(destination, originalSource, 0, [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.0, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "SOURCE_PRIVATE_MARKER"]
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        var fields = photo.fields; fields["byteCount"] = .integer(Int64(annotated.length))
        let annotatedRecord = SyncRecord(id: photo.id, kind: .photograph, fields: fields)
        let derivative = try SharedPhotoDerivative.make(id: photo.id, data: annotated as Data, record: annotatedRecord)
        #expect(derivative.manifest.pixelWidth <= 2048 && derivative.manifest.pixelHeight <= 2048)
        let source = try #require(CGImageSourceCreateWithData(derivative.data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect((properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment] == nil)
        #expect(try Data(contentsOf: f.library.fileStore.canonicalURL(for: photo.id)) == original)
        #expect(throws: SyncPhotoPayloadError.corruptPhoto) { try SharedPhotoDerivative.make(id: photo.id, data: Data(repeating: 0, count: original.count), record: photo) }
    }
    @Test func missingReviewedRevisionRequiresSync() throws {
        let f = try Fixture()
        defer { f.remove() }
        let empty = SyncJournal(accountID: UUID(), workspaceID: UUID(), deviceID: UUID())
        #expect(throws: ClientSharingError.syncRequired) {
            try SharedVisitPublicationProjection.make(try #require(f.model.request), connection: UUID(), expectedPublicationVersion: 0, journal: empty,
                derivatives: [:], in: f.container, operationID: UUID())
        }
    }

    @Test func unavailableBackupAndUnconnectedClientsHaveDistinctReasons() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let request = try #require(f.model.request)
        let model = SharedVisitPublicationModel()
        await model.load(request, in: f.container, backup: nil)
        #expect(model.availability == .backupUnavailable && model.destination == nil)

        let backup = BackupSyncModel()
        backup.sharingFixture = try f.access()
        try await f.transport.revoke(f.transport.connection)
        await model.load(request, in: f.container, backup: backup)
        #expect(model.availability == .clientDisconnected && model.destination == nil)

        let journal = try f.journal()
        _ = try await f.transport.invite(workspace: journal.workspaceID, client: try #require(f.client.syncID), horses: [])
        await model.load(request, in: f.container, backup: backup)
        #expect(model.availability == .invitationPending && model.destination == nil)
    }

    @Test func retryRechecksTransientFailureAndRestoresVerifiedDestination() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let request = try #require(f.model.request)
        let backup = BackupSyncModel()
        backup.sharingFixture = try f.access()
        let model = SharedVisitPublicationModel()
        await f.transport.failNextCapabilityCheck()
        await model.load(request, in: f.container, backup: backup)
        #expect(model.availability == .retry && model.destination == nil)
        await model.load(request, in: f.container, backup: backup)
        let connection = await f.transport.connection
        #expect(model.availability == .ready && model.destination?.id == connection)
    }

    @Test func publicationReportsSuccessOnlyAfterFinalize() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let access = try f.access()
        let backup = BackupSyncModel()
        backup.sharingFixture = access
        let model = SharedVisitPublicationModel()
        let request = try #require(f.model.request)
        await model.load(request, in: f.container, backup: backup)
        #expect(model.destination != nil && !model.published)
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        #expect(model.published)
        #expect(await f.transport.finalized)
    }
    @Test func failedPhotoUploadStaysPrivateAndRetryUsesTheSameRevision() async throws {
        let f = try Fixture()
        defer { f.remove() }
        let horse = try #require(f.model.availableHorses.first { $0.name == "Milo" })
        let photo = try #require(horse.photographs.first)
        f.model.includePhoto(photo.id, for: horse.id, included: true)
        let request = try #require(f.model.request)
        let backup = BackupSyncModel(); backup.sharingFixture = try f.access()
        let model = SharedVisitPublicationModel()
        await model.load(request, in: f.container, backup: backup)
        await f.transport.setUploadFailure(true)
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        let finalizedAfterFailure = await f.transport.finalized
        #expect(!model.published && !finalizedAfterFailure)
        let revision = await f.transport.currentStage?.revisionID
        #expect(revision != nil)
        await f.transport.setUploadFailure(false)
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        let finalizedAfterRetry = await f.transport.finalized
        #expect(model.published && finalizedAfterRetry)
        #expect(await f.transport.currentStage?.revisionID == revision)
    }
    @Test func unreadableStoredDerivativeNeverFinalizesPublication() async throws {
        let f = try Fixture(); defer { f.remove() }
        let horse = try #require(f.model.availableHorses.first { $0.name == "Milo" })
        f.model.includePhoto(try #require(horse.photographs.first).id, for: horse.id, included: true)
        let request = try #require(f.model.request)
        let backup = BackupSyncModel(); backup.sharingFixture = try f.access()
        let model = SharedVisitPublicationModel(); await model.load(request, in: f.container, backup: backup)
        await f.transport.setVerificationFailure(true)
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        #expect(!model.published)
        #expect(!(await f.transport.finalized))
    }
    @Test(arguments: [true, false]) func definitiveConflictsRequireReviewRatherThanRepeatingTheOperation(stage: Bool) async throws {
        let f = try Fixture(); defer { f.remove() }
        let request = try #require(f.model.request)
        let backup = BackupSyncModel(); backup.sharingFixture = try f.access()
        let model = SharedVisitPublicationModel(); await model.load(request, in: f.container, backup: backup)
        if stage { await f.transport.setStageConflict(true) } else { await f.transport.setFinalizeConflict(true) }
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        let calls = await f.transport.stageCalls
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        #expect(!model.published)
        #expect(await f.transport.stageCalls == calls)
    }
    @Test func anotherDeviceChangingPublicationAfterReviewRequiresFreshReview() async throws {
        let f = try Fixture(); defer { f.remove() }
        let backup = BackupSyncModel(); backup.sharingFixture = try f.access()
        let model = SharedVisitPublicationModel(); let request = try #require(f.model.request)
        await model.load(request, in: f.container, backup: backup)
        await f.transport.advancePublicationVersion()
        await model.publish(request, in: f.container, library: f.library, backup: backup, now: f.now, locale: .init(identifier: "en_US"))
        #expect(model.needsReview && !model.published)
        #expect(!(await f.transport.finalized))
    }
    @MainActor private struct Fixture {
        let container: ModelContainer
        let library: PhotographLibrary
        let directory: URL
        let client: Client
        let model: ClientVisitSummaryModel
        let now = Date()
        let transport: ClientCompanionFixtureTransport
        init() throws {
            container = try ModelContainerFactory.inMemoryTest()
            directory = FileManager.default.temporaryDirectory.appending(path: "SharedPublicationTests-\(UUID())")
            let photos = directory.appending(path: "Photos")
            try UITestFixtures.seed(.visitSummary, in: container, photographRootURL: photos, now: now)
            library = PhotographLibrary(container: container, fileStore: .init(rootURL: photos), protectedDataAvailable: { true })
            let context = ModelContext(container)
            client = try #require(try context.fetch(FetchDescriptor<Client>()).first { $0.name == "Alex Carter" })
            let visit = try #require(try context.fetch(FetchDescriptor<Visit>()).first)
            model = ClientVisitSummaryModel(visitID: visit.persistentModelID)
            model.load(in: container, library: library, now: now, locale: .init(identifier: "en_US"))
            model.selectRecipient(.client(client.persistentModelID))
            transport = try ClientCompanionFixtureTransport(records: SyncGraphCodec.capture(in: context))
        }
        func journal() throws -> SyncJournal {
            var journal = SyncJournal(accountID: UUID(), workspaceID: UUID(), deviceID: UUID())
            let records = try SyncGraphCodec.capture(in: ModelContext(container))
            if let batch = try journal.stage(records) { try journal.acknowledge(operationID: batch.operationID, revision: 1) }
            return journal
        }
        func access() throws -> FarrierSharingAccess { .init(journal: try journal(), transport: transport) }
        func remove() { do { try FileManager.default.removeItem(at: directory) } catch { Issue.record("Fixture cleanup failed") } }
    }
}
