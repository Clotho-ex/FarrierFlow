import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Schedule model")
@MainActor
struct ScheduleModelTests {
    @Test
    func retainsIncompletePastAppointmentsAndGroupsChronologically() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = try #require(calendar.date(
            from: DateComponents(year: 2026, month: 3, day: 8, hour: 15)
        ))
        let boundary = calendar.startOfDay(for: now)
        let barn = Barn(name: "North Field")
        let client = Client(name: "Alex")
        context.insert(barn)
        context.insert(client)
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        for offset in [-1.0, 0, 3_600, 90_000] {
            _ = ModelFixtures.makeAppointment(
                startDate: boundary.addingTimeInterval(offset),
                barn: barn,
                horses: [horse],
                in: context
            )
        }
        try context.save()

        let model = ScheduleModel()
        model.load(in: context, now: now, calendar: calendar)

        #expect(model.sections.count == 3)
        #expect(model.sections.flatMap(\.appointments).count == 4)
        #expect(model.sections[0].appointments.map(\.startDate).isSorted())
        #expect(model.sections[0].dayStart < boundary)
        #expect(model.sections[1].dayStart == boundary)
        #expect(model.reviewSections.flatMap(\.appointments).count == 1)
        #expect(model.reviewCount == 1)
        let past = try #require(model.reviewSections.first?.appointments.first)
        #expect(String(localized: past.summary.state.title) == "Needs review")
        #expect(model.currentSections.flatMap(\.appointments).count == 3)
    }

    @Test
    func appointmentStaysVisibleAcrossMidnightUntilExplicitlyResolved() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let barn = Barn(name: "North Field")
        let client = Client(name: "Alex")
        context.insert(barn)
        context.insert(client)
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(horse)
        let appointment = ModelFixtures.makeAppointment(
            startDate: today, barn: barn, horses: [horse], in: context
        )
        try DomainGraphValidator.save(context)
        let appointmentID = appointment.persistentModelID
        let model = ScheduleModel()

        model.load(in: context, now: today, calendar: calendar)
        #expect(model.sections.flatMap(\.appointments).map(\.id) == [appointmentID])
        #expect(model.reviewSections.isEmpty)
        model.load(in: context, now: tomorrow, calendar: calendar)
        #expect(model.sections.flatMap(\.appointments).map(\.id) == [appointmentID])
        #expect(model.sections.first?.appointments.first?.summary.state == .needsReview)
        #expect(appointment.visit == nil)
        #expect(model.reviewSections.flatMap(\.appointments).map(\.id) == [appointmentID])
        #expect(model.currentSections.isEmpty)

        try RecordDeletionRules.delete(appointment, in: context)
        model.load(in: context, now: tomorrow, calendar: calendar)
        #expect(model.sections.isEmpty)
    }

    @Test
    func pastWorkUsesPlannedServiceFilterAndLeavesReviewAfterReschedulingOrCompletion() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: now))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        let client = Client(name: "Alex")
        let barn = Barn(name: "North Field")
        context.insert(client)
        context.insert(barn)
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(horse)
        let service = ModelFixtures.makeService(name: "Trim", in: context)
        let planned = ModelFixtures.makeAppointment(startDate: yesterday, barn: barn, horses: [horse], in: context)
        planned.appointmentHorses.first?.plannedService = service
        let active = ModelFixtures.makeAppointment(startDate: yesterday, barn: barn, horses: [horse], in: context)
        active.appointmentHorses.first?.plannedService = service
        let visit = ModelFixtures.makeVisit(startedAt: yesterday, appointment: active, in: context)
        let future = ModelFixtures.makeAppointment(startDate: tomorrow, barn: barn, horses: [horse], in: context)
        try DomainGraphValidator.save(context)
        let model = ScheduleModel()
        model.load(in: context, now: now, calendar: calendar)
        #expect(model.currentSections.flatMap(\.appointments).map(\.id) == [future.persistentModelID])
        model.applyServiceFilter(service.persistentModelID)
        #expect(Set(model.reviewSections.flatMap(\.appointments).map(\.id)) == [planned.persistentModelID, active.persistentModelID])
        #expect(Set(model.reviewSections.flatMap(\.appointments).map(\.summary.state)) == [.needsReview, .inProgress])
        #expect(model.reviewCount == 2)
        #expect(model.currentSections.isEmpty)
        #expect(model.services.map(\.id) == [service.persistentModelID])

        let editor = AppointmentEditorModel(appointment: planned)
        editor.load(in: context)
        editor.draft.startDate = tomorrow
        #expect(editor.save(in: context) == planned.persistentModelID)
        let member = try #require(visit.visitHorses.first)
        member.outcomeRawValue = VisitOutcome.notServiced.rawValue
        visit.completedAt = now
        try DomainGraphValidator.save(context)
        model.applyServiceFilter(nil)
        #expect(model.reviewCount == 2)
        #expect(model.currentSections.flatMap(\.appointments).map(\.id) == [future.persistentModelID])
        model.load(in: context, now: now, calendar: calendar)
        #expect(model.reviewSections.isEmpty)
        #expect(model.reviewCount == 0)
        #expect(Set(model.currentSections.flatMap(\.appointments).map(\.id)) == [planned.persistentModelID, future.persistentModelID])
        model.load(in: context, now: now, calendar: calendar, scope: .completed)
        #expect(model.reviewSections.isEmpty)
        #expect(model.currentSections.flatMap(\.appointments).map(\.id) == [active.persistentModelID])
    }

    @Test
    func reviewProjectionSurvivesPersistentStoreReopening() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Review.store")
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let pastDate = now.addingTimeInterval(-172_800)
        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: url)
            let context = container.mainContext
            let client = Client(name: "Alex")
            let barn = Barn(name: "North Field")
            context.insert(client)
            context.insert(barn)
            let horse = Horse(name: "Milo", client: client, currentBarn: barn)
            context.insert(horse)
            _ = ModelFixtures.makeAppointment(startDate: pastDate, barn: barn, horses: [horse], in: context)
            try DomainGraphValidator.save(context)
        }
        let reopened = try ModelContainerFactory.persistentStoreTest(at: url)
        let model = ScheduleModel()
        model.load(in: reopened.mainContext, now: now, calendar: Calendar(identifier: .gregorian))
        #expect(model.alert == nil)
        #expect(model.currentSections.isEmpty)
        let row = try #require(model.reviewSections.first?.appointments.first)
        #expect(row.startDate == pastDate)
        #expect(row.summary.barnName == "North Field")
        #expect(row.summary.state == .needsReview)
    }
    @Test
    func freshVisitStateSeparatesTabsAndFiltersByActualCompletedServices() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let client = Client(name: "Alex")
        let barn = Barn(name: "North Field")
        context.insert(client)
        context.insert(barn)
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(horse)
        let planned = ModelFixtures.makeService(name: "Planned Trim", in: context)
        let performed = ModelFixtures.makeService(name: "Actual Work", in: context)
        let appointment = ModelFixtures.makeAppointment(startDate: now, barn: barn, horses: [horse], in: context)
        appointment.appointmentHorses.first?.plannedService = planned
        let future = ModelFixtures.makeAppointment(startDate: now.addingTimeInterval(86_400), barn: barn, horses: [horse], in: context)
        horse.defaultService = planned
        try DomainGraphValidator.save(context)
        let model = ScheduleModel()
        model.load(in: context, now: now, calendar: calendar)
        #expect(model.sections.flatMap(\.appointments).count == 2)
        #expect(appointment.visit == nil)

        let writer = ModelContext(container)
        let freshAppointment = try #require(try writer.existingModel(Appointment.self, for: appointment.persistentModelID))
        let visit = ModelFixtures.makeVisit(startedAt: now, completedAt: now.addingTimeInterval(1800), appointment: freshAppointment, in: writer)
        let member = try #require(visit.visitHorses.first)
        member.outcomeRawValue = VisitOutcome.serviced.rawValue
        let service = try #require(try writer.existingModel(Service.self, for: performed.persistentModelID))
        _ = ModelFixtures.makeWorkItem(service: service, visitHorse: member, in: writer)
        try DomainGraphValidator.save(writer)

        model.load(in: context, now: now, calendar: calendar, scope: .completed)
        let rows = model.sections.flatMap(\.appointments)
        #expect(rows.count == 1)
        #expect(rows.first?.summary.state == .completed)
        #expect(rows.first?.summary.plannedServices == nil)
        #expect(model.services.map(\.id) == [performed.persistentModelID])
        model.load(in: context, now: now, calendar: calendar, scope: .completed, serviceID: planned.persistentModelID)
        #expect(model.sections.isEmpty)
        model.load(in: context, now: now, calendar: calendar, scope: .completed, serviceID: performed.persistentModelID)
        #expect(model.sections.flatMap(\.appointments).count == 1)
        model.load(in: context, now: now, calendar: calendar, scope: .scheduled, serviceID: planned.persistentModelID)
        #expect(model.sections.flatMap(\.appointments).map(\.id) == [future.persistentModelID])
        #expect(model.sections.flatMap(\.appointments).first?.summary.state == .scheduled)
    }

}

private extension Array where Element: Comparable {
    func isSorted() -> Bool {
        zip(self, dropFirst()).allSatisfy(<=)
    }
}
