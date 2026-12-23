import Foundation
import SwiftData

@MainActor
enum DemoBusinessData {
    enum LoadError: Error {
        case workspaceInUse
    }

    static func canLoad(in context: ModelContext) throws -> Bool {
        try context.fetchCount(FetchDescriptor<Client>()) == 0
            && context.fetchCount(FetchDescriptor<Barn>()) == 0
            && context.fetchCount(FetchDescriptor<Horse>()) == 0
            && context.fetchCount(FetchDescriptor<Appointment>()) == 0
            && context.fetchCount(FetchDescriptor<Visit>()) == 0
            && context.fetchCount(FetchDescriptor<Invoice>()) == 0
            && context.fetchCount(FetchDescriptor<Payment>()) == 0
            && context.fetchCount(FetchDescriptor<FarrierFlowSchemaV6.SyncState>()) == 0
    }

    static func load(in container: ModelContainer, now: Date, calendar: Calendar) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        guard try canLoad(in: context) else { throw LoadError.workspaceInUse }

        let profiles = try context.fetch(FetchDescriptor<BusinessProfile>())
        guard profiles.count <= 1 else { throw LoadError.workspaceInUse }
        let business: BusinessProfile
        if let existing = profiles.first {
            business = existing
        } else {
            business = BusinessProfile(
                name: "Juniper Bend Farriery",
                phone: "+1 859-555-0100",
                email: "juniperbend@example.com",
                defaultInvoiceNote: "Thank you for your business.",
                defaultAppointmentDurationMinutes: 75,
                defaultInvoiceDueDays: 14
            )
            context.insert(business)
        }

        let catalog = try context.fetch(FetchDescriptor<Service>(
            sortBy: [SortDescriptor(\.defaultAmountMinorUnits)]
        ))
        func service(_ name: String, amount: Int64) -> Service {
            if let existing = catalog.first(where: {
                !$0.isArchived && $0.currencyCode == business.currencyCode
                    && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            }) {
                return existing
            }
            let service = Service(name: name, defaultAmountMinorUnits: amount, currencyCode: business.currencyCode)
            context.insert(service)
            return service
        }

        let trim = service("Trim", amount: 5_500)
        let frontShoes = service("Front Shoes", amount: 13_500)
        let fullSet = service("Full Set", amount: 22_000)
        let tomorrow = CalendarRules.dayInterval(containing: now, calendar: calendar).end
        let stops: [(client: Client, barn: Barn, day: Date, hour: Int, horses: [HorseSample])] = [
            (Client(name: "Nora Ellis", phone: "+1 859-555-0101", email: "nora.ellis@example.com"),
             Barn(name: "Copper Lark Farm"), now, 10,
             [.init(name: "Maple", weeks: 4, service: trim), .init(name: "Scout", weeks: 6, service: frontShoes)]),
            (Client(name: "Mateo Bennett", phone: "+1 859-555-0102", email: "mateo.bennett@example.com"),
             Barn(name: "Juniper Gate Stable"), now, 14,
             [.init(name: "Rook", weeks: 6, service: fullSet), .init(name: "Fern", weeks: 8, service: trim)]),
            (Client(name: "Avery Brooks", phone: "+1 859-555-0103", email: "avery.brooks@example.com"),
             Barn(name: "Willow Lantern Barn"), tomorrow, 9,
             [.init(name: "Clover", weeks: 6, service: trim), .init(name: "Flint", weeks: 5, service: frontShoes)])
        ]

        for stop in stops {
            context.insert(stop.client)
            context.insert(stop.barn)
            let start = calendar.date(bySettingHour: stop.hour, minute: 0, second: 0, of: stop.day) ?? stop.day
            let appointment = Appointment(startDate: start, expectedDurationMinutes: 75, barn: stop.barn)
            context.insert(appointment)
            stop.barn.appointments.append(appointment)

            for sample in stop.horses {
                let horse = Horse(name: sample.name, appointmentIntervalWeeks: sample.weeks,
                                  client: stop.client, currentBarn: stop.barn, defaultService: sample.service)
                context.insert(horse)
                stop.client.horses.append(horse)
                stop.barn.horses.append(horse)
                sample.service.horsesUsingAsDefault.append(horse)

                let membership = AppointmentHorse(appointment: appointment, horse: horse)
                context.insert(membership)
                membership.plannedService = sample.service
                appointment.appointmentHorses.append(membership)
                horse.appointmentHorses.append(membership)
            }
        }

        try DomainGraphValidator.save(context)
    }

    private struct HorseSample {
        let name: String
        let weeks: Int
        let service: Service
    }
}
