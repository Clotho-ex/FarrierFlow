import Foundation
import SwiftData
import UIKit

enum PreviewFixtures {
    enum VisitPreviewState: Equatable {
        case pending
        case partiallySaved
        case completed
        case missingBarn
    }

    struct VisitPreviewFixture {
        let container: ModelContainer
        let visitID: PersistentIdentifier
        let horseID: PersistentIdentifier
    }

    struct HorseHistoryPreviewFixture {
        let container: ModelContainer
        let horseID: PersistentIdentifier
    }

    static func seed(_ context: ModelContext) throws {
        let client = Client(name: "Preview Client")
        let barn = Barn(
            name: "Preview Service Location",
            address: "100 Sample Road"
        )
        context.insert(client)
        context.insert(barn)

        let horse = Horse(
            name: "Preview Horse",
            client: client,
            currentBarn: barn
        )
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)

        let appointment = Appointment(
            startDate: .now,
            barn: barn
        )
        context.insert(appointment)
        barn.appointments.append(appointment)

        let appointmentHorse = AppointmentHorse(
            appointment: appointment,
            horse: horse
        )
        context.insert(appointmentHorse)
        appointment.appointmentHorses.append(appointmentHorse)
        horse.appointmentHorses.append(appointmentHorse)
        try DomainGraphValidator.save(context)
    }

    static func visitPreview(
        state: VisitPreviewState
    ) throws -> VisitPreviewFixture {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Preview Client")
        let barn = Barn(
            name: "Preview Service Location",
            address: "100 Sample Road"
        )
        let firstHorse = Horse(name: "Milo", client: client, currentBarn: barn)
        let secondHorse = Horse(name: "Scout", client: client, currentBarn: barn)
        context.insert(client)
        context.insert(barn)
        context.insert(firstHorse)
        context.insert(secondHorse)
        client.horses.append(contentsOf: [firstHorse, secondHorse])
        barn.horses.append(contentsOf: [firstHorse, secondHorse])

        let appointment = Appointment(startDate: .now, barn: barn)
        context.insert(appointment)
        barn.appointments.append(appointment)
        for horse in [firstHorse, secondHorse] {
            let appointmentHorse = AppointmentHorse(appointment: appointment, horse: horse)
            context.insert(appointmentHorse)
            appointment.appointmentHorses.append(appointmentHorse)
            horse.appointmentHorses.append(appointmentHorse)
        }

        let visit = Visit(
            startedAt: .now,
            completedAt: state == .completed || state == .missingBarn ? .now : nil,
            serviceLocationNameSnapshot: barn.name,
            serviceLocationAddressSnapshot: barn.address,
            appointment: appointment,
            barn: barn
        )
        context.insert(visit)
        appointment.visit = visit
        barn.visits.append(visit)
        for horse in [firstHorse, secondHorse] {
            let visitHorse = VisitHorse(visit: visit, horse: horse)
            switch state {
            case .pending:
                break
            case .partiallySaved:
                if horse === firstHorse {
                    visitHorse.outcomeRawValue = VisitOutcome.serviced.rawValue
                    visitHorse.workNotes = "Front shoes"
                }
            case .completed, .missingBarn:
                if horse === firstHorse {
                    visitHorse.outcomeRawValue = VisitOutcome.serviced.rawValue
                    visitHorse.workNotes = "Front shoes"
                } else {
                    visitHorse.outcomeRawValue = VisitOutcome.notServiced.rawValue
                }
            }
            context.insert(visitHorse)
            visit.visitHorses.append(visitHorse)
            horse.visitHorses.append(visitHorse)
        }
        try DomainGraphValidator.save(context)

        if state == .missingBarn {
            visit.barn = nil
            try context.save()
        }

        return VisitPreviewFixture(
            container: container,
            visitID: visit.persistentModelID,
            horseID: firstHorse.persistentModelID
        )
    }

    static func horseHistoryPreview(
        populated: Bool
    ) throws -> HorseHistoryPreviewFixture {
        if populated {
            let visitFixture = try visitPreview(state: .completed)
            return HorseHistoryPreviewFixture(
                container: visitFixture.container,
                horseID: visitFixture.horseID
            )
        }

        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Preview Client")
        let barn = Barn(name: "Preview Service Location")
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(client)
        context.insert(barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        try DomainGraphValidator.save(context)
        return HorseHistoryPreviewFixture(
            container: container,
            horseID: horse.persistentModelID
        )
    }
}

#if DEBUG
@MainActor
enum UITestFixtures {
    private enum SeedError: Error {
        case clientUnavailable
        case imageEncodingFailed
        case invoiceDateUnavailable
        case visitHorseUnavailable
    }

    private static let invoiceClientName = "Invoice Client"

    static func seed(
        _ scenario: UITestScenario,
        in container: ModelContainer,
        currencyCode: String = "USD",
        photographRootURL: URL,
        showcasePhotoSourceURL: URL? = nil,
        now: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        screenshotStage: ScreenshotFixtureStage? = nil
    ) throws {
        switch scenario {
        case .visitWorkflow:
            try seedVisitWorkflow(in: container, now: now)
        case .activeVisitPhoto:
            try seedVisitWorkflow(in: container, now: now, activePhotoRootURL: photographRootURL)
        case .sameNameVisitPhotos, .ambiguousVisitPhotos:
            try seedSameNameVisitPhotos(in: container, now: now, photographRootURL: photographRootURL,
                                       includesMatchingDetails: scenario == .ambiguousVisitPhotos)
        case .sameNameBatchWork:
            try seedSameNameBatchWork(in: container, now: now)
        case .appStoreShowcase:
            try seedAppStoreShowcase(
                in: container,
                photographRootURL: photographRootURL,
                photographSourceURL: showcasePhotoSourceURL,
                now: now,
                calendar: calendar,
                stage: screenshotStage ?? .active
            )
        case .todayStops:
            try seedTodayStops(in: container, now: now, calendar: calendar)
        case .todayStopsBoundary:
            try seedTodayStops(in: container, now: now, calendar: calendar, startsSoon: true)
        case .todayFeaturedBoundary:
            try seedTodayStops(in: container, now: now, calendar: calendar, featuredStartsSoon: true)
        case .todayEmpty:
            try seedOwnerIdentity(in: container)
        case .todayReady, .todayFuture, .todayComplete:
            try seedTodayEmptyState(scenario, in: container, now: now, calendar: calendar)
        case .invoiceReady, .invoiceMatchingNames, .invoiceMatchingAtDifferentLocations, .photoBatch:
            try seedInvoiceReady(
                in: container,
                currencyCode: currencyCode,
                photographRootURL: photographRootURL,
                scenario: scenario
            )
        case .paymentPending:
            try seedPaymentPending(
                in: container,
                currencyCode: currencyCode,
                photographRootURL: photographRootURL
            )
        case .deletionReferences:
            try seedDeletionReferences(in: container, currencyCode: currencyCode, photographRootURL: photographRootURL)
        case .nextAppointment:
            try seedNextAppointment(in: container)
        case .clientDirectory:
            try seedClientDirectory(in: container)
        case .scheduleRows:
            try seedScheduleRows(in: container, now: now, calendar: calendar)
        case .visitSummary, .visitSummaryBilling, .visitSummarySingleClient:
            try seedVisitSummary(in: container, now: now, photographRootURL: photographRootURL,
                includesBilling: scenario == .visitSummaryBilling, singleClient: scenario == .visitSummarySingleClient)
        case .appointmentMessages:
            try seedAppointmentMessages(in: container, now: now)
        case .appointmentMessagesSingleClient:
            try seedAppointmentMessages(in: container, now: now, singleClient: true)
        case .unbookedFollowUps:
            try seedUnbookedFollowUps(in: container, now: now, calendar: calendar)
        case .scheduleReview:
            try seedScheduleRows(in: container, now: now, calendar: calendar, includesPastAppointments: true)
        case .ownerSetup:
            break
        }
    }

    static func seedOwnerIdentity(in container: ModelContainer) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<BusinessProfile>()) == 0 else {
            return
        }
        context.insert(BusinessProfile(name: "UI Test Farrier", nextInvoiceNumber: 1))
        try DomainGraphValidator.save(context)
    }

    private static func seedVisitWorkflow(
        in container: ModelContainer, now: Date, activePhotoRootURL: URL? = nil
    ) throws {
        try seedOwnerIdentity(in: container)
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Client>()) == 0 else { return }
        let client = Client(name: "Jeremy Clarkson")
        let barn = Barn(name: "The Clarkson Farm", address: "47 W 13th St, New York, NY")
        context.insert(client)
        context.insert(barn)
        let horse = Horse(name: "Burger", client: client, currentBarn: barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        let service = Service(name: "Brushing", defaultAmountMinorUnits: 10_000, currencyCode: "USD")
        context.insert(service)
        horse.defaultService = service
        service.horsesUsingAsDefault.append(horse)
        let appointment = Appointment(startDate: now.addingTimeInterval(3_600), barn: barn)
        context.insert(appointment)
        barn.appointments.append(appointment)
        let member = AppointmentHorse(appointment: appointment, horse: horse)
        member.plannedService = service
        context.insert(member)
        appointment.appointmentHorses.append(member)
        horse.appointmentHorses.append(member)
        try DomainGraphValidator.save(context)
        if let activePhotoRootURL {
            let visitID = try VisitStartUseCase.start(
                appointmentID: appointment.persistentModelID, now: now, in: container
            )
            try seedPhotograph(visitID: visitID, horseName: horse.name, rootURL: activePhotoRootURL, in: container)
        }
    }

    private static func seedClientDirectory(in container: ModelContainer) throws {
        let context = container.mainContext
        try seedOwnerIdentity(in: container)
        guard try context.fetchCount(FetchDescriptor<Client>()) == 0 else { return }
        let barn = Barn(name: "Diddly Squat Farm")
        context.insert(barn)
        let jeremy = Client(
            name: "Jeremy Clarkson", phone: "+1 (928) 555-0124", email: "jeremy@example.com",
            notes: "Likes beer.\n\nUse the west gate and close it after entering. The horses will be waiting in the covered yard.\n\nCall before arrival so the dogs can be brought inside."
        )
        let alexandria = Client(
            name: "Alexandria Montgomery-Wellington and Family", phone: "+44 7700 900123",
            email: "alexandria.montgomery.wellington.appointments@northfield.example",
            notes: "Please call before arrival.\n\nThe entrance is beside the old stone wall. Continue past the paddocks to the covered yard.\n\nBring the horses into the yard before starting work."
        )
        let morgan = Client(name: "Morgan Reed")
        let nora = Client(name: "Nora Wells", phone: "Ask at the barn")
        for client in [jeremy, alexandria, morgan, nora] { context.insert(client) }
        for (name, client) in [("Burger", jeremy), ("Tesco", jeremy), ("Atlas", morgan)] {
            let horse = Horse(name: name, client: client, currentBarn: barn)
            context.insert(horse)
            client.horses.append(horse)
            barn.horses.append(horse)
        }
        try DomainGraphValidator.save(context)
    }

    private static func seedTodayEmptyState(
        _ scenario: UITestScenario, in container: ModelContainer, now: Date, calendar: Calendar
    ) throws {
        let context = container.mainContext
        try seedOwnerIdentity(in: container)
        guard try context.fetchCount(FetchDescriptor<Client>()) == 0 else { return }
        let client = Client(name: "Empty State Client")
        let barn = Barn(name: "North Field")
        context.insert(client)
        context.insert(barn)
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        if scenario == .todayFuture || scenario == .todayComplete {
            let start = scenario == .todayFuture
                ? CalendarRules.dayInterval(containing: now, calendar: calendar).end.addingTimeInterval(9 * 3_600)
                : calendar.startOfDay(for: now)
            let appointment = makeAppointment(startDate: start, barn: barn, horses: [horse], in: context)
            if scenario == .todayComplete {
                let visit = Visit(
                    startedAt: start, completedAt: start.addingTimeInterval(60),
                    serviceLocationNameSnapshot: barn.name, appointment: appointment, barn: barn
                )
                context.insert(visit)
                appointment.visit = visit
                barn.visits.append(visit)
                let outcome = VisitHorse(outcomeRawValue: VisitOutcome.notServiced.rawValue, visit: visit, horse: horse)
                context.insert(outcome)
                visit.visitHorses.append(outcome)
                horse.visitHorses.append(outcome)
            }
        }
        try DomainGraphValidator.save(context)
    }

    private static func seedTodayStops(
        in container: ModelContainer, now: Date, calendar: Calendar,
        startsSoon: Bool = false, featuredStartsSoon: Bool = false
    ) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Appointment>()) == 0 else { return }
        try seedOwnerIdentity(in: container)
        let client = Client(name: "Today Client")
        let firstBarn = Barn(name: "Chestnut Barn", address: "397 Hickory Lane, Washington, DC")
        let secondBarn = Barn(name: "The Old Barn", address: "120 Meadow Road")
        context.insert(client)
        context.insert(firstBarn)
        context.insert(secondBarn)
        let day = calendar.startOfDay(for: now)
        for (name, barn, offset) in [
            ("Monnahey Boy", firstBarn, 15.5),
            ("Thunder", secondBarn, 16.0),
            ("Peanut", secondBarn, 16.0),
        ] {
            if featuredStartsSoon, barn !== firstBarn { continue }
            let horse = Horse(name: name, client: client, currentBarn: barn)
            context.insert(horse)
            client.horses.append(horse)
            barn.horses.append(horse)
            let start: Date
            if featuredStartsSoon {
                start = now.addingTimeInterval(20)
            } else if startsSoon {
                start = now.addingTimeInterval(barn === firstBarn ? -600 : 20)
            } else {
                start = day.addingTimeInterval(offset * 3_600)
            }
            _ = makeAppointment(startDate: start, barn: barn, horses: [horse], in: context)
        }
        try DomainGraphValidator.save(context)
    }

    private static func seedInvoiceReady(
        in container: ModelContainer,
        currencyCode: String,
        photographRootURL: URL,
        scenario: UITestScenario = .invoiceReady
    ) throws {
        let context = container.mainContext
        let existingClients = try context.fetch(FetchDescriptor<Client>())
        guard !existingClients.contains(where: { $0.name == invoiceClientName }) else {
            return
        }
        context.insert(
            BusinessProfile(
                name: "UI Test Farrier",
                nextInvoiceNumber: 1,
                currencyCode: currencyCode
            )
        )

        let invoiceClient = Client(
            name: invoiceClientName,
            phone: "555-0100",
            email: "client@example.com"
        )
        let differentLocations = scenario == .invoiceMatchingAtDifferentLocations
        let mixedClient = scenario == .invoiceMatchingNames || differentLocations
            ? Client(name: invoiceClientName, phone: "555-0100", email: "client@example.com")
            : Client(name: "Mixed Client")
        let barn = Barn(
            name: "Invoice Service Location",
            address: "100 Main Street"
        )
        let secondBarn = differentLocations ? Barn(name: "South Field") : barn
        let service = Service(
            name: "Trim",
            defaultAmountMinorUnits: 5_000,
            currencyCode: currencyCode
        )
        let invoiceHorse = Horse(
            name: "Milo",
            client: invoiceClient,
            currentBarn: barn,
            defaultService: service
        )
        let mixedHorse = Horse(
            name: differentLocations ? "Milo" : "Scout",
            client: mixedClient,
            currentBarn: secondBarn,
            defaultService: service
        )

        [invoiceClient, mixedClient].forEach(context.insert)
        context.insert(barn)
        if secondBarn !== barn { context.insert(secondBarn) }
        context.insert(service)
        [invoiceHorse, mixedHorse].forEach(context.insert)
        invoiceClient.horses.append(invoiceHorse)
        mixedClient.horses.append(mixedHorse)
        barn.horses.append(invoiceHorse)
        secondBarn.horses.append(mixedHorse)
        service.horsesUsingAsDefault.append(contentsOf: [invoiceHorse, mixedHorse])

        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.startOfDay(for: .now)
        let firstStart = calendar.date(byAdding: .hour, value: 9, to: day) ?? day
        let secondStart = calendar.date(byAdding: .hour, value: 10, to: day) ?? day
        let firstAppointment = makeAppointment(
            startDate: firstStart,
            barn: barn,
            horses: [invoiceHorse],
            in: context
        )
        let mixedAppointment = makeAppointment(
            startDate: secondStart,
            barn: barn,
            horses: differentLocations ? [invoiceHorse] : [invoiceHorse, mixedHorse],
            in: context
        )
        let separateAppointment = differentLocations ? makeAppointment(
            startDate: secondStart.addingTimeInterval(3_600), barn: secondBarn, horses: [mixedHorse], in: context
        ) : nil
        try DomainGraphValidator.save(context)

        _ = try completeVisit(
            for: firstAppointment.persistentModelID,
            startedAt: firstStart,
            in: container
        )
        let latestVisitID = try completeVisit(
            for: mixedAppointment.persistentModelID,
            startedAt: secondStart,
            in: container
        )
        if let separateAppointment {
            _ = try completeVisit(for: separateAppointment.persistentModelID,
                                  startedAt: separateAppointment.startDate, in: container)
        }
        try seedPhotograph(
            visitID: latestVisitID,
            horseName: invoiceHorse.name,
            count: scenario == .photoBatch ? 10 : 1,
            rootURL: photographRootURL,
            in: container
        )
    }

    private static func seedDeletionReferences(
        in container: ModelContainer,
        currencyCode: String,
        photographRootURL: URL
    ) throws {
        try seedPaymentPending(in: container, currencyCode: currencyCode, photographRootURL: photographRootURL)
        let context = ModelContext(container)
        let existing = try context.fetch(FetchDescriptor<Appointment>())
        guard !existing.contains(where: { $0.notes == "Review linked appointments" }) else { return }
        let horses = try context.fetch(FetchDescriptor<Horse>())
        guard let horse = horses.first(where: { $0.name == "Milo" }), let barn = horse.currentBarn else {
            throw SeedError.visitHorseUnavailable
        }
        let scheduled = makeAppointment(startDate: .now.addingTimeInterval(-86_400), barn: barn, horses: [horse], in: context)
        scheduled.notes = "Review linked appointments"
        scheduled.appointmentHorses.first?.plannedService = horse.defaultService
        let active = makeAppointment(startDate: .now, barn: barn, horses: [horse], in: context)
        try DomainGraphValidator.save(context)
        _ = try VisitStartUseCase.start(appointmentID: active.persistentModelID, now: .now, in: container)
    }

    private static func seedPaymentPending(
        in container: ModelContainer,
        currencyCode: String,
        photographRootURL: URL
    ) throws {
        try seedInvoiceReady(
            in: container,
            currencyCode: currencyCode,
            photographRootURL: photographRootURL
        )
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Invoice>()) == 0 else {
            return
        }
        guard let firstInvoiceDate = Calendar(identifier: .gregorian).date(
            from: DateComponents(
                timeZone: TimeZone(secondsFromGMT: 0),
                year: 2026,
                month: 8,
                day: 17,
                hour: 12
            )
        ) else {
            throw SeedError.invoiceDateUnavailable
        }

        let clients = try context.fetch(
            FetchDescriptor<Client>(
                sortBy: [SortDescriptor(\.name, comparator: .localizedStandard)]
            )
        )
        guard !clients.isEmpty else { throw SeedError.clientUnavailable }

        for (index, client) in clients.enumerated() {
            let choices = try InvoiceEligibilityRules.choices(
                for: client.persistentModelID,
                in: context
            )
            guard !choices.isEmpty else { continue }
            _ = try InvoiceGenerationUseCase.generate(
                InvoiceCreationDraft(
                    clientID: client.persistentModelID,
                    selectedVisitIDs: Set(choices.map(\.id)),
                    invoiceDate: firstInvoiceDate.addingTimeInterval(
                        TimeInterval(index * 86_400)
                    ),
                    dueDate: nil,
                    note: ""
                ),
                in: context
            )
        }
    }

    private static func seedScheduleRows(
        in container: ModelContainer, now: Date, calendar: Calendar,
        includesPastAppointments: Bool = false
    ) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Appointment>()) == 0 else { return }
        try seedOwnerIdentity(in: container)
        let owner = Client(name: "John Doe")
        let otherOwner = Client(name: "Casey Morgan")
        let trim = Service(name: "Trim", defaultAmountMinorUnits: 5_000)
        let fullSet = Service(name: "Full Set", defaultAmountMinorUnits: 15_000)
        context.insert(owner)
        context.insert(otherOwner)
        context.insert(trim)
        context.insert(fullSet)
        let barns = ["The Old Barn", "North Field", "River Barn", "East Barn", "Oak Barn",
                     "South Barn", "Meadow Barn", "The Long Meadow Equestrian Service Location",
                     "Hill Barn", "West Barn"]
        let day = calendar.startOfDay(for: now)
        var appointments: [Appointment] = []
        for (index, name) in barns.enumerated() {
            let barn = Barn(name: name)
            context.insert(barn)
            var horses: [Horse] = []
            for horseIndex in 0..<(index == 2 ? 3 : 1) {
                let client = horseIndex == 2 ? otherOwner : owner
                let horseName = index == 0 ? "Peanut"
                    : index == 1 ? "Thunder"
                    : index == 8 ? "A Horse With a Particularly Long Registered Name"
                    : "Horse \(index + 1)-\(horseIndex + 1)"
                let horse = Horse(name: horseName, client: client, currentBarn: barn)
                if index == 1 {
                    horse.defaultService = trim
                } else if [0, 3, 4].contains(index) {
                    horse.defaultService = fullSet
                }
                context.insert(horse)
                client.horses.append(horse)
                barn.horses.append(horse)
                horses.append(horse)
            }
            let appointmentDay = includesPastAppointments && index < 5
                ? calendar.date(byAdding: .day, value: -1, to: day) ?? day : day
            let start = calendar.date(byAdding: .hour, value: 8 + index, to: appointmentDay) ?? appointmentDay
            let appointment = makeAppointment(startDate: start, barn: barn, horses: horses, in: context)
            if index == 0 || index == 2 || index == 3 || index == 4 {
                appointment.appointmentHorses.first?.plannedService = trim
            }
            if index == 2 {
                appointment.appointmentHorses.first { $0.horse === horses[1] }?.plannedService = fullSet
            }
            appointments.append(appointment)
        }
        try DomainGraphValidator.save(context)
        _ = try VisitStartUseCase.start(
            appointmentID: appointments[3].persistentModelID,
            now: appointments[3].startDate,
            in: container
        )
        _ = try completeVisit(
            for: appointments[4].persistentModelID,
            startedAt: appointments[4].startDate,
            in: container
        )
    }

    private static func seedVisitSummary(
        in container: ModelContainer, now: Date, photographRootURL: URL, includesBilling: Bool, singleClient: Bool
    ) throws {
        try seedAppointmentMessages(in: container, now: now, singleClient: singleClient)
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Visit>()) == 0,
              let appointment = try context.fetch(FetchDescriptor<Appointment>()).first,
              let barn = appointment.barn else { return }
        appointment.startDate = now.addingTimeInterval(-7200)
        let service = Service(name: "Basic Trim", defaultAmountMinorUnits: 5000)
        context.insert(service)
        for member in appointment.appointmentHorses { member.plannedService = service }
        try DomainGraphValidator.save(context)
        let visitID = try completeVisit(for: appointment.persistentModelID, startedAt: appointment.startDate, in: container)
        let correction = ModelContext(container)
        if let visit = try correction.existingModel(Visit.self, for: visitID) {
            for member in visit.visitHorses {
                switch member.horse?.name {
                case "Milo":
                    let note = "Front feet balanced. Check again in six weeks."
                    member.workNotes = note
                    member.workNoteFormatting = WorkNoteFormatting.data(for: note, spans: [
                        .init(location: 0, length: 5, bold: true, italic: false, underline: false),
                        .init(location: 6, length: 4, bold: false, italic: true, underline: false),
                        .init(location: 11, length: 8, bold: false, italic: false, underline: true)
                    ])
                case "Peanut" where singleClient: member.workNotes = nil
                default: member.workNotes = "OTHER_HORSE_NOTE"
                }
            }
        }
        try DomainGraphValidator.save(correction)
        for _ in 0..<3 {
            try seedPhotograph(visitID: visitID, horseName: "Milo", rootURL: photographRootURL, in: container)
        }
        let horses = appointment.appointmentHorses.compactMap(\.horse)
        _ = makeAppointment(startDate: now.addingTimeInterval(42 * 86400), barn: barn,
                            horses: horses.filter { $0.name == "Milo" }, in: context)
        try DomainGraphValidator.save(context)
        if includesBilling { try seedVisitSummaryBilling(in: container, visitID: visitID, now: now) }
    }

    private static func seedVisitSummaryBilling(
        in container: ModelContainer, visitID: PersistentIdentifier, now: Date
    ) throws {
        let context = ModelContext(container)
        guard let currentVisit = try context.existingModel(Visit.self, for: visitID),
              let barn = currentVisit.barn,
              let milo = currentVisit.visitHorses.compactMap(\.horse).first(where: { $0.name == "Milo" }),
              let client = milo.client,
              let service = currentVisit.visitHorses.flatMap(\.workItems).compactMap(\.service).first else {
            throw SeedError.visitHorseUnavailable
        }
        let startedAt = now.addingTimeInterval(-7 * 86_400)
        let earlierVisit = Visit(startedAt: startedAt, completedAt: startedAt.addingTimeInterval(1_800),
            serviceLocationNameSnapshot: barn.name, appointment: nil, barn: barn)
        context.insert(earlierVisit)
        let member = VisitHorse(outcomeRawValue: VisitOutcome.serviced.rawValue, visit: earlierVisit, horse: milo)
        context.insert(member)
        context.insert(WorkItem(serviceNameSnapshot: service.name, amountMinorUnits: service.defaultAmountMinorUnits,
            currencyCode: service.currencyCode, service: service, visitHorse: member))
        try DomainGraphValidator.save(context)
        _ = try InvoiceGenerationUseCase.generate(
            InvoiceCreationDraft(clientID: client.persistentModelID, selectedVisitIDs: [visitID, earlierVisit.persistentModelID],
                invoiceDate: now, dueDate: nil, note: ""),
            in: context
        )
    }

    private static func seedAppointmentMessages(in container: ModelContainer, now: Date, singleClient: Bool = false) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Client>()) == 0 else { return }
        try seedOwnerIdentity(in: container)
        let alex = Client(name: "Alex Carter", phone: "+15550101001", email: "alex@example.test", notes: "CLIENT_SECRET")
        let casey = Client(name: "Casey Morgan", phone: "+15550101002")
        let barn = Barn(name: "North Field", address: "100 Test Lane", contactNotes: "ARRIVAL_NOTE")
        context.insert(alex)
        context.insert(casey)
        context.insert(barn)
        let horses = [("Milo", alex), ("Peanut", alex), ("Willow", singleClient ? alex : casey)].map {
            let horse = Horse(name: $0.0, safetyNotes: "SAFETY_SECRET", client: $0.1, currentBarn: barn)
            context.insert(horse)
            return horse
        }
        let appointment = makeAppointment(startDate: now.addingTimeInterval(1800), barn: barn, horses: horses, in: context)
        appointment.notes = "APPOINTMENT_NOTE"
        try DomainGraphValidator.save(context)
    }

    private static func seedUnbookedFollowUps(
        in container: ModelContainer, now: Date, calendar: Calendar
    ) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Client>()) == 0 else { return }
        try seedOwnerIdentity(in: container)
        let client = Client(name: "Casey Morgan")
        let barn = Barn(name: "North Field")
        let service = Service(name: "Trim", defaultAmountMinorUnits: 5_000)
        context.insert(client)
        context.insert(barn)
        context.insert(service)
        for (name, dueInDays) in [("Peanut", -5), ("Thunder", 3), ("Willow", 7), ("Later", 8), ("Booked", 1)] {
            let horse = Horse(name: name, client: client, currentBarn: barn)
            context.insert(horse)
            let start = calendar.date(byAdding: .day, value: dueInDays - 42, to: now) ?? now
            let appointment = makeAppointment(startDate: start, barn: barn, horses: [horse], in: context)
            let visit = Visit(startedAt: start, completedAt: start.addingTimeInterval(3_600),
                serviceLocationNameSnapshot: barn.name, appointment: appointment, barn: barn)
            context.insert(visit)
            appointment.visit = visit
            let member = VisitHorse(outcomeRawValue: VisitOutcome.serviced.rawValue, visit: visit, horse: horse)
            context.insert(member)
            let item = WorkItem(serviceNameSnapshot: service.name, amountMinorUnits: service.defaultAmountMinorUnits,
                currencyCode: service.currencyCode, service: service, visitHorse: member)
            context.insert(item)
            if name == "Booked" {
                _ = makeAppointment(startDate: now, barn: barn, horses: [horse], in: context)
            }
        }
        try DomainGraphValidator.save(context)
    }

    private static func seedNextAppointment(
        in container: ModelContainer
    ) throws {
        let context = container.mainContext
        let clientName = "Next Appointment Client"
        let existingClients = try context.fetch(FetchDescriptor<Client>())
        guard !existingClients.contains(where: { $0.name == clientName }) else {
            return
        }
        if try context.fetchCount(FetchDescriptor<BusinessProfile>()) == 0 {
            context.insert(BusinessProfile(name: "UI Test Farrier", nextInvoiceNumber: 1))
        }

        let client = Client(name: clientName)
        let barn = Barn(
            name: "Next Appointment Service Location",
            address: "100 Follow Up Road"
        )
        let service = Service(
            name: "Next Appointment Trim",
            defaultAmountMinorUnits: 5_000
        )
        let atlas = Horse(
            name: "Atlas",
            appointmentIntervalWeeks: 4,
            client: client,
            currentBarn: barn
        )
        let beacon = Horse(
            name: "Beacon",
            appointmentIntervalWeeks: 6,
            client: client,
            currentBarn: barn
        )
        let clover = Horse(
            name: "Clover",
            appointmentIntervalWeeks: 8,
            client: client,
            currentBarn: barn
        )

        context.insert(client)
        context.insert(barn)
        context.insert(service)
        [atlas, beacon, clover].forEach(context.insert)
        client.horses.append(contentsOf: [atlas, beacon, clover])
        barn.horses.append(contentsOf: [atlas, beacon, clover])

        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: .now)
        let sourceDay = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let sourceStart = calendar.date(byAdding: .hour, value: 9, to: sourceDay)
            ?? sourceDay
        let appointment = makeAppointment(
            startDate: sourceStart,
            barn: barn,
            horses: [atlas, beacon, clover],
            in: context
        )
        try DomainGraphValidator.save(context)

        let visitID = try VisitStartUseCase.start(
            appointmentID: appointment.persistentModelID,
            now: sourceStart.addingTimeInterval(30 * 60),
            in: container
        )
        let visitContext = ModelContext(container)
        var draft = try VisitSaveUseCase.loadDraft(
            visitID: visitID,
            in: visitContext
        )
        for index in draft.horses.indices {
            switch draft.horses[index].horseName {
            case atlas.name, beacon.name:
                draft.horses[index].outcome = .serviced
                draft.horses[index].workItems = [
                    WorkItemDraft(
                        serviceID: service.persistentModelID,
                        serviceNameSnapshot: service.name,
                        amountMinorUnits: service.defaultAmountMinorUnits
                    )
                ]
            default:
                draft.horses[index].outcome = .notServiced
            }
        }
        _ = try VisitSaveUseCase.complete(
            draft: draft,
            completedAt: sourceStart.addingTimeInterval(60 * 60),
            in: visitContext
        )
    }

    private static func seedSameNameVisitPhotos(
        in container: ModelContainer, now: Date, photographRootURL: URL, includesMatchingDetails: Bool
    ) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Appointment>()) == 0 else { return }
        try seedOwnerIdentity(in: container)
        let client = Client(name: "Morgan Reed")
        let barn = Barn(name: "Oak Ridge Farm")
        let trim = Service(name: "Trim", defaultAmountMinorUnits: 5_000)
        let frontShoes = Service(name: "Front Shoes", defaultAmountMinorUnits: 13_500)
        context.insert(client)
        context.insert(barn)
        context.insert(trim)
        context.insert(frontShoes)
        let firstHorse = Horse(name: "Milo", safetyNotes: includesMatchingDetails ? nil : "Wary of clippers.",
                               client: client, currentBarn: barn)
        firstHorse.defaultService = frontShoes
        let secondHorse = Horse(name: "Scout", safetyNotes: includesMatchingDetails ? nil : "Pause before lifting the left hind.",
                                client: client, currentBarn: barn)
        secondHorse.defaultService = trim
        let horses = [firstHorse, secondHorse]
        var activeHorses = horses
        if includesMatchingDetails {
            activeHorses.append(Horse(name: "Juniper", client: client, currentBarn: barn))
        }
        for horse in activeHorses {
            context.insert(horse)
            client.horses.append(horse)
            barn.horses.append(horse)
        }
        let earlier = now.addingTimeInterval(-86_400)
        let completed = makeAppointment(startDate: earlier, barn: barn, horses: horses, in: context)
        let activeStart = now.addingTimeInterval(-900)
        let active = makeAppointment(startDate: activeStart, barn: barn, horses: activeHorses, in: context)
        for membership in completed.appointmentHorses + active.appointmentHorses {
            membership.plannedService = membership.horse?.defaultService
        }
        try DomainGraphValidator.save(context)
        let completedID = try completeVisit(for: completed.persistentModelID, startedAt: earlier, in: container)
        let activeID = try VisitStartUseCase.start(appointmentID: active.persistentModelID, now: activeStart, in: container)
        for visitID in [completedID, activeID] {
            try seedPhotograph(visitID: visitID, horseName: "Scout", rootURL: photographRootURL, in: container)
        }
        // Give the records the same name after attaching photos to Scout's stable visit records.
        secondHorse.name = firstHorse.name
        try DomainGraphValidator.save(context)
    }

    private static func seedSameNameBatchWork(in container: ModelContainer, now: Date) throws {
        let context = container.mainContext
        guard try context.fetchCount(FetchDescriptor<Appointment>()) == 0 else { return }
        try seedOwnerIdentity(in: container)
        let client = Client(name: "Morgan Reed")
        let barn = Barn(name: "Oak Ridge Farm")
        let trim = Service(name: "Trim", defaultAmountMinorUnits: 5_000)
        let frontShoes = Service(name: "Front Shoes", defaultAmountMinorUnits: 13_500)
        let fullSet = Service(name: "Full Set", defaultAmountMinorUnits: 18_000)
        context.insert(client)
        context.insert(barn)
        context.insert(trim)
        context.insert(frontShoes)
        context.insert(fullSet)

        let firstSource = Horse(name: "Milo", client: client, currentBarn: barn)
        let secondSource = Horse(name: "Milo", client: client, currentBarn: barn)
        let horses = [
            firstSource,
            secondSource,
            Horse(name: "Scout", safetyNotes: "White blaze.", client: client, currentBarn: barn, defaultService: frontShoes),
            Horse(name: "Scout", safetyNotes: "White left hind.", client: client, currentBarn: barn, defaultService: fullSet),
            Horse(name: "Pepper", client: client, currentBarn: barn),
            Horse(name: "Pepper", client: client, currentBarn: barn)
        ]
        for horse in horses {
            context.insert(horse)
            client.horses.append(horse)
            barn.horses.append(horse)
        }

        let start = now.addingTimeInterval(-900)
        let appointment = makeAppointment(startDate: start, barn: barn, horses: horses, in: context)
        for membership in appointment.appointmentHorses {
            membership.plannedService = membership.horse?.defaultService
        }
        try DomainGraphValidator.save(context)

        let visitID = try VisitStartUseCase.start(appointmentID: appointment.persistentModelID, now: start, in: container)
        let visitContext = ModelContext(container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: visitID, in: visitContext)
        let sourceAmounts = [firstSource.persistentModelID: Int64(5_000), secondSource.persistentModelID: Int64(7_250)]
        for index in draft.horses.indices {
            guard let amount = sourceAmounts[draft.horses[index].horseID] else { continue }
            draft.horses[index].outcome = .serviced
            draft.horses[index].workItems = [WorkItemDraft(
                serviceID: trim.persistentModelID, serviceNameSnapshot: trim.name,
                amountMinorUnits: amount, currencyCode: trim.currencyCode
            )]
        }
        _ = try VisitSaveUseCase.saveProgress(draft: draft, in: visitContext)
    }

    private static func makeAppointment(
        startDate: Date,
        barn: Barn,
        horses: [Horse],
        in context: ModelContext
    ) -> Appointment {
        let appointment = Appointment(startDate: startDate, barn: barn)
        context.insert(appointment)
        barn.appointments.append(appointment)
        for horse in horses {
            let membership = AppointmentHorse(appointment: appointment, horse: horse)
            context.insert(membership)
            appointment.appointmentHorses.append(membership)
            horse.appointmentHorses.append(membership)
        }
        return appointment
    }

    private static func completeVisit(
        for appointmentID: PersistentIdentifier,
        startedAt: Date,
        in container: ModelContainer
    ) throws -> PersistentIdentifier {
        let visitID = try VisitStartUseCase.start(
            appointmentID: appointmentID,
            now: startedAt,
            in: container
        )
        let context = ModelContext(container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: visitID, in: context)
        for index in draft.horses.indices {
            draft.horses[index].outcome = .serviced
            if let plan = draft.horses[index].plannedService {
                draft.horses[index].workItems = [WorkItemDraft(
                    serviceID: plan.id, serviceNameSnapshot: plan.name,
                    amountMinorUnits: plan.defaultAmountMinorUnits, currencyCode: plan.currencyCode
                )]
            }
        }
        let completedAt = startedAt.addingTimeInterval(30 * 60)
        _ = try VisitSaveUseCase.complete(
            draft: draft,
            completedAt: completedAt,
            in: context
        )
        return visitID
    }

    private static func seedPhotograph(
        visitID: PersistentIdentifier,
        horseName: String,
        count: Int = 1,
        rootURL: URL,
        in container: ModelContainer
    ) throws {
        let context = ModelContext(container)
        guard
            let visit = try context.existingModel(Visit.self, for: visitID),
            let visitHorse = visit.visitHorses.first(where: { $0.horse?.name == horseName })
        else {
            throw SeedError.visitHorseUnavailable
        }

        let size = CGSize(width: 64, height: 64)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
            rendererContext.cgContext.setFillColor(UIColor.systemGray.cgColor)
            rendererContext.cgContext.fill(CGRect(origin: .zero, size: size))
        }
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw SeedError.imageEncodingFailed
        }

        let fileStore = PhotographFileStore(rootURL: rootURL)
        try fileStore.prepareDirectories()
        for index in 0..<count {
            let photographID = UUID()
            let url = fileStore.canonicalURL(for: photographID)
            try data.write(to: url, options: .atomic)
            try fileStore.applyCompleteProtection(to: url)

            let photograph = Photograph(
                id: photographID,
                createdAt: (visit.completedAt ?? visit.startedAt).addingTimeInterval(TimeInterval(index * 60)),
                pixelWidth: Int(size.width),
                pixelHeight: Int(size.height),
                byteCount: Int64(data.count),
                visitHorse: visitHorse
            )
            context.insert(photograph)
            visitHorse.photographs.append(photograph)
        }
        try DomainGraphValidator.save(context)
    }
}
#endif
