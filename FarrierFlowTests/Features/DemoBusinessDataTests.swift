import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@MainActor
struct DemoBusinessDataTests {
    @Test
    func loadsTheDemoBusinessAndItsRelatedRecordsExactlyOnce() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 10_800) ?? .current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12)))

        try DemoBusinessData.load(in: container, now: now, calendar: calendar)

        let context = ModelContext(container)
        let profiles = try context.fetch(FetchDescriptor<BusinessProfile>())
        let profile = try #require(profiles.first)
        #expect(profiles.count == 1)
        #expect(profile.name == "Juniper Bend Farriery")
        #expect(profile.currencyCode == "USD")
        #expect(profile.defaultInvoiceDueDays == 14)
        #expect(try context.fetchCount(FetchDescriptor<Client>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Barn>()) == 3)
        #expect(try context.fetchCount(FetchDescriptor<Horse>()) == 6)
        #expect(try context.fetchCount(FetchDescriptor<Service>()) == 3)

        let appointments = try context.fetch(FetchDescriptor<Appointment>(sortBy: [SortDescriptor(\.startDate)]))
        #expect(appointments.count == 3)
        #expect(appointments.filter { calendar.isDate($0.startDate, inSameDayAs: now) }.count == 2)
        let first = try #require(appointments.first)
        #expect(first.barn?.name == "Copper Lark Farm")
        #expect(first.appointmentHorses.compactMap { $0.horse?.name }.sorted() == ["Maple", "Scout"])
        #expect(first.appointmentHorses.compactMap { $0.plannedService?.defaultAmountMinorUnits }.reduce(0, +) == 19_000)
        try DomainGraphValidator.validateAll(in: context)

        #expect(throws: DemoBusinessData.LoadError.workspaceInUse) {
            try DemoBusinessData.load(in: container, now: now, calendar: calendar)
        }
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Client>()) == 3)
    }

    @Test
    func preservesAnExistingProfileAndCatalogPrice() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        context.insert(BusinessProfile(name: "Existing Business", currencyCode: "EUR"))
        context.insert(Service(name: "Trim", defaultAmountMinorUnits: 5_000, currencyCode: "EUR"))
        try DomainGraphValidator.save(context)

        try DemoBusinessData.load(in: container, now: .now, calendar: .current)

        let read = ModelContext(container)
        #expect(try read.fetch(FetchDescriptor<BusinessProfile>()).map(\.name) == ["Existing Business"])
        let catalog = try read.fetch(FetchDescriptor<Service>())
        #expect(catalog.count == 3)
        #expect(catalog.allSatisfy { $0.currencyCode == "EUR" })
        #expect(catalog.first { $0.name == "Trim" }?.defaultAmountMinorUnits == 5_000)
    }
}
