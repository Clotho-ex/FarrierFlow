import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Client sharing readiness", .serialized)
@MainActor
struct ClientSharingReadinessTests {
    @Test
    func missingBackupShowsUnavailableWithoutRequestingSetup() async throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let client = Client(name: "Nora Ellis")
        container.mainContext.insert(client)
        try DomainGraphValidator.save(container.mainContext)
        for backup in [nil, BackupSyncModel()] as [BackupSyncModel?] {
            let model = ClientSharingModel()
            await model.load(client.persistentModelID, in: container, backup: backup)
            #expect(model.readiness == .backupUnavailable)
            #expect(!model.available && model.current == nil)
            #expect(model.message?.contains("remain on this iPhone") == true)
        }
    }
}
