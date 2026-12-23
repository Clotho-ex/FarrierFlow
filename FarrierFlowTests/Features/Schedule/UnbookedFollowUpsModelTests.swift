import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Unbooked follow-ups", .serialized)
@MainActor
struct UnbookedFollowUpsModelTests {
    @Test(arguments: [-20, -1, 0, 7, 8])
    func includesOverdueAndSevenCalendarDaysAhead(offset: Int) throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: offset)
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.rows.map(\.id) == (offset <= 7 ? [horse.persistentModelID] : []))
        #expect(!model.hasLoadFailure)
    }

    @Test
    func notServicedDoesNotResetLastActualServiceAndLatestServiceWins() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: -30)
        try graph.complete(horse, daysAgo: 40, serviced: true)
        try graph.complete(horse, daysAgo: 1, serviced: false)
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        let row = try #require(model.rows.first)
        #expect(row.reference.service.startedAt == graph.day(-40))
        #expect(row.suggestedStart == graph.day(2))
    }

    @Test(arguments: [-10, 3])
    func excludesUnfinishedBookingsEvenInThePast(offset: Int) throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 0)
        _ = ModelFixtures.makeAppointment(startDate: graph.day(offset), barn: graph.barn,
            horses: [horse], in: graph.context)
        try DomainGraphValidator.save(graph.context)
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.rows.isEmpty)
    }

    @Test(arguments: [0, -1, Int.max])
    func skipsUnusableIntervals(interval: Int) throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 0)
        horse.appointmentIntervalWeeks = interval
        try graph.context.save()
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.rows.isEmpty)
        #expect(!model.hasLoadFailure)
    }

    @Test
    func followsCurrentLocationAndCurrentIntervalWithoutWritingRecords() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 8)
        let moved = Barn(name: "New Barn")
        graph.context.insert(moved)
        horse.currentBarn = moved
        horse.appointmentIntervalWeeks = 4
        try DomainGraphValidator.save(graph.context)
        let count = try graph.context.fetchCount(FetchDescriptor<Appointment>())
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.rows.first?.barnName == "New Barn")
        #expect(model.rows.first?.reference.intervalWeeks == 4)
        #expect(try graph.context.fetchCount(FetchDescriptor<Appointment>()) == count)
    }

    @Test
    func seedIsEditableAndSavingRemovesHorseFromFollowUps() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 3)
        let model = UnbookedFollowUpsModel()
        let seed = try #require(model.makeSeed(for: horse.persistentModelID, in: graph.context,
            now: graph.now, calendar: graph.calendar))
        #expect(seed.horseIDs == [horse.persistentModelID])
        #expect(seed.startDate == graph.day(3))
        let editor = AppointmentEditorModel(seed: seed, now: graph.now, calendar: graph.calendar)
        editor.load(in: graph.context)
        editor.draft.startDate = graph.day(9)
        let savedID = try #require(editor.save(in: graph.context))
        let fresh = ModelContext(graph.container)
        let saved = try #require(try fresh.existingModel(Appointment.self, for: savedID))
        #expect(saved.startDate == graph.day(9))
        #expect(saved.appointmentHorses.count == 1)
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.rows.isEmpty)
    }

    @Test
    func deletingAnAppointmentBookedFromASuggestionDoesNotBringTheSuggestionBack() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: -3)
        let suite = "follow-up-booked-\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let workflow = AppWorkflowActions(preferences: preferences)
        let model = UnbookedFollowUpsModel()
        let seed = try #require(model.makeSeed(for: horse.persistentModelID, in: graph.context,
            now: graph.now, calendar: graph.calendar))
        let editor = AppointmentEditorModel(seed: seed, now: graph.now, calendar: graph.calendar)
        editor.load(in: graph.context)
        let id = try #require(editor.save(in: graph.context, onFollowUpBooked: workflow.dismissUnbookedFollowUp))
        let appointment = try #require(try graph.context.existingModel(Appointment.self, for: id))
        try RecordDeletionRules.delete(appointment, in: graph.context)
        let reopened = AppWorkflowActions(preferences: preferences)
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar,
            excluding: reopened.dismissedUnbookedFollowUps)
        #expect(model.rows.isEmpty)

        try graph.complete(horse, daysAgo: 38, serviced: true)
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar,
            excluding: reopened.dismissedUnbookedFollowUps)
        #expect(model.rows.map(\.id) == [horse.persistentModelID])
    }

    @Test(arguments: ["booking", "pastBooking", "interval", "service", "location", "work"])
    func rechecksChangesFromAnotherContextAtSelectionAndFinalSave(change: String) throws {
        let directory = try TemporaryStoreFixtures.makeDirectory(prefix: "UnbookedRace-")
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try ModelContainerFactory.persistentStoreTest(at: directory.appending(path: "test.store"))
        let graph = try Graph(container: container)
        let horse = try graph.horse(dueInDays: 3)
        let model = UnbookedFollowUpsModel()
        let seed = try #require(model.makeSeed(for: horse.persistentModelID, in: graph.context,
            now: graph.now, calendar: graph.calendar))
        let editor = AppointmentEditorModel(seed: seed, now: graph.now, calendar: graph.calendar)
        editor.load(in: graph.context)
        editor.draft.notes = "Keep this draft"
        let other = ModelContext(container)
        let currentHorse = try #require(try other.existingModel(Horse.self, for: horse.persistentModelID))
        let currentBarn = try #require(currentHorse.currentBarn)
        switch change {
        case "booking", "pastBooking", "work":
            let appointment = ModelFixtures.makeAppointment(
                startDate: graph.day(change == "pastBooking" ? -1 : 1),
                barn: currentBarn, horses: [currentHorse], in: other)
            if change == "work" {
                _ = ModelFixtures.makeVisit(startedAt: graph.now, appointment: appointment, in: other)
                try RecordDeletionRules.delete(appointment, in: other)
            }
        case "interval": currentHorse.appointmentIntervalWeeks = 4
        case "service":
            let appointment = ModelFixtures.makeAppointment(startDate: graph.day(-1),
                barn: currentBarn, horses: [currentHorse], in: other)
            let visit = ModelFixtures.makeVisit(startedAt: graph.day(-1), completedAt: graph.now,
                appointment: appointment, in: other)
            let member = try #require(visit.visitHorses.first)
            member.outcomeRawValue = "serviced"
            let service = try #require(try other.existingModel(Service.self, for: graph.service.persistentModelID))
            _ = ModelFixtures.makeWorkItem(service: service, visitHorse: member, in: other)
        default:
            let newBarn = Barn(name: "Moved Barn")
            other.insert(newBarn)
            currentHorse.currentBarn = newBarn
        }
        try DomainGraphValidator.save(other)
        let count = try other.fetchCount(FetchDescriptor<Appointment>())
        #expect(editor.save(in: graph.context) == nil)
        #expect(editor.alert?.title == "Review This Follow-up")
        #expect(editor.draft.notes == "Keep this draft")
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Appointment>()) == count)
        let freshSeed = model.makeSeed(for: horse.persistentModelID, in: graph.context,
            now: graph.now, calendar: graph.calendar)
        if change == "interval" || change == "location" {
            #expect(freshSeed != nil)
            #expect(freshSeed?.unbookedFollowUp != seed.unbookedFollowUp)
        } else {
            #expect(freshSeed == nil)
            #expect(model.alert?.title == "Follow-up Unavailable")
        }
    }

    @Test
    func restoredPersistentStoreRebuildsSuggestionsWithoutReminderState() throws {
        let directory = try TemporaryStoreFixtures.makeDirectory(prefix: "UnbookedRestore-")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "test.store")
        var now: Date = .distantPast
        var calendar = Calendar(identifier: .gregorian)
        do {
            let graph = try Graph(container: ModelContainerFactory.persistentStoreTest(at: url))
            _ = try graph.horse(dueInDays: -2)
            now = graph.now
            calendar = graph.calendar
        }
        let restored = try ModelContainerFactory.persistentStoreTest(at: url)
        let model = UnbookedFollowUpsModel()
        model.load(in: restored.mainContext, now: now, calendar: calendar)
        #expect(model.rows.map(\.horseName) == ["Milo"])
    }

    @Test
    func sourceWithoutScheduleAndMissingHistoryAreHandled() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 0)
        let appointment = try #require(horse.appointmentHorses.first?.appointment)
        try RecordDeletionRules.delete(appointment, in: graph.context)
        let unknown = Horse(name: "Unknown", client: graph.client, currentBarn: graph.barn)
        graph.context.insert(unknown)
        try DomainGraphValidator.save(graph.context)
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.rows.map(\.id) == [horse.persistentModelID])
    }

    @Test
    func invalidCompletedWorkShowsUnavailableRatherThanZeroFollowUps() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 0)
        let visit = try #require(horse.visitHorses.first?.visit)
        visit.completedAt = visit.startedAt.addingTimeInterval(-1)
        try graph.context.save()
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        #expect(model.hasLoadFailure)
        #expect(model.rows.isEmpty)
    }

    @Test
    func actualWorkDayAndAppointmentClockDefineTheSuggestion() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 3)
        let visit = try #require(horse.visitHorses.first?.visit)
        let appointment = try #require(visit.appointment)
        appointment.startDate = try #require(graph.calendar.date(bySettingHour: 9, minute: 30, second: 0,
            of: graph.day(-10)))
        visit.completedAt = graph.now
        try DomainGraphValidator.save(graph.context)
        let model = UnbookedFollowUpsModel()
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar)
        let row = try #require(model.rows.first)
        #expect(graph.calendar.isDate(row.suggestedStart, inSameDayAs: graph.day(3)))
        #expect(graph.calendar.component(.hour, from: row.suggestedStart) == 9)
        #expect(graph.calendar.component(.minute, from: row.suggestedStart) == 30)
    }

    @Test
    func deselectingTheSourceHorseKeepsOrdinaryManualBookingAvailable() throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: 0)
        let otherHorse = Horse(name: "Other Horse", client: graph.client, currentBarn: graph.barn)
        graph.context.insert(otherHorse)
        try DomainGraphValidator.save(graph.context)
        let model = UnbookedFollowUpsModel()
        let seed = try #require(model.makeSeed(for: horse.persistentModelID, in: graph.context,
            now: graph.now, calendar: graph.calendar))
        let editor = AppointmentEditorModel(seed: seed, now: graph.now, calendar: graph.calendar)
        editor.load(in: graph.context)
        editor.toggleHorse(horse.persistentModelID)
        editor.toggleHorse(otherHorse.persistentModelID)
        _ = ModelFixtures.makeAppointment(barn: graph.barn, horses: [horse], in: graph.context)
        try DomainGraphValidator.save(graph.context)
        #expect(editor.save(in: graph.context) != nil)
    }

    @Test(arguments: [-2, 0, 3])
    func pastStartAdjustmentRetainsOriginalDateWithoutDependingOnEditorClock(dueInDays: Int) throws {
        let graph = try Graph()
        let horse = try graph.horse(dueInDays: dueInDays)
        let model = UnbookedFollowUpsModel()
        let seed = try #require(model.makeSeed(for: horse.persistentModelID, in: graph.context,
            now: graph.now, calendar: graph.calendar))
        let expectedOriginal = dueInDays <= 0 ? graph.day(dueInDays) : nil
        #expect(seed.originalSuggestedStart == expectedOriginal)
        let editor = AppointmentEditorModel(seed: seed, now: graph.day(30), calendar: graph.calendar)
        editor.load(in: graph.context)
        #expect(editor.originalFollowUpSuggestion == expectedOriginal)
        editor.draft.startDate = graph.day(10)
        editor.load(in: graph.context)
        #expect(editor.originalFollowUpSuggestion == expectedOriginal)
        editor.toggleHorse(horse.persistentModelID)
        #expect(editor.originalFollowUpSuggestion == nil)
        editor.toggleHorse(horse.persistentModelID)
        #expect(editor.originalFollowUpSuggestion == expectedOriginal)
    }

    @MainActor
    private final class Graph {
        let container: ModelContainer
        let context: ModelContext
        let calendar: Calendar
        let now: Date
        let barn: Barn
        let client: Client
        let service: Service

        init(container: ModelContainer? = nil) throws {
            self.container = try container ?? ModelContainerFactory.inMemoryTest()
            context = ModelContext(self.container)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
            self.calendar = calendar
            now = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 29, hour: 12)))
            barn = Barn(name: "North Field")
            client = Client(name: "Alex Carter")
            context.insert(barn)
            context.insert(client)
            service = ModelFixtures.makeService(in: context)
        }

        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) ?? now
        }

        func horse(dueInDays: Int) throws -> Horse {
            let horse = Horse(name: "Milo", client: client, currentBarn: barn)
            context.insert(horse)
            try complete(horse, daysAgo: 42 - dueInDays, serviced: true)
            return horse
        }

        func complete(_ horse: Horse, daysAgo: Int, serviced: Bool) throws {
            let appointment = ModelFixtures.makeAppointment(startDate: day(-daysAgo), barn: graphBarn(horse),
                horses: [horse], in: context)
            let visit = ModelFixtures.makeVisit(startedAt: day(-daysAgo),
                completedAt: day(-daysAgo).addingTimeInterval(3600), appointment: appointment, in: context)
            let member = try #require(visit.visitHorses.first)
            member.outcomeRawValue = serviced ? "serviced" : "notServiced"
            if serviced { _ = ModelFixtures.makeWorkItem(service: service, visitHorse: member, in: context) }
            try DomainGraphValidator.save(context)
        }

        private func graphBarn(_ horse: Horse) -> Barn { horse.currentBarn ?? barn }
    }
}
