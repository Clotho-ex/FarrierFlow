import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Work Notes V7 persistence", .serialized)
@MainActor
struct WorkNoteFormattingMigrationTests {
    @Test(arguments: [false, true])
    func v6NotesSurviveMigrationAndFormattingReopens(asArchive: Bool) throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FarrierFlow-Work-Notes-Migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "business.store")
        let visitID = UUID()
        let visitHorseID = UUID()
        let note = "Inspect left heel."
        let enteredText = "  \(note) "
        let enteredFormatting = try #require(WorkNoteFormatting.data(for: enteredText, spans: [
            .init(location: 2, length: 7, bold: true, italic: true, underline: true)
        ]))
        let savedFormatting = try #require(WorkNoteFormatting.data(for: note, spans: [
            .init(location: 0, length: 7, bold: true, italic: true, underline: true)
        ]))

        try autoreleasepool {
            try seedLegacyVisit(at: url, visitID: visitID, visitHorseID: visitHorseID, note: note)
        }
        try autoreleasepool {
            let container = try asArchive ? ModelContainerFactory.archiveStore(at: url)
                : ModelContainerFactory.businessStore(at: url)
            #expect(container.configurations.first?.allowsSave == !asArchive)
            let context = container.mainContext
            let visit = try #require(context.fetch(FetchDescriptor<Visit>()).first)
            let horse = try #require(visit.visitHorses.first)
            #expect(visit.syncID == visitID)
            #expect(horse.syncID == visitHorseID)
            #expect(horse.workNotes == note)
            #expect(horse.workNoteFormatting == nil)
            guard !asArchive else { return }

            let model = VisitEditorModel(visitID: visit.persistentModelID, in: container)
            model.load()
            model.setWorkNotes(note, formatting: savedFormatting, for: horse.persistentModelID)
            #expect(model.isDirty)
            model.setWorkNotes(enteredText, formatting: enteredFormatting, for: horse.persistentModelID)
            #expect(model.saveProgress())
            #expect(!model.isDirty)
            #expect(model.draft?.horses.first?.workNotes == note)
            #expect(model.draft?.horses.first?.workNoteFormatting == savedFormatting)
        }
        if asArchive {
            try autoreleasepool {
                let container = try ModelContainerFactory.archiveStore(at: url)
                #expect(container.configurations.first?.allowsSave == false)
                #expect(!container.mainContext.autosaveEnabled)
                let members = try container.mainContext.fetch(FetchDescriptor<VisitHorse>())
                #expect(members.first?.workNotes == note)
            }
            return
        }

        try autoreleasepool {
            let container = try ModelContainerFactory.businessStore(at: url)
            let context = container.mainContext
            let visit = try #require(context.fetch(FetchDescriptor<Visit>()).first)
            let membership = try #require(visit.visitHorses.first)
            #expect(membership.workNotes == note)
            #expect(membership.workNoteFormatting == savedFormatting)
            let original = try SyncGraphCodec.capture(in: context)
            let record = try #require(original.first { $0.id == visitHorseID })
            #expect(record.fields["workNotes"] == .string(note))
            #expect(Set(record.fields.keys) == ["outcomeRawValue", "workNotes", "visit", "horse"])

            try SyncGraphCodec.apply(original, in: context)
            #expect(membership.workNoteFormatting == savedFormatting)
            let updatedNote = "Recheck next visit."
            var fields = record.fields
            fields["workNotes"] = .string(updatedNote)
            let replacement = SyncRecord(id: record.id, kind: record.kind, fields: fields)
            try SyncGraphCodec.apply(original.map { $0.id == visitHorseID ? replacement : $0 }, in: context)
            #expect(membership.workNotes == updatedNote)
            #expect(membership.workNoteFormatting == nil)
        }
    }

    @Test
    func openingUnreadableArchiveLeavesItsContentsInPlace() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "FarrierFlow-Unreadable-Archive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "business.store")
        let contents = Data("Invalid archive".utf8)
        try contents.write(to: url)
        #expect(throws: (any Error).self) {
            _ = try ModelContainerFactory.archiveStore(at: url)
        }
        #expect(try Data(contentsOf: url) == contents)
    }

    private func seedLegacyVisit(at url: URL, visitID: UUID, visitHorseID: UUID, note: String) throws {
        typealias Legacy = FarrierFlowSchemaV6
        let schema = Schema(versionedSchema: Legacy.self)
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext
        let client = Legacy.Client(name: "Pat")
        let barn = Legacy.Barn(name: "Stable")
        let horse = Legacy.Horse(name: "Milo", client: client, currentBarn: barn)
        let visit = Legacy.Visit(syncID: visitID, startedAt: Date(timeIntervalSinceReferenceDate: 100),
                                 serviceLocationNameSnapshot: "Stable", appointment: nil, barn: barn)
        let membership = Legacy.VisitHorse(syncID: visitHorseID, workNotes: note, visit: visit, horse: horse)
        context.insert(client)
        context.insert(barn)
        context.insert(horse)
        context.insert(visit)
        context.insert(membership)
        client.horses = [horse]
        barn.horses = [horse]
        barn.visits = [visit]
        horse.visitHorses = [membership]
        visit.visitHorses = [membership]
        try context.save()
    }
}
