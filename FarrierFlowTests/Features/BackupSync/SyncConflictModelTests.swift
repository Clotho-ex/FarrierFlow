import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Explicit sync conflict review", .serialized)
@MainActor
struct SyncConflictModelTests {
    @Test
    func alreadyAppliedLocalDeletionStillRequiresAndCanConfirmDeferredCursor() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Before")
        context.insert(client)
        try context.save()
        let account = UUID(), workspace = UUID()
        let store = SyncJournalStore(container: container)
        try store.bind(accountID: account, workspaceID: workspace, deviceID: UUID())
        let initial = try #require(try store.stage())
        try store.acknowledge(operationID: initial.operationID, revision: 1)
        try store.receive(.init(workspaceID: workspace, revision: 1, mutations: initial.mutations))
        let id = try #require(client.syncID)
        let deletion = SyncRemoteTransaction(workspaceID: workspace, revision: 2, mutations: [
            .init(id: id, kind: .client, expectedRevision: 1, record: nil)
        ])
        try store.update { $0.deferredRemote = deletion }
        context.delete(client)
        try context.save()
        let model = SyncConflictModel(container: container)
        try model.load(accountID: account)
        #expect(model.conflicts.isEmpty && !model.needsInvoiceRecovery)
        #expect(try store.journal()?.cursor == 1)
        try model.resolve([:], accountID: account)
        #expect(try store.journal()?.cursor == 2)
        #expect(try store.journal()?.deferredRemote == nil)
        #expect(try store.stage() == nil)
    }

    @Test(arguments: [SyncConflictChoice.keepIPhone, .useCloud])
    func deferredHorseMoveShowsBothLocationsAndCanKeepThePhoneAppointment(choice: SyncConflictChoice) throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Client"), barnA = Barn(name: "Barn A"), barnB = Barn(name: "Barn B")
        context.insert(client)
        context.insert(barnA)
        context.insert(barnB)
        let horse = ModelFixtures.makeHorse(client: client, barn: barnA)
        context.insert(horse)
        client.horses.append(horse)
        barnA.horses.append(horse)
        try context.save()
        let account = UUID(), workspace = UUID()
        let store = SyncJournalStore(container: container)
        try store.bind(accountID: account, workspaceID: workspace, deviceID: UUID())
        let initial = try #require(try store.stage())
        try store.acknowledge(operationID: initial.operationID, revision: 1)
        try store.receive(.init(workspaceID: workspace, revision: 1, mutations: initial.mutations))
        let horseID = try #require(horse.syncID), barnBID = try #require(barnB.syncID)
        let base = try #require(try store.journal()?.baseline.first(where: { $0.id == horseID }))
        var fields = base.fields
        fields["currentBarn"] = .string(barnBID.uuidString.lowercased())
        let move = SyncRemoteTransaction(workspaceID: workspace, revision: 2, mutations: [
            .init(id: horseID, kind: .horse, expectedRevision: 1,
                record: .init(id: horseID, kind: .horse, fields: fields))
        ])
        let appointment = ModelFixtures.makeAppointment(barn: barnA, horses: [horse], in: context)
        client.notes = "Independent local note"
        try context.save()
        let before = try SyncGraphCodec.capture(in: context)
        #expect(throws: SyncJournalError.unresolvedConflicts) { try store.receive(move) }
        #expect(try store.journal()?.cursor == 1)
        #expect(try SyncGraphCodec.capture(in: context) == before)
        let model = SyncConflictModel(container: container)
        try model.load(accountID: account)
        #expect(!model.needsInvoiceRecovery)
        #expect(model.conflicts.map(\.id) == [horseID])
        let conflict = try #require(model.conflicts.first)
        #expect(model.changedFields(in: conflict) == ["currentBarn"])
        #expect(model.value(in: conflict, field: "currentBarn", cloud: false, locale: .current) == "Barn A")
        #expect(model.value(in: conflict, field: "currentBarn", cloud: true, locale: .current) == "Barn B")
        if choice == .keepIPhone {
            try model.resolve([horseID: .keepIPhone], accountID: account)
            #expect(try SyncGraphCodec.capture(in: ModelContext(container)) == before)
            #expect(try store.journal()?.deferredRemote == nil)
            #expect(try store.journal()?.cursor == 2)
            let next = try #require(try store.stage())
            #expect(next.mutations.first(where: { $0.id == horseID })?.expectedRevision == 2)
            #expect(next.mutations.first(where: { $0.id == horseID })?.record?.fields["currentBarn"] ==
                .string(try #require(barnA.syncID).uuidString.lowercased()))
            return
        }
        #expect(throws: DomainGraphViolation.horseOutsideAppointmentBarn) {
            try model.resolve([horseID: .useCloud], accountID: account)
        }
        let issue = try #require(model.locationIssues.first)
        #expect(model.locationIssues.count == 1)
        #expect(issue.horse == horse.name)
        #expect(issue.appointment.contains("Barn A"))
        #expect(issue.choiceIDs == [horseID])
        #expect(try SyncGraphCodec.capture(in: context) == before)
        #expect(try store.journal()?.deferredRemote == move)
        #expect(try store.journal()?.cursor == 1)
        try RecordDeletionRules.delete(appointment, in: context)
        try model.load(accountID: account)
        try model.resolve([horseID: .useCloud], accountID: account)
        #expect(horse.currentBarn?.syncID == barnBID)
        #expect(client.notes == "Independent local note")
        #expect(try store.journal()?.deferredRemote == nil)
        #expect(try store.journal()?.cursor == 2)
        let next = try #require(try store.stage())
        #expect(next.mutations.count == 1 && next.mutations.first?.id == client.syncID)
    }

    @Test
    func keepingIPhoneResolvesRelatedAppointmentAndLaterChangesInOneReview() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Client"), phoneBarn = Barn(name: "Phone Barn"), cloudBarn = Barn(name: "Cloud Barn")
        context.insert(client)
        context.insert(phoneBarn)
        context.insert(cloudBarn)
        let horse = ModelFixtures.makeHorse(client: client, barn: phoneBarn)
        context.insert(horse)
        client.horses.append(horse)
        phoneBarn.horses.append(horse)
        let appointment = ModelFixtures.makeAppointment(barn: phoneBarn, horses: [horse], in: context)
        try DomainGraphValidator.save(context)

        let account = UUID(), workspace = UUID(), store = SyncJournalStore(container: container)
        try store.bind(accountID: account, workspaceID: workspace, deviceID: UUID())
        let initial = try #require(try store.stage())
        try store.acknowledge(operationID: initial.operationID, revision: 1)
        try store.receive(.init(workspaceID: workspace, revision: 1, mutations: initial.mutations))
        let baseline = try #require(try store.journal()?.baseline)
        let horseID = try #require(horse.syncID), appointmentID = try #require(appointment.syncID)
        let barnID = try #require(cloudBarn.syncID), clientID = try #require(client.syncID)
        var horseFields = try #require(baseline.first { $0.id == horseID }).fields
        var appointmentFields = try #require(baseline.first { $0.id == appointmentID }).fields
        horseFields["currentBarn"] = .string(barnID.uuidString.lowercased())
        horseFields["safetyNotes"] = .string("Cloud safety note")
        appointmentFields["barn"] = .string(barnID.uuidString.lowercased())
        appointmentFields["notes"] = .string("Cloud arrival note")
        horse.safetyNotes = "Phone safety note"
        try DomainGraphValidator.save(context)
        let move = SyncRemoteTransaction(workspaceID: workspace, revision: 2, mutations: [
            .init(id: horseID, kind: .horse, expectedRevision: 1,
                  record: .init(id: horseID, kind: .horse, fields: horseFields)),
            .init(id: appointmentID, kind: .appointment, expectedRevision: 1,
                  record: .init(id: appointmentID, kind: .appointment, fields: appointmentFields)),
        ])
        var clientFields = try #require(baseline.first { $0.id == clientID }).fields
        clientFields["notes"] = .string("Independent cloud note")
        let later = SyncRemoteTransaction(workspaceID: workspace, revision: 3, mutations: [
            .init(id: clientID, kind: .client, expectedRevision: 1,
                  record: .init(id: clientID, kind: .client, fields: clientFields)),
        ])
        #expect(throws: SyncJournalError.unresolvedConflicts) { try store.receive([move, later]) }
        #expect(try store.journal()?.deferredTransactions == [move, later])
        let model = SyncConflictModel(container: container)
        try model.load(accountID: account)
        #expect(model.conflicts.map(\.id) == [horseID])
        try model.resolve([horseID: .keepIPhone], accountID: account)
        #expect(try store.journal()?.cursor == 3)
        #expect(try store.journal()?.deferredTransactions.isEmpty == true)
        #expect(appointment.barn?.syncID == phoneBarn.syncID)
        #expect(horse.currentBarn?.syncID == phoneBarn.syncID)
        #expect(horse.safetyNotes == "Phone safety note")
        #expect(appointment.notes == "Cloud arrival note")
        #expect(client.notes == "Independent cloud note")
        let batch = try #require(try store.stage())
        #expect(Set(batch.mutations.map(\.id)) == [horseID, appointmentID])
        #expect(batch.mutations.allSatisfy { $0.record != nil && $0.expectedRevision == 2 })
    }

    @Test
    func deferredAppointmentCascadeCanUseCloudWithoutLosingUnrelatedLocalEdits() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Original client")
        let barn = Barn(name: "Stable")
        context.insert(client)
        context.insert(barn)
        let horse = ModelFixtures.makeHorse(client: client, barn: barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        let appointment = ModelFixtures.makeAppointment(barn: barn, horses: [horse], in: context)
        try context.save()
        let account = UUID(), workspace = UUID()
        let store = SyncJournalStore(container: container)
        try store.bind(accountID: account, workspaceID: workspace, deviceID: UUID())
        let batch = try #require(try store.stage())
        try store.acknowledge(operationID: batch.operationID, revision: 1)
        try store.receive(.init(workspaceID: workspace, revision: 1, mutations: batch.mutations))
        let appointmentID = try #require(appointment.syncID)
        let membershipID = try #require(appointment.appointmentHorses.first?.syncID)
        appointment.notes = "Edited offline"
        client.notes = "Unrelated local note"
        try context.save()
        let before = try SyncGraphCodec.capture(in: context)
        let deletion = SyncRemoteTransaction(workspaceID: workspace, revision: 2, mutations: [
            .init(id: appointmentID, kind: .appointment, expectedRevision: 1, record: nil),
            .init(id: membershipID, kind: .appointmentHorse, expectedRevision: 1, record: nil)
        ])
        #expect(throws: SyncJournalError.unresolvedConflicts) { try store.receive(deletion) }
        #expect(try SyncGraphCodec.capture(in: context) == before)
        let model = SyncConflictModel(container: container)
        try model.load(accountID: account)
        #expect(model.conflicts.map(\.id) == [appointmentID])
        try model.resolve([appointmentID: .useCloud], accountID: account)
        #expect(try context.fetchCount(FetchDescriptor<Appointment>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<AppointmentHorse>()) == 0)
        #expect(client.notes == "Unrelated local note")
        #expect(try store.journal()?.cursor == 2)
        #expect(try store.journal()?.deferredRemote == nil)
        #expect(try store.journal()?.conflicts.isEmpty == true)
        let next = try #require(try store.stage())
        #expect(next.mutations.count == 1 && next.mutations.first?.id == client.syncID)
        #expect(next.mutations.first?.record?.fields["notes"] == .string("Unrelated local note"))
    }

    @Test(arguments: [false, true])
    func reviewShowsTheCurrentLocalChoiceAfterAConflictWasRecorded(deleted: Bool) throws {
        let fixture = try makeFixture()
        if deleted { fixture.container.mainContext.delete(fixture.client) }
        else { fixture.client.name = "Latest saved edit" }
        try fixture.container.mainContext.save()
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        let conflict = try #require(model.conflicts.first)
        #expect(conflict.local?.fields["name"] == (deleted ? nil : .string("Latest saved edit")))
        try model.resolve([fixture.id: .keepIPhone], accountID: fixture.account)
        let current = try SyncGraphCodec.capture(in: ModelContext(fixture.container))
        #expect(current.first { $0.id == fixture.id }?.fields["name"] == (deleted ? nil : .string("Latest saved edit")))
    }

    @Test
    func alreadyMatchingCopiesCanAcknowledgeTheConflictWithoutAChoice() throws {
        let fixture = try makeFixture()
        fixture.client.name = "Cloud name"
        try fixture.container.mainContext.save()
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        #expect(model.conflicts.isEmpty)
        #expect(model.hasPendingReview)
        try model.resolve([:], accountID: fixture.account)
        #expect(!model.hasPendingReview)
        #expect(try fixture.store.journal()?.conflicts.isEmpty == true)
        #expect(try fixture.store.stage() == nil)
    }

    @Test
    func choosingCloudUpdatesTheSameObjectAndKeepsIndependentLookalikes() throws {
        let fixture = try makeFixture()
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        #expect(model.conflicts.count == 1)
        try model.resolve([fixture.id: .useCloud], accountID: fixture.account)
        #expect(fixture.client.name == "Cloud name")
        #expect(try fixture.store.journal()?.conflicts.isEmpty == true)
        #expect(try ModelContext(fixture.container).fetchCount(FetchDescriptor<Client>()) == 2)
        #expect(try fixture.store.stage() == nil)
    }

    @Test
    func choosingIPhoneKeepsTheLatestReviewedValueAndStagesAgainstCloudRevision() throws {
        let fixture = try makeFixture()
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        try model.resolve([fixture.id: .keepIPhone], accountID: fixture.account)
        #expect(fixture.client.name == "iPhone name")
        let next = try #require(try fixture.store.stage())
        #expect(next.mutations.first?.expectedRevision == 2)
        #expect(next.mutations.first?.record?.fields["name"] == .string("iPhone name"))
    }

    @Test
    func changedSinceReviewAndWrongAccountCannotApplyAChoice() throws {
        let fixture = try makeFixture()
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        #expect(throws: SyncJournalError.accountMismatch) {
            try model.resolve([fixture.id: .useCloud], accountID: UUID())
        }
        fixture.client.name = "Saved after review opened"
        try fixture.container.mainContext.save()
        #expect(throws: SyncConflictResolutionError.changedSinceReview) {
            try model.resolve([fixture.id: .useCloud], accountID: fixture.account)
        }
        #expect(fixture.client.name == "Saved after review opened")
        #expect(try fixture.store.journal()?.conflicts.count == 1)
        let previous = model.conflicts
        let choices: [UUID: SyncConflictChoice] = [fixture.id: .useCloud]
        #expect(model.unchangedChoices(choices, from: previous) == choices)
        try model.load(accountID: fixture.account)
        #expect(model.unchangedChoices(choices, from: previous).isEmpty)
    }

    @Test
    func choicesMustBeCompleteAndUnsavedDraftCannotBeOverwritten() throws {
        let fixture = try makeFixture()
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        #expect(throws: SyncConflictResolutionError.incompleteChoices) {
            try model.resolve([:], accountID: fixture.account)
        }
        fixture.client.name = "Unsaved editor"
        #expect(throws: SyncGraphError.unsavedChanges) {
            try model.resolve([fixture.id: .useCloud], accountID: fixture.account)
        }
        #expect(fixture.client.name == "Unsaved editor")
        #expect(try fixture.store.journal()?.conflicts.count == 1)
        fixture.container.mainContext.rollback()
    }

    @Test
    func deletedCloudUUIDCannotBeResurrectedByKeepIPhone() throws {
        let fixture = try makeFixture(remoteDeletion: true)
        let model = SyncConflictModel(container: fixture.container)
        try model.load(accountID: fixture.account)
        #expect(throws: SyncConflictResolutionError.deletedIdentity) {
            try model.resolve([fixture.id: .keepIPhone], accountID: fixture.account)
        }
        #expect(try fixture.store.journal()?.conflicts.count == 1)
        try model.resolve([fixture.id: .useCloud], accountID: fixture.account)
        #expect(try ModelContext(fixture.container).fetchCount(FetchDescriptor<Client>()) == 1)
        #expect(try fixture.store.journal()?.conflicts.isEmpty == true)
    }

    private func makeFixture(remoteDeletion: Bool = false) throws -> Fixture {
        let container = try ModelContainerFactory.inMemoryTest()
        let client = Client(name: "Original")
        let lookalike = Client(name: "Cloud name")
        container.mainContext.insert(client)
        container.mainContext.insert(lookalike)
        try container.mainContext.save()
        let account = UUID(), workspace = UUID()
        let store = SyncJournalStore(container: container)
        try store.bind(accountID: account, workspaceID: workspace, deviceID: UUID())
        let initial = try #require(try store.stage())
        try store.acknowledge(operationID: initial.operationID, revision: 1)
        try store.receive(.init(workspaceID: workspace, revision: 1, mutations: initial.mutations))
        let id = try #require(client.syncID)
        let original = try #require(try store.journal()?.baseline.first { $0.id == id })
        var fields = original.fields
        fields["name"] = .string("Cloud name")
        let remote = SyncRecord(id: id, kind: .client, fields: fields)
        client.name = "iPhone name"
        try container.mainContext.save()
        try store.receive(.init(workspaceID: workspace, revision: 2, mutations: [
            .init(id: id, kind: .client, expectedRevision: 1, record: remoteDeletion ? nil : remote)
        ]))
        return .init(container: container, store: store, client: client, id: id, account: account)
    }

    private struct Fixture {
        let container: ModelContainer
        let store: SyncJournalStore
        let client: Client
        let id: UUID
        let account: UUID
    }
}
