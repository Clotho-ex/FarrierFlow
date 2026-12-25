import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Invoice creation model", .serialized)
@MainActor
struct InvoiceCreationModelTests {
    @Test
    func newlyAmbiguousRecipientCannotGenerateUntilItsIdentityIsClear() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let context = graph.context
        let client = try #require(try context.existingModel(Client.self, for: graph.clientID))
        let barn = try #require(client.horses.first?.currentBarn)
        let composer = InvoiceCreationModel(clientID: graph.clientID, initiallySelectedVisitID: graph.firstVisitID)
        composer.load(in: context)
        #expect(composer.canGenerate)

        let duplicate = Client(name: "Alex Carter")
        context.insert(duplicate)
        for name in client.horses.map(\.name) {
            context.insert(Horse(name: name, client: duplicate, currentBarn: barn))
        }
        try DomainGraphValidator.save(context)

        #expect(composer.generate(in: context) == nil)
        #expect(composer.recipient?.isAmbiguous == true)
        #expect(composer.draft?.selectedVisitIDs == [graph.firstVisitID])
        #expect(!composer.canGenerate)
        #expect(try context.fetchCount(FetchDescriptor<Invoice>()) == 0)

        let directComposer = InvoiceCreationModel(
            clientID: graph.clientID, initiallySelectedVisitID: graph.firstVisitID, usesVisitRecipientContext: true)
        directComposer.load(in: context)
        #expect(directComposer.canGenerate)

        client.email = "alex@example.test"
        try DomainGraphValidator.save(context)
        composer.load(in: context)
        #expect(composer.recipient?.detail == "alex@example.test")
        #expect(composer.canGenerate)
    }

    @Test
    func selectAllStateTracksIndividualChoicesAndClearsOnlySelection() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let model = InvoiceCreationModel(clientID: graph.clientID)
        model.load(in: graph.context)
        let initial = try #require(model.draft)
        #expect(!model.areAllVisitsSelected)

        model.setAllVisitsSelected(true)
        #expect(model.areAllVisitsSelected)
        #expect(model.selectionSummary?.visitCount == 2)
        model.toggleVisit(graph.firstVisitID)
        #expect(!model.areAllVisitsSelected)
        model.toggleVisit(graph.firstVisitID)
        #expect(model.areAllVisitsSelected)

        model.setAllVisitsSelected(false)
        #expect(!model.areAllVisitsSelected)
        #expect(model.draft?.selectedVisitIDs.isEmpty == true)
        #expect(model.selectionSummary == nil)
        #expect(!model.canGenerate)
        #expect(model.draft?.invoiceDate == initial.invoiceDate)
        #expect(model.draft?.dueDate == initial.dueDate)
        #expect(model.draft?.note == initial.note)
    }

    @Test
    func historicalLocationWhitespaceDoesNotBlockCreatingInvoices() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let historicalVisit = try #require(
            try graph.context.existingModel(Visit.self, for: graph.secondVisitID)
        )
        historicalVisit.serviceLocationNameSnapshot = "  North Field  "
        historicalVisit.serviceLocationAddressSnapshot = "  24 Farm Lane  "
        try DomainGraphValidator.save(graph.context)
        let context = ModelContext(graph.container)
        let model = InvoiceCreationModel(
            clientID: graph.clientID, initiallySelectedVisitID: graph.firstVisitID
        )

        model.load(in: context)

        #expect(model.loadState == .loaded)
        #expect(model.draft?.selectedVisitIDs == [graph.firstVisitID])
        #expect(model.visitChoices.first { $0.id == graph.secondVisitID }?.serviceLocationName == "North Field")
        model.selectAll()
        let invoiceID = try #require(model.generate(in: context))
        let invoice = try #require(try context.existingModel(Invoice.self, for: invoiceID))
        let historicalGroup = try #require(
            invoice.invoiceVisits.first { $0.sourceVisit?.persistentModelID == graph.secondVisitID }
        )
        #expect(historicalGroup.serviceLocationNameSnapshot == "North Field")
        #expect(historicalGroup.serviceLocationAddressSnapshot == "24 Farm Lane")
        #expect(historicalVisit.serviceLocationNameSnapshot == "  North Field  ")
    }

    @Test
    func selectAllStaysOffWithoutEligibleVisits() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let client = Client(name: "No Work")
        graph.context.insert(client)
        try DomainGraphValidator.save(graph.context)
        let model = InvoiceCreationModel(clientID: client.persistentModelID)
        #expect(!model.areAllVisitsSelected)
        model.setAllVisitsSelected(true)
        #expect(model.draft == nil)
        model.load(in: graph.context)
        model.selectAll()
        #expect(!model.areAllVisitsSelected)
        #expect(model.draft?.selectedVisitIDs.isEmpty == true)
        #expect(!model.canGenerate)
    }

    @Test
    func secondaryPhoneExplainsRecoveryAndKeepsVisitSelection() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let device = UUID()
        let store = SyncJournalStore(container: graph.context.container)
        try store.bind(accountID: UUID(), workspaceID: UUID(), deviceID: device)
        try store.update { $0.invoicingDeviceID = UUID(); $0.invoicingGeneration = 1 }
        let model = InvoiceCreationModel(clientID: graph.clientID)
        model.load(in: graph.context)
        model.selectAll()
        let before = model.draft
        #expect(model.generate(in: graph.context, deviceIDProvider: { device }) == nil)
        #expect(model.draft?.selectedVisitIDs == before?.selectedVisitIDs)
        let message = model.alert.map { String(localized: $0.message) }
        #expect(message?.contains("Backup & Sync") == true)
        #expect(try graph.context.fetchCount(FetchDescriptor<Invoice>()) == 0)
    }

    @Test
    func loadDefaultsInvoiceDateAndNoteWithoutAddingADueDate() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let now = Date(timeIntervalSinceReferenceDate: 1_000)
        let model = InvoiceCreationModel(clientID: graph.clientID)

        model.load(in: graph.context, now: now)

        let loadedDraft = try #require(model.draft)
        #expect(model.loadState == .loaded)
        #expect(model.clientName == "Alex Carter")
        #expect(model.hasValidBusinessProfile)
        #expect(loadedDraft.invoiceDate == now)
        #expect(loadedDraft.dueDate == nil)
        #expect(loadedDraft.note == "Thank you.")
        #expect(loadedDraft.selectedVisitIDs.isEmpty)
        #expect(model.selectionSummary == nil)
        #expect(!model.canGenerate)

        model.selectAll()

        #expect(model.draft?.selectedVisitIDs == Set(model.visitChoices.map(\.id)))
        #expect(
            model.selectionSummary == InvoiceSelectionSummary(
                visitCount: 2,
                recordedServiceCount: 2,
                totalMinorUnits: try InvoiceDomainRules.checkedTotal(
                    model.visitChoices.map(\.subtotalMinorUnits)
                ),
                currencyCode: "USD"
            )
        )
        #expect(model.canGenerate)
        model.toggleVisit(graph.firstVisitID)
        #expect(model.draft?.selectedVisitIDs == [graph.secondVisitID])
        #expect(model.selectionSummary?.visitCount == 1)
        #expect(model.selectionSummary?.recordedServiceCount == 1)
    }

    @Test
    func initialLoadSelectsOnlyTheEligibleContextualVisit() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let model = InvoiceCreationModel(
            clientID: graph.clientID,
            initiallySelectedVisitID: graph.firstVisitID
        )

        model.load(
            in: graph.context,
            now: Date(timeIntervalSinceReferenceDate: 1_000)
        )

        #expect(model.draft?.selectedVisitIDs == [graph.firstVisitID])
        #expect(model.draft?.selectedVisitIDs.contains(graph.secondVisitID) == false)
        #expect(
            model.selectionSummary == InvoiceSelectionSummary(
                visitCount: 1,
                recordedServiceCount: 1,
                totalMinorUnits: 12_500,
                currencyCode: "USD"
            )
        )
        #expect(model.canGenerate)
    }

    @Test
    func reloadDoesNotReapplyContextAfterManualDeselection() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let model = InvoiceCreationModel(
            clientID: graph.clientID,
            initiallySelectedVisitID: graph.firstVisitID
        )
        model.load(
            in: graph.context,
            now: Date(timeIntervalSinceReferenceDate: 1_000)
        )

        model.toggleVisit(graph.firstVisitID)
        model.load(
            in: graph.context,
            now: Date(timeIntervalSinceReferenceDate: 2_000)
        )

        #expect(model.draft?.selectedVisitIDs.isEmpty == true)
        #expect(model.selectionSummary == nil)
        #expect(!model.canGenerate)
    }

    @Test
    func initialLoadIgnoresAContextualVisitThatIsNoLongerEligible() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let firstVisit = try #require(
            graph.context.model(for: graph.firstVisitID) as? Visit
        )
        let billedWorkItem = try #require(firstVisit.visitHorses.first?.workItems.first)
        let profile = try #require(
            graph.context.fetch(FetchDescriptor<BusinessProfile>()).first
        )
        let client = try #require(
            graph.context.model(for: graph.clientID) as? Client
        )
        let invoice = ModelFixtures.makeInvoice(
            number: 1,
            client: client,
            businessProfile: profile,
            in: graph.context
        )
        let invoiceVisit = ModelFixtures.makeInvoiceVisit(
            invoice: invoice,
            sourceVisit: firstVisit,
            in: graph.context
        )
        _ = try ModelFixtures.makeInvoiceLineItem(
            invoiceVisit: invoiceVisit,
            sourceWorkItem: billedWorkItem,
            in: graph.context
        )
        profile.nextInvoiceNumber = 2
        try DomainGraphValidator.save(graph.context)
        let model = InvoiceCreationModel(
            clientID: graph.clientID,
            initiallySelectedVisitID: graph.firstVisitID
        )

        model.load(
            in: graph.context,
            now: Date(timeIntervalSinceReferenceDate: 1_000)
        )

        #expect(model.visitChoices.map(\.id) == [graph.secondVisitID])
        #expect(model.draft?.selectedVisitIDs.isEmpty == true)
        #expect(!model.canGenerate)
    }

    @Test
    func reloadPreservesAnEditedNoteAndClearedDueDateWhileIntersectingSelection() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let model = InvoiceCreationModel(clientID: graph.clientID)
        model.load(in: graph.context, now: Date(timeIntervalSinceReferenceDate: 1_000))
        var draft = try #require(model.draft)
        draft.note = "A custom note"
        draft.dueDate = nil
        draft.selectedVisitIDs = [graph.firstVisitID, graph.secondVisitID]
        model.draft = draft

        let firstVisit = try #require(
            graph.context.model(for: graph.firstVisitID) as? Visit
        )
        let billedWorkItem = try #require(firstVisit.visitHorses.first?.workItems.first)
        let profile = try #require(
            graph.context.fetch(FetchDescriptor<BusinessProfile>()).first
        )
        let client = try #require(graph.context.model(for: graph.clientID) as? Client)
        let invoice = ModelFixtures.makeInvoice(
            number: 1,
            client: client,
            businessProfile: profile,
            in: graph.context
        )
        let invoiceVisit = ModelFixtures.makeInvoiceVisit(
            invoice: invoice,
            sourceVisit: firstVisit,
            in: graph.context
        )
        _ = try ModelFixtures.makeInvoiceLineItem(
            invoiceVisit: invoiceVisit,
            sourceWorkItem: billedWorkItem,
            in: graph.context
        )
        profile.nextInvoiceNumber = 2
        try DomainGraphValidator.save(graph.context)

        model.load(in: graph.context, now: Date(timeIntervalSinceReferenceDate: 2_000))

        #expect(model.draft?.note == "A custom note")
        #expect(model.draft?.dueDate == nil)
        #expect(model.draft?.selectedVisitIDs == [graph.secondVisitID])
    }

    @Test
    func missingBusinessProfileKeepsEligibilityVisibleButBlocksGeneration() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: false)
        let analytics = AnalyticsSpy()
        let model = InvoiceCreationModel(clientID: graph.clientID)

        model.load(in: graph.context, now: Date(timeIntervalSinceReferenceDate: 1_000))
        model.selectAll()

        #expect(model.loadState == .loaded)
        #expect(!model.hasValidBusinessProfile)
        #expect(!model.visitChoices.isEmpty)
        #expect(!model.canGenerate)
        #expect(model.generate(in: graph.context, analyticsClient: analytics) == nil)
        #expect(analytics.events.isEmpty)
    }

    @Test
    func successfulInvoiceGenerationReportsOnceAndARepeatedAttemptDoesNot() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let analytics = AnalyticsSpy()
        let model = InvoiceCreationModel(clientID: graph.clientID)
        model.load(in: graph.context, now: Date(timeIntervalSinceReferenceDate: 1_000))
        model.selectAll()

        let invoiceID = model.generate(
            in: graph.context,
            analyticsClient: analytics
        )

        #expect(invoiceID != nil)
        #expect(analytics.events == [.invoiceCreated])
        #expect(model.generate(in: graph.context, analyticsClient: analytics) == nil)
        #expect(analytics.events == [.invoiceCreated])

        let relaunchedContext = ModelContext(graph.container)
        let reconstructed = InvoiceCreationModel(clientID: graph.clientID)
        reconstructed.load(
            in: relaunchedContext,
            now: Date(timeIntervalSinceReferenceDate: 2_000)
        )
        reconstructed.selectAll()

        #expect(reconstructed.visitChoices.isEmpty)
        #expect(!reconstructed.canGenerate)
        #expect(reconstructed.generate(
            in: relaunchedContext,
            analyticsClient: analytics
        ) == nil)
        #expect(analytics.events == [.invoiceCreated])
    }

    @Test
    func reloadDoesNotRewriteOpenDraftAfterProfileIsCreated() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: false)
        let model = InvoiceCreationModel(clientID: graph.clientID)
        model.load(in: graph.context, now: Date(timeIntervalSinceReferenceDate: 1_000))
        #expect(model.draft?.note == "")

        _ = ModelFixtures.makeBusinessProfile(
            defaultInvoiceNote: "Thank you.",
            in: graph.context
        )
        try DomainGraphValidator.save(graph.context)

        model.load(in: graph.context, now: Date(timeIntervalSinceReferenceDate: 2_000))

        #expect(model.hasValidBusinessProfile)
        #expect(model.draft?.note == "")
        #expect(model.draft?.dueDate == nil)
    }

    @Test
    func ownerDueDefaultTracksInvoiceDateUntilUserOverridesOrClearsIt() throws {
        let graph = try makeCreationGraph(hasBusinessProfile: true)
        let profile = try #require(
            graph.context.fetch(FetchDescriptor<BusinessProfile>()).first
        )
        profile.defaultInvoiceDueDays = 30
        try DomainGraphValidator.save(graph.context)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let originalDate = Date(timeIntervalSinceReferenceDate: 1_000)
        let changedDate = Date(timeIntervalSinceReferenceDate: 90_000)
        let model = InvoiceCreationModel(clientID: graph.clientID)

        model.load(in: graph.context, now: originalDate)
        #expect(model.draft?.dueDate == nil)
        model.setDueDateEnabled(true, calendar: calendar)
        model.updateInvoiceDate(changedDate, calendar: calendar)

        let expectedDueDate = try InvoiceDateRules.defaultDueDate(
            for: changedDate,
            days: 30,
            calendar: calendar
        )
        #expect(model.draft?.dueDate == expectedDueDate)

        let override = Date(timeIntervalSinceReferenceDate: 200_000)
        model.updateDueDate(override)
        model.updateInvoiceDate(Date(timeIntervalSinceReferenceDate: 300_000), calendar: calendar)
        #expect(model.draft?.dueDate == override)

        model.setDueDateEnabled(false, calendar: calendar)
        model.updateInvoiceDate(Date(timeIntervalSinceReferenceDate: 400_000), calendar: calendar)
        #expect(model.draft?.dueDate == nil)
    }

    private func makeCreationGraph(
        hasBusinessProfile: Bool
    ) throws -> InvoiceCreationGraph {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let client = Client(name: "Alex Carter")
        let barn = Barn(name: "North Field")
        context.insert(client)
        context.insert(barn)
        let firstHorse = Horse(name: "Milo", client: client, currentBarn: barn)
        let secondHorse = Horse(name: "Atlas", client: client, currentBarn: barn)
        context.insert(firstHorse)
        context.insert(secondHorse)
        client.horses.append(contentsOf: [firstHorse, secondHorse])
        barn.horses.append(contentsOf: [firstHorse, secondHorse])
        let service = ModelFixtures.makeService(in: context)
        let firstVisit = ModelFixtures.makeVisit(
            startedAt: Date(timeIntervalSinceReferenceDate: 100),
            completedAt: Date(timeIntervalSinceReferenceDate: 150),
            appointment: ModelFixtures.makeAppointment(
                barn: barn,
                horses: [firstHorse],
                in: context
            ),
            in: context
        )
        let secondVisit = ModelFixtures.makeVisit(
            startedAt: Date(timeIntervalSinceReferenceDate: 200),
            completedAt: Date(timeIntervalSinceReferenceDate: 250),
            appointment: ModelFixtures.makeAppointment(
                barn: barn,
                horses: [secondHorse],
                in: context
            ),
            in: context
        )
        for visit in [firstVisit, secondVisit] {
            let visitHorse = try #require(visit.visitHorses.first)
            visitHorse.outcomeRawValue = VisitOutcome.serviced.rawValue
            _ = ModelFixtures.makeWorkItem(service: service, visitHorse: visitHorse, in: context)
        }
        if hasBusinessProfile {
            _ = ModelFixtures.makeBusinessProfile(in: context)
        }
        try DomainGraphValidator.save(context)

        return InvoiceCreationGraph(
            container: container,
            context: context,
            clientID: client.persistentModelID,
            firstVisitID: firstVisit.persistentModelID,
            secondVisitID: secondVisit.persistentModelID
        )
    }
}

private struct InvoiceCreationGraph {
    let container: ModelContainer
    let context: ModelContext
    let clientID: PersistentIdentifier
    let firstVisitID: PersistentIdentifier
    let secondVisitID: PersistentIdentifier
}
