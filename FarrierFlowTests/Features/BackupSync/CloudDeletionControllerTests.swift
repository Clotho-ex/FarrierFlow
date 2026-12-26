import Foundation
import SwiftData
import Supabase
import Testing
@testable import FarrierFlow

@Suite("Retained business after confirmed cloud deletion", .serialized)
@MainActor
struct CloudDeletionControllerTests {
    @Test
    func freshWorkspaceKeepsDeletedBusinessOfflineUntilExplicitImport() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let originalStoreURL = folder.appending(path: "Original.store")
        let originalPhotos = PhotographFileStore(applicationSupportURL: folder)
        let originalSuite = "FarrierFlow.Test.\(UUID())"
        let originalPreferences = try #require(UserDefaults(suiteName: originalSuite))
        defer { originalPreferences.removePersistentDomain(forName: originalSuite) }
        let directory = folder.appending(path: "Businesses")
        let manager = try BusinessWorkspaceManager(directory: directory, originalStoreURL: originalStoreURL,
            originalPhotos: originalPhotos, originalPreferences: originalPreferences) {
            try ModelContainerFactory.businessStore(at: originalStoreURL)
        }
        let original = manager.active.container
        let context = original.mainContext
        let profile = ModelFixtures.makeBusinessProfile(nextInvoiceNumber: 1022, in: context)
        let client = Client(name: "Original Client")
        let barn = Barn(name: "Original Barn")
        context.insert(client)
        context.insert(barn)
        let horse = Horse(name: "Original Horse", client: client, currentBarn: barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        let appointment = ModelFixtures.makeAppointment(startDate: .now, barn: barn, horses: [horse], in: context)
        let visit = ModelFixtures.makeVisit(startedAt: .now, completedAt: .now, appointment: appointment, in: context)
        let visitHorse = try #require(visit.visitHorses.first)
        visitHorse.outcomeRawValue = VisitOutcome.serviced.rawValue
        let service = ModelFixtures.makeService(in: context)
        let work = ModelFixtures.makeWorkItem(service: service, visitHorse: visitHorse, in: context)
        let invoice = ModelFixtures.makeInvoice(number: 1021, client: client, businessProfile: profile, in: context)
        let invoiceVisit = ModelFixtures.makeInvoiceVisit(invoice: invoice, sourceVisit: visit, in: context)
        _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: invoiceVisit, sourceWorkItem: work, in: context)
        let jpeg = Data([255, 216, 255, 217])
        let photo = Photograph(id: UUID(), createdAt: .now, pixelWidth: 1, pixelHeight: 1,
                               byteCount: Int64(jpeg.count), visitHorse: visitHorse)
        context.insert(photo)
        visitHorse.photographs.append(photo)
        try DomainGraphValidator.save(context)
        try originalPhotos.prepareDirectories()
        try jpeg.write(to: originalPhotos.canonicalURL(for: photo.id))
        let originalRecords = try SyncGraphCodec.capture(in: context)

        let oldStore = SyncJournalStore(container: original)
        let deletedAccount = UUID()
        let oldWorkspace = UUID()
        try oldStore.bind(accountID: deletedAccount, workspaceID: oldWorkspace, deviceID: UUID())
        let receipts = CloudDeletionReceiptStore(storage: SyncTestAuthStorage())
        let deletion = CloudDeletionController(container: original, receipts: receipts,
            transport: DeletionControllerTransport(), stopped: {})
        let backup = BackupSyncModel(deletion: deletion)
        let intent = try CloudDeletionIntent(accountID: deletedAccount, workspaceID: oldWorkspace)
        try oldStore.recordCloudDeletion(intent, status: .pending(intent.operationID))
        await deletion.resume()
        #expect(throws: BusinessWorkspaceError.self) { try manager.startSeparateBusiness(backup: backup) }
        try oldStore.recordCloudDeletion(intent, status: .complete(intent.operationID))
        await deletion.resume()
        #expect(throws: BusinessWorkspaceError.self) { try manager.startSeparateBusiness(backup: backup) }
        try deletion.finishSessionCleanup(accountID: deletedAccount)
        try manager.startSeparateBusiness(backup: backup)
        #expect(!backup.businessActive)
        #expect(try oldStore.retainedDeletion()?.completed == true)
        #expect(throws: SyncJournalStoreError.cloudAccountDeleted) { try oldStore.stage() }

        let newID = manager.active.id
        defer { manager.active.preferences.removePersistentDomain(forName: "FarrierFlow.Business.\(newID)") }
        let reopened = try BusinessWorkspaceManager(directory: directory, originalStoreURL: originalStoreURL,
            originalPhotos: originalPhotos, originalPreferences: originalPreferences) {
            throw BusinessWorkspaceError.workspaceUnavailable
        }
        #expect(reopened.active.id == newID)
        #expect(CloudAccountSession.prefersLocalOnly(in: reopened.active.preferences))
        #expect(try SyncGraphCodec.capture(in: reopened.active.container.mainContext).isEmpty)
        #expect(reopened.active.photoStore.rootURL != originalPhotos.rootURL)
        let freshStore = SyncJournalStore(container: reopened.active.container)
        #expect(try freshStore.journal() == nil)
        let authentication = DeletionSurfaceAuthentication(account: UUID())
        let freshSession = CloudAccountSession(authentication: authentication, preferences: reopened.active.preferences,
            connected: { id in try freshStore.bind(accountID: id, workspaceID: UUID(), deviceID: UUID()) }, stopped: {})
        await freshSession.restore()
        #expect(await authentication.restoreCount == 0)
        await freshSession.signIn(identityToken: Data("new-session".utf8), challenge: try AppleSignInChallenge())
        #expect(freshSession.state == .connected)
        #expect(try freshStore.stage() == nil)

        let descriptor = try #require(reopened.archives.first)
        let archive = try reopened.openArchive(descriptor)
        #expect(try SyncGraphCodec.capture(in: archive.container.mainContext) == originalRecords)
        #expect(try Data(contentsOf: archive.photoStore.canonicalURL(for: photo.id)) == jpeg)
        let export = try await reopened.exportArchive(archive)
        defer { try? FileManager.default.removeItem(at: export.deletingLastPathComponent()) }
        let exported = try JSONDecoder().decode(ArchiveExportFixture.self, from: Data(contentsOf: export))
        #expect(exported.records == originalRecords)
        #expect(exported.photos.first?.jpeg == jpeg)
        #expect(try freshStore.stage() == nil)

        let fresh = reopened.active.container.mainContext
        fresh.insert(BusinessProfile(name: "Separate Business", currencyCode: profile.currencyCode))
        try DomainGraphValidator.save(fresh)
        #expect(reopened.canImport(archive))

        let archivedJPEG = archive.photoStore.canonicalURL(for: photo.id)
        let temporarilyUnavailableJPEG = folder.appending(path: "Unavailable.jpg")
        try FileManager.default.moveItem(at: archivedJPEG, to: temporarilyUnavailableJPEG)
        await #expect(throws: BusinessWorkspaceError.photoUnavailable) {
            try await reopened.importArchive(archive)
        }
        #expect(try fresh.fetchCount(FetchDescriptor<Client>()) == 0)
        #expect(try fresh.fetchCount(FetchDescriptor<Photograph>()) == 0)
        try FileManager.default.moveItem(at: temporarilyUnavailableJPEG, to: archivedJPEG)
        try await reopened.importArchive(archive)
        let copiedClient = try #require(fresh.fetch(FetchDescriptor<Client>()).first)
        #expect(copiedClient.name == client.name && copiedClient.syncID != client.syncID)
        let copiedPhoto = try #require(fresh.fetch(FetchDescriptor<Photograph>()).first)
        #expect(copiedPhoto.id != photo.id)
        #expect(try Data(contentsOf: reopened.active.photoStore.canonicalURL(for: copiedPhoto.id)) == jpeg)
        let copiedInvoice = try #require(fresh.fetch(FetchDescriptor<Invoice>()).first)
        #expect(copiedInvoice.number == invoice.number)
        let newProfile = try #require(fresh.fetch(FetchDescriptor<BusinessProfile>()).first)
        #expect(newProfile.name == "Separate Business" && newProfile.nextInvoiceNumber == 1022)
        #expect(try freshStore.stage()?.mutations.contains { $0.id == copiedPhoto.id } == true)
        #expect(!reopened.canImport(archive))
        #expect(try SyncGraphCodec.capture(in: archive.container.mainContext) == originalRecords)
    }

    private struct ArchiveExportFixture: Decodable {
        struct Photo: Decodable { let jpeg: Data }
        let records: [SyncRecord]
        let photos: [Photo]
    }

    @Test
    func preparingAndCancellingBeforeSubmissionRetainsDataAndNeverCallsServer() async throws {
        let f = try fixture()
        _ = try f.controller.prepare(accountID: f.account)
        #expect(f.controller.isFenced)
        #expect(try f.receipts.load()?.phase == .prepared)
        try f.controller.cancelPrepared()
        #expect(!f.controller.isFenced)
        #expect(try f.receipts.load() == nil)
        #expect(await f.transport.requestCount == 0)
        #expect(try f.store.journal()?.accountID == f.account)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func queuedDeletionFencesReuploadButRetainsBusinessAndOnlyCompletionShowsComplete() async throws {
        let f = try fixture()
        _ = try f.controller.prepare(accountID: f.account)
        await f.controller.submit(identityToken: Data("fresh-token".utf8), authorizationCode: Data("fresh-code".utf8))
        #expect(f.controller.state == .pending)
        #expect(try f.receipts.load()?.phase == .queued)
        #expect(throws: SyncJournalStoreError.cloudAccountDeleted) { try f.store.stage() }
        #expect(throws: SyncJournalStoreError.cloudAccountDeleted) {
            try f.store.bind(accountID: UUID(), workspaceID: UUID(), deviceID: UUID())
        }
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
        await f.transport.setComplete()
        await f.controller.refresh()
        #expect(f.controller.state == .complete)
        #expect(try f.receipts.load() == nil)
        let reopened = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport, stopped: {})
        await reopened.resume()
        #expect(reopened.state == .complete && reopened.isFenced)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func completedReceiptDoesNotFenceANewEmptyStoreButAnAmbiguousReceiptDoes() async throws {
        let f = try fixture()
        let intent = try f.receipts.prepare(accountID: f.account, workspaceID: try #require(try f.store.journal()?.workspaceID))
        try f.store.recordCloudDeletion(intent, status: .complete(intent.operationID))
        try f.receipts.advance(intent, to: .complete)
        let fresh = try ModelContainerFactory.inMemoryTest()
        let controller = CloudDeletionController(container: fresh, receipts: f.receipts, transport: f.transport, stopped: {})
        await controller.resume()
        #expect(controller.accountNeedingSessionCleanup == f.account)
        try controller.finishSessionCleanup(accountID: f.account)
        #expect(controller.state == .localOnly && !controller.isFenced)
        #expect(try f.receipts.load() == nil)
        #expect(throws: SyncJournalStoreError.cloudAccountDeleted) { try f.store.stage() }

        let ambiguous = try f.receipts.prepare(accountID: f.account, workspaceID: intent.workspaceID)
        try f.receipts.advance(ambiguous, to: .sent)
        await controller.resume()
        #expect(controller.state == .unconfirmed && controller.isFenced)
        #expect(try f.receipts.load()?.phase == .sent)
    }

    @Test(arguments: [CloudDeletionPhase.sent, .queued])
    func survivingReceiptCanConfirmCompletionAfterReinstallWithoutOldBusinessStore(phase: CloudDeletionPhase) async throws {
        let f = try fixture()
        _ = try f.controller.prepare(accountID: f.account)
        if phase == .sent { await f.transport.loseNextReceipt() }
        await f.controller.submit(identityToken: Data("token".utf8), authorizationCode: Data("code".utf8))
        #expect(try f.receipts.load()?.phase == phase)
        await f.transport.setComplete()
        let fresh = try ModelContainerFactory.inMemoryTest()
        let controller = CloudDeletionController(container: fresh, receipts: f.receipts, transport: f.transport, stopped: {})
        await controller.resume()
        #expect(try f.receipts.load() == nil)
        try controller.finishSessionCleanup(accountID: f.account)
        #expect(!controller.isFenced && controller.state == .localOnly)
        #expect(try ModelContext(fresh).fetchCount(FetchDescriptor<FarrierFlowSchemaV6.SyncState>()) == 0)
        if phase == .queued {
            #expect(throws: SyncJournalStoreError.cloudAccountDeleted) { try f.store.stage() }
        } else {
            #expect(try f.store.journal()?.accountID == f.account)
        }
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func completionForAnotherReceiptCannotDeclareARestoredPendingBusinessComplete() async throws {
        let f = try fixture()
        let original = try CloudDeletionIntent(accountID: f.account, workspaceID: try #require(try f.store.journal()?.workspaceID))
        try f.store.recordCloudDeletion(original, status: .pending(original.operationID))
        let other = try f.receipts.prepare(accountID: UUID(), workspaceID: UUID())
        try f.receipts.advance(other, to: .sent)
        _ = try await f.transport.request(other, identityToken: Data("token".utf8),
            authorizationCode: Data("code".utf8), challenge: AppleSignInChallenge())
        await f.transport.setComplete()
        await f.controller.resume()
        #expect(f.controller.isFenced && f.controller.state == .unconfirmed)
        #expect(try f.store.retainedDeletion()?.operationID == original.operationID)
        #expect(try f.store.retainedDeletion()?.completed == false)
        #expect(try f.receipts.load() == nil)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func confirmingAnAmbiguousReceiptOnItsOriginalStorePermanentlyFencesThatBusiness() async throws {
        let f = try fixture()
        _ = try f.controller.prepare(accountID: f.account)
        await f.transport.loseNextReceipt()
        await f.controller.submit(identityToken: Data("token".utf8), authorizationCode: Data("code".utf8))
        #expect(try f.receipts.load()?.phase == .sent)
        await f.transport.setComplete()
        await f.controller.resume()
        #expect(f.controller.state == .complete && f.controller.isFenced)
        #expect(try f.receipts.load() == nil)
        #expect(throws: SyncJournalStoreError.cloudAccountDeleted) { try f.store.stage() }
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func ambiguousNetworkFailureSurvivesReopenAndNotFoundCannotResumeUploads() async throws {
        let f = try fixture()
        await f.transport.setOffline(true)
        _ = try f.controller.prepare(accountID: f.account)
        await f.controller.submit(identityToken: Data("fresh-token".utf8), authorizationCode: Data("fresh-code".utf8))
        #expect(f.controller.state == .unconfirmed && f.controller.isFenced)
        #expect(try f.receipts.load()?.phase == .sent)
        #expect(throws: CloudDeletionError.requestMayHaveBeenSent) { try f.controller.cancelPrepared() }
        await f.transport.setOffline(false)
        let reopened = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport, stopped: {})
        await reopened.resume()
        #expect(reopened.state == .unconfirmed && reopened.isFenced)
        #expect(try f.receipts.load()?.phase == .sent)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func forgedReceiptOrWrongAccountCannotCloseOrReplaceTheLocalBinding() async throws {
        let f = try fixture()
        #expect(throws: SyncJournalError.accountMismatch) { try f.controller.prepare(accountID: UUID()) }
        _ = try f.controller.prepare(accountID: f.account)
        await f.transport.forgeReceipt()
        await f.controller.submit(identityToken: Data("fresh-token".utf8), authorizationCode: Data("fresh-code".utf8))
        #expect(f.controller.state == .unconfirmed)
        #expect(try f.store.journal()?.accountID == f.account)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func foregroundResumeCannotReplaceAnInFlightDeletionWithAnUnconfirmedLookup() async throws {
        let f = try fixture()
        await f.transport.pauseRequest()
        _ = try f.controller.prepare(accountID: f.account)
        let submission = Task {
            await f.controller.submit(identityToken: Data("fresh-token".utf8), authorizationCode: Data("fresh-code".utf8))
        }
        await f.transport.waitForRequest()
        await f.controller.resume()
        #expect(f.controller.state == .submitting)
        #expect(await f.transport.statusCount == 0)
        await f.transport.resumeRequest()
        await submission.value
        #expect(f.controller.state == .pending)
    }

    @Test
    func accountCompositionChecksAmbiguousReceiptsBeforeRestoringAuthentication() async throws {
        let f = try fixture()
        let intent = try f.receipts.prepare(accountID: f.account, workspaceID: try #require(try f.store.journal()?.workspaceID))
        try f.receipts.advance(intent, to: .sent)
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        let authentication = DeletionSurfaceAuthentication(account: f.account)
        let session = CloudAccountSession(authentication: authentication, preferences: preferences, connected: { _ in }, stopped: {})
        let model = BackupSyncModel(session: session, deletion: f.controller, deletionAvailable: true)
        await model.restore()
        #expect(await authentication.restoreCount == 0)
        #expect(f.controller.state == .unconfirmed && f.controller.isFenced)
        #expect(model.prepareAppleSignIn() == nil)
    }

    @Test
    func coldDeletionRetryAuthenticatesOnlyTheBoundAccountWithoutStartingSync() async throws {
        let f = try fixture()
        let intent = try f.receipts.prepare(accountID: f.account, workspaceID: try #require(try f.store.journal()?.workspaceID))
        try f.receipts.advance(intent, to: .sent)
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        CloudAccountSession.chooseLocalOnly(in: preferences)
        var activations = 0
        let authentication = DeletionSurfaceAuthentication(account: f.account)
        let session = CloudAccountSession(authentication: authentication, preferences: preferences,
            connected: { _ in activations += 1 }, stopped: {})
        let model = BackupSyncModel(session: session, deletion: f.controller, deletionAvailable: true)
        await model.restore()
        #expect(model.accountState == .localOnly && f.controller.state == .unconfirmed)
        _ = try #require(model.prepareCloudDeletion())
        await model.completeCloudDeletion(identityToken: Data("fresh-token".utf8), authorizationCode: Data("fresh-code".utf8))
        #expect(f.controller.state == .pending)
        #expect(activations == 0)
        #expect(CloudAccountSession.prefersLocalOnly(in: preferences))
        #expect(try f.receipts.load()?.operationID == intent.operationID)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func coldRetryRejectsAnotherAppleAccountBeforeSendingDeletion() async throws {
        let f = try fixture()
        let intent = try f.receipts.prepare(accountID: f.account, workspaceID: try #require(try f.store.journal()?.workspaceID))
        try f.receipts.advance(intent, to: .sent)
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        var activations = 0
        let authentication = DeletionSurfaceAuthentication(account: UUID())
        let session = CloudAccountSession(authentication: authentication, preferences: preferences,
            connected: { _ in activations += 1 }, stopped: {})
        let model = BackupSyncModel(session: session, deletion: f.controller, deletionAvailable: true)
        await model.restore()
        _ = try #require(model.prepareCloudDeletion())
        await model.completeCloudDeletion(identityToken: Data("wrong-token".utf8), authorizationCode: Data("fresh-code".utf8))
        #expect(f.controller.isFenced && f.controller.state == .unconfirmed)
        #expect(await f.transport.requestCount == 0)
        #expect(await authentication.signOutCount == 1)
        #expect(activations == 0 && model.alert != nil)
    }

    @Test
    func nativeDeletionConsumesItsOwnChallengeAndSignsOutOnlyAfterConfirmedQueue() async throws {
        let f = try fixture()
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        let authentication = DeletionSurfaceAuthentication(account: f.account)
        let session = CloudAccountSession(authentication: authentication, preferences: preferences, connected: { _ in }, stopped: {})
        let model = BackupSyncModel(session: session, deletion: f.controller, deletionAvailable: true)
        await model.restore()
        await model.completeCloudDeletion(identityToken: Data("unsolicited".utf8), authorizationCode: Data("unsolicited".utf8))
        #expect(await f.transport.requestCount == 0)
        #expect(await authentication.signOutCount == 0)
        _ = try #require(model.prepareCloudDeletion())
        await model.completeCloudDeletion(identityToken: Data("fresh-token".utf8), authorizationCode: Data("fresh-code".utf8))
        #expect(f.controller.state == .pending)
        #expect(model.accountState == .localOnly)
        #expect(await authentication.signOutCount == 1)
        #expect(CloudAccountSession.prefersLocalOnly(in: preferences))
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    private func fixture() throws -> (container: ModelContainer, account: UUID, receipts: CloudDeletionReceiptStore,
                                     store: SyncJournalStore, transport: DeletionControllerTransport,
                                     controller: CloudDeletionController, graph: [SyncRecord]) {
        let container = try ModelContainerFactory.inMemoryTest()
        container.mainContext.insert(Client(name: "Keep My Business"))
        try container.mainContext.save()
        let account = UUID(), workspace = UUID()
        let store = SyncJournalStore(container: container)
        try store.bind(accountID: account, workspaceID: workspace, deviceID: UUID())
        let receipts = CloudDeletionReceiptStore(storage: SyncTestAuthStorage())
        let transport = DeletionControllerTransport()
        let controller = CloudDeletionController(container: container, receipts: receipts, transport: transport, stopped: {})
        return (container, account, receipts, store, transport, controller,
                try SyncGraphCodec.capture(in: ModelContext(container)))
    }

    @Test
    func manualDeletionUsesTheExistingSessionAndRetainsLocalBusiness() async throws {
        let f = try fixture()
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        let authentication = DeletionSurfaceAuthentication(account: f.account)
        let session = CloudAccountSession(authentication: authentication, preferences: preferences, connected: { _ in }, stopped: {})
        let model = BackupSyncModel(session: session, deletion: f.controller, deletionAvailable: true)
        await model.restore()
        await model.completeCloudDeletionWithoutApple()
        #expect(f.controller.state == .pending && f.controller.isFenced)
        #expect(await authentication.signInCount == 0)
        #expect(await authentication.signOutCount == 1)
        #expect(try f.receipts.load()?.phase == .queued)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }

    @Test
    func deletionBeforeFirstSyncBindsOnlyTheVerifiedOwnerAndRetainsLocalRecords() async throws {
        let container = try ModelContainerFactory.inMemoryTest()
        container.mainContext.insert(Client(name: "Never Uploaded"))
        try container.mainContext.save()
        let graph = try SyncGraphCodec.capture(in: ModelContext(container))
        let account = UUID(), workspace = UUID()
        let transport = DeletionControllerTransport()
        await transport.setWorkspace(accountID: account, workspaceID: workspace)
        let receipts = CloudDeletionReceiptStore(storage: SyncTestAuthStorage())
        var stops = 0
        let controller = CloudDeletionController(container: container, receipts: receipts, transport: transport, stopped: { stops += 1 })
        try await controller.prepareWorkspace(accountID: account, deviceID: UUID())
        #expect(stops == 0)
        let store = SyncJournalStore(container: container)
        #expect(try store.journal()?.workspaceID == workspace)
        #expect(try store.journal()?.baseline.isEmpty == true)
        #expect(await transport.requestCount == 0)
        _ = try controller.prepare(accountID: account)
        #expect(stops == 1)
        await controller.submitWithoutApple()
        #expect(controller.state == .pending && controller.isFenced)
        #expect(try SyncGraphCodec.capture(in: ModelContext(container)) == graph)
    }

    @Test
    func foreignDeletionContextCannotBindAnEmptyLocalStore() async throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let transport = DeletionControllerTransport()
        await transport.setWorkspace(accountID: UUID(), workspaceID: UUID())
        let controller = CloudDeletionController(container: container,
            receipts: CloudDeletionReceiptStore(storage: SyncTestAuthStorage()), transport: transport, stopped: {})
        await #expect(throws: SyncJournalError.accountMismatch) {
            try await controller.prepareWorkspace(accountID: UUID(), deviceID: UUID())
        }
        #expect(try SyncJournalStore(container: container).journal() == nil)
        #expect(controller.intent == nil)
    }

    @Test
    func anAmbiguousReceiptCanRetryOnANewStoreWithoutReplacingItsOperation() async throws {
        let f = try fixture()
        let workspace = try #require(try f.store.journal()?.workspaceID)
        let original = try f.receipts.prepare(accountID: f.account, workspaceID: workspace)
        try f.receipts.advance(original, to: .sent)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let fresh = try ModelContainerFactory.inMemoryTest()
        let controller = CloudDeletionController(container: fresh, receipts: f.receipts, transport: f.transport, stopped: {})
        await controller.resume()
        try await controller.prepareWorkspace(accountID: f.account, deviceID: UUID())
        _ = try controller.prepare(accountID: f.account)
        await controller.submitWithoutApple()
        #expect(controller.state == .pending)
        #expect(try f.receipts.load()?.operationID == original.operationID)
    }

    @Test
    func cancellingWorkspacePreparationRejectsItsLateResponseBeforeLocalBinding() async throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let transport = DeletionControllerTransport()
        let account = UUID()
        await transport.setWorkspace(accountID: account, workspaceID: UUID())
        let controller = CloudDeletionController(container: container,
            receipts: CloudDeletionReceiptStore(storage: SyncTestAuthStorage()), transport: transport, stopped: {})
        await transport.whenWorkspaceResolved { controller.cancelWorkspacePreparation() }
        await #expect(throws: CancellationError.self) {
            try await controller.prepareWorkspace(accountID: account, deviceID: UUID())
        }
        #expect(try SyncJournalStore(container: container).journal() == nil)
    }

    @Test
    func observedSignOutCancelsDeletionLookupWithoutBindingOrPresentingAStaleError() async throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let transport = DeletionControllerTransport()
        let account = UUID()
        await transport.setWorkspace(accountID: account, workspaceID: UUID())
        let controller = CloudDeletionController(container: container,
            receipts: CloudDeletionReceiptStore(storage: SyncTestAuthStorage()), transport: transport, stopped: {})
        let name = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: name))
        defer { preferences.removePersistentDomain(forName: name) }
        let session = CloudAccountSession(authentication: DeletionSurfaceAuthentication(account: account),
            preferences: preferences, connected: { _ in }, stopped: {})
        let model = BackupSyncModel(session: session, deletion: controller, deletionAvailable: true)
        await model.restore()
        await transport.whenWorkspaceResolved { model.sessionWasInvalidated() }
        #expect(await model.beginCloudDeletion() == false)
        #expect(model.accountState == .localOnly && !model.isBusy)
        #expect(model.alert == nil)
        #expect(try SyncJournalStore(container: container).journal() == nil)
    }
}

private actor DeletionSurfaceAuthentication: CloudAccountAuthentication {
    let account: UUID
    private(set) var restoreCount = 0
    private(set) var signOutCount = 0
    private(set) var signInCount = 0
    init(account: UUID) { self.account = account }
    func currentAccountID() async throws -> UUID { restoreCount += 1; return account }
    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async throws -> UUID { signInCount += 1; return account }
    func signOut() async throws { signOutCount += 1 }
}

private actor DeletionControllerTransport: CloudDeletionTransport {
    private var context: CloudDeletionWorkspace?
    private var contextResolved: (@MainActor @Sendable () -> Void)?
    func whenWorkspaceResolved(_ action: @escaping @MainActor @Sendable () -> Void) { contextResolved = action }
    func setWorkspace(accountID: UUID, workspaceID: UUID) { context = .init(accountID: accountID, workspaceID: workspaceID) }
    func workspace(deviceID: UUID) async throws -> CloudDeletionWorkspace {
        guard let context else { throw CloudDeletionError.unavailable }
        await contextResolved?()
        return context
    }
    func requestWithoutApple(_ intent: CloudDeletionIntent) async throws -> CloudDeletionStatus {
        try await request(intent, identityToken: Data(), authorizationCode: Data(), challenge: AppleSignInChallenge())
    }
    private var offline = false
    private var complete = false
    private var forged = false
    private var accepted: UUID?
    private var pause = false
    private var loseReceipt = false
    private var paused: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private(set) var requestCount = 0
    private(set) var statusCount = 0
    func request(_ intent: CloudDeletionIntent, identityToken: Data, authorizationCode: Data,
                 challenge: AppleSignInChallenge) async throws -> CloudDeletionStatus {
        requestCount += 1
        if pause {
            pause = false
            await withCheckedContinuation { continuation in
                paused = continuation; started?.resume(); started = nil
            }
        }
        if offline { throw URLError(.networkConnectionLost) }
        if forged { return .pending(UUID()) }
        accepted = intent.operationID
        if loseReceipt { loseReceipt = false; throw URLError(.networkConnectionLost) }
        return .pending(intent.operationID)
    }
    func status(_ intent: CloudDeletionIntent) async throws -> CloudDeletionStatus {
        statusCount += 1
        if offline { throw URLError(.notConnectedToInternet) }
        guard accepted == intent.operationID else { return .notFound }
        return complete ? .complete(intent.operationID) : .pending(intent.operationID)
    }
    func setOffline(_ value: Bool) { offline = value }
    func setComplete() { complete = true }
    func loseNextReceipt() { loseReceipt = true }
    func forgeReceipt() { forged = true }
    func pauseRequest() { pause = true }
    func waitForRequest() async {
        if paused != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func resumeRequest() { paused?.resume(); paused = nil }
}

extension CloudDeletionControllerTests {
    @Test
    func clientDeletionDoesNotBindOrAlterAnotherFarrierJournal() async throws {
        let f = try fixture()
        let original = try f.store.journal()
        let account = UUID(), workspace = UUID()
        await f.transport.setWorkspace(accountID: account, workspaceID: workspace)
        let controller = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport,
            usesBusinessJournal: false, stopped: {})
        try await controller.prepareWorkspace(accountID: account)
        _ = try controller.prepare(accountID: account)
        #expect(try f.store.journal() == original)
        await controller.submitWithoutApple()
        #expect(controller.state == .pending)
        #expect(try f.store.journal() == original)
        await f.transport.setComplete()
        await controller.refresh()
        #expect(controller.state == .complete)
        #expect(try f.receipts.load() == nil)
        try controller.finishSessionCleanup(accountID: account)
        try controller.resetClientCompletion()
        #expect(controller.state == .localOnly)
        #expect(throws: CloudDeletionError.invalidPhase) { try controller.prepare(accountID: UUID()) }
        #expect(try f.store.journal() == original)
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }
    @Test
    func cancellingClientDeletionAfterColdStartRestoresTheLibrary() async throws {
        let f = try fixture()
        let workspace = try #require(try f.store.journal()?.workspaceID)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let deletion = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport,
            usesBusinessJournal: false, stopped: {})
        try await deletion.prepareWorkspace(accountID: f.account)
        _ = try deletion.prepare(accountID: f.account)
        let name = "ClientDeletionCancel-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(),
            authentication: ClientCompanionFixtureAuthentication(), deletion: deletion)
        model.activate()
        await model.foreground()
        #expect(!model.isConnected && deletion.isFenced)
        await model.cancelPreparedDeletion()
        #expect(!deletion.isFenced && model.isConnected && !model.feed.horses.isEmpty)
    }
    @Test(arguments: [false, true])
    func clientLateDeletionConfirmationClearsStoredSessionAcrossRelaunch(complete: Bool) async throws {
        let f = try fixture()
        let workspace = try #require(try f.store.journal()?.workspaceID)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let deletion = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport,
            usesBusinessJournal: false, stopped: {})
        try await deletion.prepareWorkspace(accountID: f.account); _ = try deletion.prepare(accountID: f.account)
        await f.transport.loseNextReceipt(); await deletion.submitWithoutApple()
        #expect(deletion.state == .unconfirmed)
        if complete { await f.transport.setComplete() }
        let reopened = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport,
            usesBusinessJournal: false, stopped: {})
        let name = "LateClientDeletion-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let authentication = DeletionSurfaceAuthentication(account: f.account)
        let model = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: authentication, deletion: reopened)
        model.activate(); await model.foreground()
        #expect(model.session?.accountID == nil)
        #expect(await authentication.signOutCount == 1)
        #expect(defaults.bool(forKey: "clientCompanion.explicitlySignedOut"))
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }
    @Test(arguments: [true, false])
    func lateClientDeletionClearsOnlyMatchingPeerSessions(matching: Bool) async throws {
        let f = try fixture(); let workspace = try #require(try f.store.journal()?.workspaceID)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let deletion = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport, usesBusinessJournal: false, stopped: {})
        try await deletion.prepareWorkspace(accountID: f.account); _ = try deletion.prepare(accountID: f.account)
        await f.transport.loseNextReceipt(); await deletion.submitWithoutApple(); await f.transport.setComplete()
        let name = "PeerClientDeletion-\(UUID())"; let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let peerID = matching ? f.account : UUID(), peerAuth = DeletionSurfaceAuthentication(account: peerID)
        let peerSession = CloudAccountSession(authentication: peerAuth, preferences: defaults, connected: { _ in }, stopped: {})
        let peer = BackupSyncModel(session: peerSession, preferences: defaults); await peer.restore()
        let client = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: DeletionSurfaceAuthentication(account: f.account), deletion: deletion)
        client.deletionPeerCleanup = { id in await peer.clearDeletedAccountSession(id) }
        client.activate(); await client.foreground()
        #expect(peerSession.accountID == (matching ? nil : peerID))
        #expect(await peerAuth.signOutCount == (matching ? 1 : 0))
        #expect(try f.receipts.pendingSessionCleanup() == nil && client.session?.accountID == nil)
    }
    @Test
    func confirmedDeletionCleanupIdentitySurvivesRetiredReceiptAndRelaunch() async throws {
        let f = try fixture(); let workspace = try #require(try f.store.journal()?.workspaceID)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let controller = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport, usesBusinessJournal: false, stopped: {})
        try await controller.prepareWorkspace(accountID: f.account); _ = try controller.prepare(accountID: f.account)
        await controller.submitWithoutApple(); await f.transport.setComplete(); await controller.refresh()
        #expect(try f.receipts.load() == nil)
        #expect(try f.receipts.pendingSessionCleanup() == f.account)
        let reopened = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport, usesBusinessJournal: false, stopped: {})
        let name = "DurableCleanup-\(UUID())"; let defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let model = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: DeletionSurfaceAuthentication(account: f.account), deletion: reopened)
        model.deletionPeerCleanup = { _ in false }; model.activate(); await model.foreground()
        #expect(reopened.isFenced && reopened.accountNeedingSessionCleanup == f.account)
        model.deletionPeerCleanup = { _ in true }; await model.recoverDeletion()
        #expect(try f.receipts.pendingSessionCleanup() == nil && !reopened.isFenced)
    }
    @Test
    func farrierStartupRecoversClientDeletionBeforeActivatingBusinessAuthentication() async throws {
        let f = try fixture(); let workspace = try #require(try f.store.journal()?.workspaceID)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let clientDeletion = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport, usesBusinessJournal: false, stopped: {})
        try await clientDeletion.prepareWorkspace(accountID: f.account); _ = try clientDeletion.prepare(accountID: f.account)
        await f.transport.loseNextReceipt(); await clientDeletion.submitWithoutApple(); await f.transport.setComplete()
        let name = "PeerStartup-\(UUID())"; let defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let ownerAuth = DeletionSurfaceAuthentication(account: f.account)
        var activations = 0
        let ownerSession = CloudAccountSession(authentication: ownerAuth, preferences: defaults, connected: { _ in activations += 1 }, stopped: {})
        let owner = BackupSyncModel(session: ownerSession, preferences: defaults)
        let client = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: DeletionSurfaceAuthentication(account: f.account), deletion: clientDeletion)
        client.deletionPeerCleanup = { id in await owner.clearDeletedAccountSession(id) }
        owner.recoverPeerDeletion = { await client.recoverDeletion() }
        await owner.restore()
        #expect(activations == 0 && ownerSession.accountID == nil)
        #expect(await ownerAuth.signOutCount == 1)
        #expect(try f.receipts.pendingSessionCleanup() == nil)
    }
    @Test(arguments: [true, false])
    func clientStartupRecoversFarrierDeletionWithoutClearingAnotherIdentity(matching: Bool) async throws {
        let f = try fixture()
        _ = try f.controller.prepare(accountID: f.account)
        await f.transport.loseNextReceipt(); await f.controller.submitWithoutApple(); await f.transport.setComplete()
        let name = "OwnerLateCleanup-\(UUID())"; let defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let ownerAuth = DeletionSurfaceAuthentication(account: f.account)
        let ownerSession = CloudAccountSession(authentication: ownerAuth, preferences: defaults, connected: { _ in Issue.record("Deleted owner must not activate business sync") }, stopped: {})
        let owner = BackupSyncModel(session: ownerSession, preferences: defaults, deletion: f.controller, deletionAvailable: true)
        let clientID = matching ? f.account : UUID(), clientAuth = DeletionSurfaceAuthentication(account: clientID)
        let client = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: clientAuth)
        owner.deletionPeerCleanup = { id in await client.clearDeletedAccountSession(id) }
        client.recoverPeerDeletion = { await owner.refreshCloudDeletion() }
        client.activate(); await client.foreground()
        let ownerSignOuts = await ownerAuth.signOutCount
        #expect(ownerSession.accountID == nil && ownerSignOuts == 1)
        #expect(client.session?.accountID == (matching ? nil : clientID))
        #expect(await clientAuth.signOutCount == (matching ? 1 : 0))
        #expect(try f.receipts.pendingSessionCleanup() == nil)
    }
    @Test
    func clientDeletionForSameIdentityFencesExistingFarrierBackup() async throws {
        let f = try fixture()
        let workspace = try #require(try f.store.journal()?.workspaceID)
        await f.transport.setWorkspace(accountID: f.account, workspaceID: workspace)
        let controller = CloudDeletionController(container: f.container, receipts: f.receipts, transport: f.transport,
            usesBusinessJournal: false, stopped: {})
        try await controller.prepareWorkspace(accountID: f.account)
        _ = try controller.prepare(accountID: f.account)
        await controller.submitWithoutApple()
        #expect(controller.state == .pending)
        #expect(throws: SyncJournalStoreError.cloudAccountDeleted) { try f.store.stage() }
        #expect(try SyncGraphCodec.capture(in: ModelContext(f.container)) == f.graph)
    }
}
