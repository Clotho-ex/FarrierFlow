import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Invoice list model", .serialized)
@MainActor
struct InvoiceListModelTests {
    @Test
    func matchingContactAndHorseUseEligibleLocationInListAndComposer() throws {
        let graph = try makeMatchingClients(horseNames: ("Milo", "Milo"), phoneNumbers: ("5550100", "555-0100"),
            barnNames: ("North Field", "South Field"))

        let list = InvoiceListModel()
        list.load(in: graph.container.mainContext, locale: graph.locale)
        let north = try #require(list.readyClients.first { $0.id == graph.firstClientID })
        let south = try #require(list.readyClients.first { $0.id == graph.secondClientID })
        #expect(north.label(locale: graph.locale) == "Alex Carter · North Field")
        #expect(south.label(locale: graph.locale) == "Alex Carter · South Field")
        #expect(!north.isAmbiguous && !south.isAmbiguous)

        let composer = InvoiceCreationModel(clientID: south.id)
        composer.load(in: graph.container.mainContext, locale: graph.locale)
        #expect(composer.recipient == south)
        #expect(composer.visitChoices.map(\.serviceLocationName) == ["South Field"])
        composer.selectAll()
        #expect(composer.canGenerate)
    }

    @Test
    func identicalRenderedPhoneAndHorseAreQualifiedInListAndComposer() throws {
        let graph = try makeMatchingClients(horseNames: ("Scout", "5550100"), phoneNumbers: ("5550100", nil),
            barnNames: ("North Field", "North Field"))
        let list = InvoiceListModel()
        list.load(in: graph.container.mainContext, locale: graph.locale)

        let phone = try #require(list.readyClients.first { $0.id == graph.firstClientID })
        let horse = try #require(list.readyClients.first { $0.id == graph.secondClientID })
        #expect(phone.label(locale: graph.locale) == "Alex Carter · Phone · 5550100")
        #expect(horse.label(locale: graph.locale) == "Alex Carter · Horses · 5550100")
        #expect(!phone.isAmbiguous && !horse.isAmbiguous)
        for client in [phone, horse] {
            let composer = InvoiceCreationModel(clientID: client.id)
            composer.load(in: graph.container.mainContext, locale: graph.locale)
            #expect(composer.recipient == client)
            composer.selectAll()
            #expect(composer.canGenerate)
        }
    }

    @Test
    func emptyListOffersClientsWithEligibleCompletedWorkOnly() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Ready Client")
        let barn = Barn(name: "North Field")
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(client); context.insert(barn); context.insert(horse)
        client.horses = [horse]; barn.horses = [horse]
        let model = InvoiceListModel()
        try DomainGraphValidator.save(context)
        model.load(in: context)
        #expect(model.summaries.isEmpty && model.readyClients.isEmpty)
        let service = ModelFixtures.makeService(in: context)
        let visit = try completedVisit(horse: horse, barn: barn, service: service, startedAt: 100, in: context)
        try DomainGraphValidator.save(context)
        model.load(in: context)
        #expect(model.summaries.isEmpty)
        #expect(model.readyClients.map(\.id) == [client.persistentModelID])
        let profile = ModelFixtures.makeBusinessProfile(nextInvoiceNumber: 2, in: context)
        let invoice = ModelFixtures.makeInvoice(number: 1, client: client, businessProfile: profile, in: context)
        let group = ModelFixtures.makeInvoiceVisit(invoice: invoice, sourceVisit: visit, in: context)
        _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: group, sourceWorkItem: workItem(in: visit), in: context)
        try DomainGraphValidator.save(context)
        model.load(in: context)
        #expect(model.summaries.count == 1 && model.readyClients.isEmpty)
    }

    @Test
    func populatedAllInvoiceListStillOffersUninvoicedCompletedWork() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Ready Client")
        let barn = Barn(name: "North Field")
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(client); context.insert(barn); context.insert(horse)
        client.horses = [horse]; barn.horses = [horse]
        let service = ModelFixtures.makeService(in: context)
        let first = try completedVisit(horse: horse, barn: barn, service: service, startedAt: 100, in: context)
        _ = try completedVisit(horse: horse, barn: barn, service: service, startedAt: 200, in: context)
        let profile = ModelFixtures.makeBusinessProfile(nextInvoiceNumber: 2, in: context)
        let invoice = ModelFixtures.makeInvoice(number: 1, client: client, businessProfile: profile, in: context)
        let group = ModelFixtures.makeInvoiceVisit(invoice: invoice, sourceVisit: first, in: context)
        _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: group, sourceWorkItem: workItem(in: first), in: context)
        try DomainGraphValidator.save(context)

        let model = InvoiceListModel()
        model.load(in: context)
        #expect(model.summaries.map(\.number) == ["0001"])
        #expect(model.readyClients.map(\.id) == [client.persistentModelID])
        model.load(in: context, filter: .unpaid)
        #expect(model.summaries.count == 1)
        #expect(model.readyClients.isEmpty)
    }

    @Test
    func summariesUseSnapshotsAndDescendingInvoiceNumbers() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Current Client Name")
        let barn = Barn(name: "North Field")
        let horse = Horse(name: "Milo", client: client, currentBarn: barn)
        context.insert(client)
        context.insert(barn)
        context.insert(horse)
        client.horses.append(horse)
        barn.horses.append(horse)
        let profile = ModelFixtures.makeBusinessProfile(nextInvoiceNumber: 3, in: context)
        let service = ModelFixtures.makeService(in: context)
        let firstVisit = try completedVisit(
            horse: horse,
            barn: barn,
            service: service,
            startedAt: 100,
            in: context
        )
        let secondVisit = try completedVisit(
            horse: horse,
            barn: barn,
            service: service,
            startedAt: 200,
            in: context
        )
        let first = ModelFixtures.makeInvoice(number: 1, client: client, businessProfile: profile, in: context)
        let second = ModelFixtures.makeInvoice(number: 2, client: client, businessProfile: profile, in: context)
        let firstGroup = ModelFixtures.makeInvoiceVisit(invoice: first, sourceVisit: firstVisit, in: context)
        let secondGroup = ModelFixtures.makeInvoiceVisit(invoice: second, sourceVisit: secondVisit, in: context)
        _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: firstGroup, sourceWorkItem: try workItem(in: firstVisit), in: context)
        _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: secondGroup, sourceWorkItem: try workItem(in: secondVisit), in: context)
        client.name = "Renamed Client"
        try DomainGraphValidator.save(context)

        let model = InvoiceListModel()
        model.load(in: context, locale: Locale(identifier: "en_US"))

        #expect(model.loadState == .loaded)
        #expect(model.summaries.map(\.number) == ["0002", "0001"])
        #expect(model.summaries.map(\.clientName) == ["Current Client Name", "Current Client Name"])
        #expect(model.summaries.allSatisfy { $0.status == .unpaid })
        #expect(model.summaries.allSatisfy { $0.total == .available(12_500) })
    }

    private func completedVisit(horse: Horse, barn: Barn, service: Service, startedAt: TimeInterval, in context: ModelContext) throws -> Visit {
        let appointment = ModelFixtures.makeAppointment(barn: barn, horses: [horse], in: context)
        let visit = ModelFixtures.makeVisit(startedAt: Date(timeIntervalSinceReferenceDate: startedAt), completedAt: Date(timeIntervalSinceReferenceDate: startedAt + 10), appointment: appointment, in: context)
        let visitHorse = try #require(visit.visitHorses.first)
        visitHorse.outcomeRawValue = VisitOutcome.serviced.rawValue
        _ = ModelFixtures.makeWorkItem(service: service, visitHorse: visitHorse, in: context)
        return visit
    }

    private func makeMatchingClients(horseNames: (String, String), phoneNumbers: (String?, String?),
                                     barnNames: (String, String)) throws
        -> (container: ModelContainer, firstClientID: PersistentIdentifier, secondClientID: PersistentIdentifier, locale: Locale) {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let firstClient = Client(name: "Alex Carter", phone: phoneNumbers.0)
        let secondClient = Client(name: "Alex Carter", phone: phoneNumbers.1)
        let firstBarn = Barn(name: barnNames.0)
        let secondBarn = barnNames.0 == barnNames.1 ? firstBarn : Barn(name: barnNames.1)
        context.insert(firstClient)
        context.insert(secondClient)
        context.insert(firstBarn)
        if secondBarn !== firstBarn { context.insert(secondBarn) }
        let firstHorse = Horse(name: horseNames.0, client: firstClient, currentBarn: firstBarn)
        let secondHorse = Horse(name: horseNames.1, client: secondClient, currentBarn: secondBarn)
        context.insert(firstHorse)
        context.insert(secondHorse)
        _ = ModelFixtures.makeBusinessProfile(in: context)
        let service = ModelFixtures.makeService(in: context)
        _ = try completedVisit(horse: firstHorse, barn: firstBarn, service: service, startedAt: 100, in: context)
        _ = try completedVisit(horse: secondHorse, barn: secondBarn, service: service, startedAt: 200, in: context)
        try DomainGraphValidator.save(context)
        return (container, firstClient.persistentModelID, secondClient.persistentModelID, Locale(identifier: "en_US"))
    }

    private func workItem(in visit: Visit) throws -> WorkItem {
        try #require(visit.visitHorses.first?.workItems.first)
    }
}
