import Combine
import Foundation
import SwiftData
import Testing
@testable import FarrierFlow

@Suite("Visit editor")
@MainActor
struct VisitEditorModelTests {
    @Test
    func matchingHorseRecordsCannotReceiveWorkUntilOneIsRenamed() throws {
        let graph = try makeVisitGraph(includesDefaultService: false)
        let edit = ModelContext(graph.container)
        let horses = try edit.fetch(FetchDescriptor<Horse>())
        let scout = try #require(horses.first { $0.name == "Scout" })
        let milo = try #require(horses.first { $0.name == "Milo" })
        scout.name = "Milo"
        milo.safetyNotes = "No safety issues."
        scout.safetyNotes = "No special handling."
        let trim = ModelFixtures.makeService(name: "Trim", defaultAmountMinorUnits: 5_000, in: edit)
        let frontShoes = ModelFixtures.makeService(name: "Front Shoes", defaultAmountMinorUnits: 13_500, in: edit)
        let persistedAppointment = try edit.existingModel(Appointment.self, for: graph.appointmentID)
        let appointment = try #require(persistedAppointment)
        for member in appointment.appointmentHorses {
            member.plannedService = member.horse?.persistentModelID == milo.persistentModelID ? frontShoes : trim
        }
        try DomainGraphValidator.save(edit)

        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let draft = try #require(model.draft)
        #expect(draft.horses.count == 2)
        #expect(Set(draft.horses.compactMap { $0.plannedService?.name }) == ["Front Shoes", "Trim"])
        let bothAreAmbiguous = model.recordingIdentities.values.allSatisfy { $0.isAmbiguous }
        #expect(bothAreAmbiguous)
        let blocked = try #require(draft.horses.first { $0.horseID == scout.persistentModelID })
        #expect(!model.addService(trim.persistentModelID, to: blocked.id))
        #expect(!model.requestOutcomeChange(for: blocked.id, to: .notServiced))
        model.setWorkNotes("A note assigned without identifying the horse", for: blocked.id)
        #expect(model.draft == draft)

        var bypass = draft
        bypass.horses[0].outcome = .notServiced
        model.draft = bypass
        #expect(!model.saveProgress())

        scout.name = "Milo Scout"
        try DomainGraphValidator.save(edit)
        model.load()
        #expect(model.draft?.horses.allSatisfy { $0.outcome == .pending } == true)
        #expect(model.addService(trim.persistentModelID, to: blocked.id))
        #expect(model.saveProgress())
        model.load()
        let persisted = try #require(model.draft)
        let recorded = try #require(persisted.horses.first { $0.id == blocked.id })
        let untouched = try #require(persisted.horses.first { $0.id != blocked.id })
        #expect(recorded.horseName == "Milo Scout")
        #expect(recorded.workItems.map(\.serviceNameSnapshot) == ["Trim"])
        #expect(untouched.workItems.isEmpty)
        #expect(untouched.outcome == .pending)
    }

    @Test
    func aHorseRenameThatMakesIdentityAmbiguousInvalidatesUnsavedWork() throws {
        let graph = try makeVisitGraph(includesDefaultService: false)
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let milo = try #require(model.draft?.horses.first { $0.horseName == "Milo" })
        #expect(model.requestOutcomeChange(for: milo.id, to: .notServiced))

        let edit = ModelContext(graph.container)
        let horses = try edit.fetch(FetchDescriptor<Horse>())
        let scout = try #require(horses.first { $0.name == "Scout" })
        scout.name = "Milo"
        try DomainGraphValidator.save(edit)

        #expect(!model.saveProgress())
        let persisted = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: ModelContext(graph.container))
        #expect(persisted.horses.allSatisfy { $0.outcome == .pending })
    }

    @Test
    func serviceProgressSurvivesSaveAndReloadBeforeChoosingOutcomes() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        #expect(model.recordedServiceCount == 1)
        #expect(model.pendingOutcomeCount == 2)
        #expect(model.recordedHorseCount == 0)
        var draft = try #require(model.draft)
        draft.horses[0].workNotes = "Saved work in progress"
        model.draft = draft
        model.saveProgress()
        #expect(model.alert == nil)
        model.load()
        #expect(model.recordedServiceCount == 1)
        #expect(model.pendingOutcomeCount == 2)
        #expect(model.notServicedHorseCount == 0)
        #expect(!model.canComplete)
        let scout = try #require(model.draft?.horses.first { $0.horseName == "Scout" })
        _ = model.requestOutcomeChange(for: scout.id, to: .notServiced)
        #expect(model.notServicedHorseCount == 1)
        #expect(model.recordedServiceCount == 1)
    }

    @Test
    func saveProgressPersistsOnceAndPublishesOneSaveNotification() throws {
        let graph = try makeVisitGraph()
        let context = ModelContext(graph.container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: context)
        draft.horses[0].workNotes = "Saved once"

        var saveNotificationCount = 0
        let observer = NotificationCenter.default.publisher(for: ModelContext.didSave)
            .sink { _ in saveNotificationCount += 1 }
        defer { observer.cancel() }

        let saved = try VisitSaveUseCase.saveProgress(draft: draft, in: context)

        #expect(saveNotificationCount == 1)
        #expect(saved.horses[0].workNotes == "Saved once")

        let reopened = try VisitSaveUseCase.loadDraft(
            visitID: graph.visitID,
            in: ModelContext(graph.container)
        )
        #expect(reopened.horses[0].workNotes == "Saved once")
    }

    @Test
    func saveProgressStillRejectsInvalidUnrelatedGraphAtPersistenceBoundary() throws {
        let graph = try makeVisitGraph()
        let context = ModelContext(graph.container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: context)
        draft.horses[0].workNotes = "Must roll back"
        let unrelatedClient = Client(name: "Unrelated")
        let unrelatedBarn = Barn(name: "Unrelated")
        let invalidHorse = Horse(
            name: "Invalid",
            client: unrelatedClient,
            currentBarn: unrelatedBarn
        )
        context.insert(unrelatedClient)
        context.insert(unrelatedBarn)
        context.insert(invalidHorse)
        invalidHorse.client = nil

        let reconciled = try VisitSaveUseCase.loadDraftForMutationReconciliation(
            visitID: graph.visitID,
            in: context
        )
        #expect(reconciled.visitID == graph.visitID)

        #expect(throws: DomainGraphViolation.horseMissingClient) {
            try VisitSaveUseCase.saveProgress(draft: draft, in: context)
        }

        let reopened = try VisitSaveUseCase.loadDraft(
            visitID: graph.visitID,
            in: ModelContext(graph.container)
        )
        #expect(reopened.horses[0].workNotes.isEmpty)
    }

    @Test
    func completionStillRejectsInvalidInvoiceGraphAndRollsBackVisit() throws {
        let graph = try makeVisitGraph()
        let context = ModelContext(graph.container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: context)
        draft.horses[try horseIndex(named: "Milo", in: draft)].outcome = .serviced
        draft.horses[try horseIndex(named: "Scout", in: draft)].outcome = .notServiced

        _ = ModelFixtures.makeBusinessProfile(nextInvoiceNumber: 2, in: context)
        context.insert(
            Invoice(
                number: 1,
                invoiceDate: Date(timeIntervalSinceReferenceDate: 150),
                clientNameSnapshot: "Invalid",
                businessNameSnapshot: "Alex Carter Farrier",
                currencyCode: "USD",
                client: nil
            )
        )

        #expect(throws: DomainGraphViolation.invoiceHasNoVisit) {
            try VisitSaveUseCase.complete(
                draft: draft,
                completedAt: Date(timeIntervalSinceReferenceDate: 200),
                in: context
            )
        }

        let verification = ModelContext(graph.container)
        let visit = try #require(verification.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == nil)
        #expect(try verification.fetchCount(FetchDescriptor<Invoice>()) == 0)
    }

    @Test
    func sharedClientUsesEveryVisitHorseAndSavedTotalExcludesUnsavedEdits() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        #expect(model.sharedClientName == model.horseContext.values.first?.clientName)
        #expect(model.sharedClientName != nil)
        #expect(model.savedRecordedTotal == .available(minorUnits: 12_500, currencyCode: "USD"))
        let milo = try #require(model.draft?.horses.first { $0.horseName == "Milo" })
        _ = model.requestOutcomeChange(for: milo.id, to: .serviced)
        #expect(model.savedRecordedTotal == .available(minorUnits: 12_500, currencyCode: "USD"))
        model.saveProgress()
        #expect(model.alert == nil)
        #expect(model.savedRecordedTotal == .available(minorUnits: 12_500, currencyCode: "USD"))
        var draft = try #require(model.draft)
        let index = try horseIndex(named: "Milo", in: draft)
        draft.horses[index].workItems[0].amountMinorUnits = 15_000
        model.draft = draft
        #expect(model.savedRecordedTotal == .available(minorUnits: 12_500, currencyCode: "USD"))
        model.saveProgress()
        #expect(model.savedRecordedTotal == .available(minorUnits: 15_000, currencyCode: "USD"))
        model.load()
        #expect(model.savedRecordedTotal == .available(minorUnits: 15_000, currencyCode: "USD"))
    }

    @Test
    func recordedTotalAllowsSharedServicesAcrossHorsesButRefusesMixedCurrenciesInvalidWorkAndOverflow() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        var draft = try #require(model.draft)
        let milo = try horseIndex(named: "Milo", in: draft)
        let scout = try horseIndex(named: "Scout", in: draft)
        let service = try #require(draft.horses[milo].workItems.first)
        draft.horses[milo].outcome = .serviced
        draft.horses[scout].outcome = .serviced
        draft.horses[scout].workItems = [WorkItemDraft(serviceID: service.serviceID,
            serviceNameSnapshot: service.serviceNameSnapshot, amountMinorUnits: 12_500)]
        #expect(draft.recordedTotal == .available(minorUnits: 25_000, currencyCode: "USD"))
        draft.horses[scout].workItems = [WorkItemDraft(serviceID: service.serviceID,
            serviceNameSnapshot: service.serviceNameSnapshot, amountMinorUnits: 12_500, currencyCode: "EUR")]
        #expect(draft.recordedTotal == .unavailable)
        draft.horses[scout].workItems = [WorkItemDraft(serviceID: service.serviceID,
            serviceNameSnapshot: service.serviceNameSnapshot, amountMinorUnits: 12_500)]
        draft.horses[scout].workItems[0].amountMinorUnits = Int64.max
        #expect(draft.recordedTotal == .unavailable)
        draft.horses[scout].workItems[0].amountMinorUnits = -1
        #expect(draft.recordedTotal == .unavailable)
        draft.horses[scout].outcome = .pending
        #expect(draft.recordedTotal == .unavailable)
        draft.horses[scout].workItems = []
        #expect(draft.recordedTotal == .available(minorUnits: 12_500, currencyCode: "USD"))
        draft.horses[milo].workItems[0].amountMinorUnits = 0
        #expect(draft.recordedTotal == .available(minorUnits: 0, currencyCode: "USD"))
    }

    @Test
    func progressUsesRecordedOutcomesAndKeepsTheVisitLocationSnapshot() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        #expect(model.serviceLocationName == "North Field")
        #expect(model.recordedHorseCount == 0)
        let draft = try #require(model.draft)
        let milo = try #require(draft.horses.first { $0.horseName == "Milo" })
        let scout = try #require(draft.horses.first { $0.horseName == "Scout" })
        #expect(!milo.workItems.isEmpty)
        #expect(!milo.hasRecordedOutcome)
        _ = model.requestOutcomeChange(for: scout.id, to: .serviced)
        #expect(model.recordedHorseCount == 0)
        #expect(!model.canComplete)
        _ = model.requestOutcomeChange(for: milo.id, to: .serviced)
        #expect(model.recordedHorseCount == 1)
        _ = model.requestOutcomeChange(for: scout.id, to: .notServiced)
        #expect(model.recordedHorseCount == 2)
        #expect(model.canComplete)
        let context = graph.container.mainContext
        let barn = try #require(try context.existingModel(Barn.self, for: graph.barnID))
        barn.name = "Renamed Barn"
        try DomainGraphValidator.save(context)
        model.load()
        #expect(model.serviceLocationName == "North Field")
        #expect(model.recordedHorseCount == 0)
    }

    @Test
    func sameNamedHorsesRetainDistinctSavedOwnersAndHandlingNotesOutsideTheDraft() throws {
        let container = try ModelContainerFactory.inMemoryTest()
        let context = container.mainContext
        let first = Client(name: "Jordan"), second = Client(name: "Casey"), barn = Barn(name: "North Field")
        context.insert(first)
        context.insert(second)
        context.insert(barn)
        let horses = [first, second].map { client in
            let horse = Horse(name: "Peanut", safetyNotes: client === first ? "Needs a quiet approach" : nil,
                client: client, currentBarn: barn)
            context.insert(horse)
            client.horses.append(horse)
            barn.horses.append(horse)
            return horse
        }
        let appointment = ModelFixtures.makeAppointment(barn: barn, horses: horses, in: context)
        try DomainGraphValidator.save(context)
        let visitID = try VisitStartUseCase.start(appointmentID: appointment.persistentModelID, now: .now, in: container)
        let model = VisitEditorModel(visitID: visitID, in: container)
        model.load()
        #expect(model.loadState == .loaded)
        #expect(Set(model.horseContext.values.compactMap(\.clientName)) == ["Jordan", "Casey"])
        #expect(model.horseContext.values.filter { $0.safetyNotes == "Needs a quiet approach" }.count == 1)
        #expect(model.draft?.horses.count == 2)
        #expect(model.draft?.horses.allSatisfy { $0.horseName == "Peanut" && $0.outcome == .pending } == true)
        #expect(!model.isDirty)
        #expect(model.sharedClientName == nil)
        second.name = first.name
        try DomainGraphValidator.save(context)
        model.load()
        #expect(model.sharedClientName == nil)
    }

    @Test
    func loadStateRetainsPreviouslyLoadedDraftAfterFailureAndRetry() throws {
        let graph = try makeVisitGraph()
        var loadCount = 0
        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            loading: { visitID, context in
                loadCount += 1
                if loadCount == 2 {
                    throw VisitEditorTestFailure.unavailable
                }
                return try VisitEditorModel.loadDraft(visitID: visitID, in: context)
            }
        )

        #expect(model.loadState == .loading)
        #expect(model.draft == nil)

        model.load()
        let loadedDraft = try #require(model.draft)
        #expect(model.loadState == .loaded)
        #expect(model.lastSavedDraft == loadedDraft)
        #expect(!model.isDirty)

        model.load()

        #expect(model.loadState == .failed)
        #expect(model.draft == loadedDraft)
        #expect(model.lastSavedDraft == loadedDraft)
        #expect(model.alert != nil)

        model.retry()

        #expect(model.loadState == .loaded)
        #expect(model.draft == loadedDraft)
        #expect(model.lastSavedDraft == loadedDraft)
        #expect(model.alert == nil)
    }

    @Test
    func saveProgressPersistsNormalizedDraftAndUpdatesDirtyBaseline() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()

        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        draft.horses[miloIndex].outcome = .serviced
        draft.horses[miloIndex].workNotes = "  Front shoes  "
        model.draft = draft

        #expect(model.isDirty)
        #expect(model.canSaveProgress)
        #expect(model.saveProgress())
        #expect(!model.isDirty)
        #expect(model.draft == model.lastSavedDraft)

        let verificationContext = ModelContext(graph.container)
        let visit = try #require(
            verificationContext.model(for: graph.visitID) as? Visit
        )
        let servicedHorse = try #require(
            visit.visitHorses.first(where: { $0.horse?.name == "Milo" })
        )
        #expect(servicedHorse.outcomeRawValue == VisitOutcome.serviced.rawValue)
        #expect(servicedHorse.workNotes == "Front shoes")
        #expect(visit.completedAt == nil)
    }

    @Test
    func workItemEditsExcludeUsedAndArchivedServicesAndPersistAtomically() throws {
        let graph = try makeVisitGraph()
        let setupContext = ModelContext(graph.container)
        let trim = ModelFixtures.makeService(
            name: "Trim",
            defaultAmountMinorUnits: 8_000,
            in: setupContext
        )
        let pads = ModelFixtures.makeService(
            name: "Pads",
            defaultAmountMinorUnits: 3_500,
            in: setupContext
        )
        _ = ModelFixtures.makeService(
            name: "Archived Service",
            defaultAmountMinorUnits: 2_000,
            isArchived: true,
            in: setupContext
        )
        try DomainGraphValidator.save(setupContext)

        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let milo = try #require(model.draft?.horses.first(where: { $0.horseName == "Milo" }))
        let defaultWorkItem = try #require(milo.workItems.first)

        let initialEligible = model.eligibleServices(for: milo.id)
        #expect(initialEligible.map(\.id).contains(trim.persistentModelID))
        #expect(initialEligible.map(\.id).contains(pads.persistentModelID))
        #expect(!initialEligible.map(\.id).contains(defaultWorkItem.serviceID))
        #expect(!initialEligible.contains(where: { $0.name == "Archived Service" }))

        #expect(model.addService(trim.persistentModelID, to: milo.id))
        #expect(!model.addService(trim.persistentModelID, to: milo.id))
        let addedWorkItem = try #require(
            model.draft?.horses.first(where: { $0.id == milo.id })?.workItems
                .first(where: { $0.serviceID == trim.persistentModelID })
        )
        #expect(model.replaceWorkItem(addedWorkItem.id, with: pads.persistentModelID, for: milo.id))
        #expect(model.saveProgress())

        let verificationContext = ModelContext(graph.container)
        let visit = try #require(verificationContext.model(for: graph.visitID) as? Visit)
        let visitHorse = try #require(visit.visitHorses.first(where: { $0.horse?.name == "Milo" }))
        #expect(visitHorse.workItems.count == 2)
        #expect(visitHorse.workItems.contains {
            $0.service?.persistentModelID == defaultWorkItem.serviceID
                && $0.amountMinorUnits == defaultWorkItem.amountMinorUnits
        })
        #expect(visitHorse.workItems.contains {
            $0.service?.persistentModelID == pads.persistentModelID
                && $0.serviceNameSnapshot == "Pads"
                && $0.amountMinorUnits == 3_500
        })
        #expect(visitHorse.workItems.allSatisfy { workItem in
            workItem.service?.workItems.contains(where: { $0.persistentModelID == workItem.persistentModelID }) == true
        })

        let persistedDraft = try #require(model.draft)
        let workItemToRemove = try #require(
            persistedDraft.horses.first(where: { $0.id == milo.id })?.workItems
                .first(where: { $0.serviceID == pads.persistentModelID })
        )
        #expect(model.removeWorkItem(workItemToRemove.id, from: milo.id))
        #expect(model.saveProgress())

        let afterRemovalContext = ModelContext(graph.container)
        let afterRemovalVisit = try #require(afterRemovalContext.model(for: graph.visitID) as? Visit)
        let afterRemovalHorse = try #require(
            afterRemovalVisit.visitHorses.first(where: { $0.horse?.name == "Milo" })
        )
        #expect(afterRemovalHorse.workItems.count == 1)
        try DomainGraphValidator.validateAll(in: afterRemovalContext)
    }

    @Test
    func noEligibleServicesLeavesDraftUnchangedForExplicitCreation() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let milo = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Milo" })
        )

        #expect(model.eligibleServices(for: milo.id).isEmpty)
        #expect(milo.workItems.count == 1)
    }

    @Test
    func soleEligibleServiceRequiresExplicitSelectionAndUsesItsDefaultPrice() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let scout = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Scout" })
        )

        let beforeSelection = model.draft
        let choice = try #require(model.eligibleServices(for: scout.id).first)
        #expect(model.draft == beforeSelection)
        #expect(model.addService(choice.id, to: scout.id))
        let workItem = try #require(
            model.draft?.horses.first(where: { $0.id == scout.id })?.workItems.first
        )
        #expect(workItem.serviceNameSnapshot == "Front Shoes")
        #expect(workItem.amountMinorUnits == 12_500)
        #expect(!model.addService(try #require(workItem.serviceID), to: scout.id))
    }

    @Test
    func multipleEligibleServicesDoNotModifyTheDraft() throws {
        let graph = try makeVisitGraph()
        let context = ModelContext(graph.container)
        _ = ModelFixtures.makeService(
            name: "Trim",
            defaultAmountMinorUnits: 8_000,
            in: context
        )
        try DomainGraphValidator.save(context)
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let scout = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Scout" })
        )

        #expect(model.eligibleServices(for: scout.id).count == 2)
        #expect(
            model.draft?.horses.first(where: { $0.id == scout.id })?.workItems.isEmpty
                == true
        )
    }

    @Test
    func explicitServiceChoicesExcludeArchivedServices() throws {
        let graph = try makeVisitGraph(includesDefaultService: false)
        let context = ModelContext(graph.container)
        _ = ModelFixtures.makeService(
            name: "Archived Trim",
            defaultAmountMinorUnits: 8_000,
            isArchived: true,
            in: context
        )
        try DomainGraphValidator.save(context)
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let milo = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Milo" })
        )

        #expect(model.eligibleServices(for: milo.id).isEmpty)
    }

    @Test
    func failedWorkItemSaveKeepsDraftAndRollsBackAllWorkItemMutations() throws {
        let graph = try makeVisitGraph()
        let setupContext = ModelContext(graph.container)
        let service = ModelFixtures.makeService(name: "Trim", in: setupContext)
        try DomainGraphValidator.save(setupContext)
        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            saving: { _, _ in throw VisitEditorTestFailure.unavailable }
        )
        model.load()
        let milo = try #require(model.draft?.horses.first(where: { $0.horseName == "Milo" }))

        #expect(model.addService(service.persistentModelID, to: milo.id))
        let editedDraft = try #require(model.draft)
        #expect(!model.saveProgress())
        #expect(model.draft == editedDraft)

        let verificationContext = ModelContext(graph.container)
        let visit = try #require(verificationContext.model(for: graph.visitID) as? Visit)
        let visitHorse = try #require(visit.visitHorses.first(where: { $0.horse?.name == "Milo" }))
        #expect(visitHorse.workItems.count == 1)
        #expect(!visitHorse.workItems.contains { $0.service?.persistentModelID == service.persistentModelID })
    }

    @Test
    func batchWorkChoicesExposeOnlyValidSourcesAndExplainEveryTarget() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let milo = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Milo" })
        )
        let scout = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Scout" })
        )

        #expect(model.batchWorkSourceChoices.isEmpty)
        #expect(!model.canApplyWorkToHorses)

        #expect(model.requestOutcomeChange(for: milo.id, to: .serviced))

        #expect(model.batchWorkSourceChoices.map(\.horseName) == ["Milo"])
        #expect(model.canApplyWorkToHorses)
        let eligibleTarget = try #require(
            model.batchWorkTargetChoices(for: milo.id).first(where: { $0.id == scout.id })
        )
        #expect(eligibleTarget.violation == nil)

        #expect(model.requestOutcomeChange(for: scout.id, to: .notServiced))
        let ineligibleTarget = try #require(
            model.batchWorkTargetChoices(for: milo.id).first(where: { $0.id == scout.id })
        )
        #expect(ineligibleTarget.violation == .targetMustBePending)
        #expect(!model.canApplyWorkToHorses)
    }

    @Test
    func applyingRecordedWorkPublishesOneAtomicDirtyDraftAndEnablesCompletion() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let baseline = try #require(model.draft)
        let milo = try #require(
            baseline.horses.first(where: { $0.horseName == "Milo" })
        )
        let scout = try #require(
            baseline.horses.first(where: { $0.horseName == "Scout" })
        )
        #expect(model.requestOutcomeChange(for: milo.id, to: .serviced))
        let sourceBeforeApply = try #require(
            model.draft?.horses.first(where: { $0.id == milo.id })
        )

        #expect(model.applyRecordedWork(from: milo.id, to: [scout.id]))

        let updated = try #require(model.draft)
        let source = try #require(updated.horses.first(where: { $0.id == milo.id }))
        let target = try #require(updated.horses.first(where: { $0.id == scout.id }))
        #expect(source == sourceBeforeApply)
        #expect(target.outcome == .serviced)
        #expect(target.workNotes.isEmpty)
        #expect(target.workItems.map(\.serviceID) == source.workItems.map(\.serviceID))
        #expect(target.workItems.map(\.amountMinorUnits) == source.workItems.map(\.amountMinorUnits))
        #expect(target.workItems.map(\.id) != source.workItems.map(\.id))
        #expect(model.isDirty)
        #expect(model.canComplete)
        #expect(model.alert == nil)
    }

    @Test
    func undoingBatchWorkKeepsUnrelatedChangesAndStopsAfterSaving() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let source = try #require(model.draft?.horses.first { $0.horseName == "Milo" })
        let target = try #require(model.draft?.horses.first { $0.horseName == "Scout" })
        #expect(model.requestOutcomeChange(for: source.id, to: .serviced))
        #expect(model.applyRecordedWork(from: source.id, to: [target.id]))
        let receipt = try #require(model.lastBatchWorkReceipt)
        #expect(receipt.horseCount == 1)
        model.setWorkNotes("An unrelated edit", for: source.id)
        #expect(model.canUndoLastBatchWork)
        #expect(model.undoBatchWork(id: receipt.id))
        #expect(model.lastBatchWorkReceipt == nil)
        let updated = try #require(model.draft)
        #expect(updated.horses.first { $0.id == target.id } == target)
        #expect(updated.horses.first { $0.id == source.id }?.workNotes == "An unrelated edit")

        #expect(model.applyRecordedWork(from: source.id, to: [target.id]))
        let savedReceipt = try #require(model.lastBatchWorkReceipt)
        #expect(model.saveProgress())
        #expect(!model.canUndoLastBatchWork)
        #expect(!model.undoBatchWork(id: savedReceipt.id))
    }

    @Test
    func aNewRemovedServiceCannotBeRestoredAfterItsCatalogEntryIsArchived() throws {
        let graph = try makeVisitGraph(includesDefaultService: false)
        let edit = ModelContext(graph.container)
        let service = ModelFixtures.makeService(name: "Trim", in: edit)
        try DomainGraphValidator.save(edit)
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        let horse = try #require(model.draft?.horses.first { $0.horseName == "Milo" })
        #expect(model.addService(service.persistentModelID, to: horse.id))
        let recorded = try #require(model.draft?.horses.first { $0.id == horse.id }?.workItems.first)
        #expect(model.removeWorkItem(recorded.id, from: horse.id))
        let receipt = try #require(model.lastServiceRemovalReceipt)
        let removed = try #require(model.draft)
        service.isArchived = true
        try DomainGraphValidator.save(edit)

        #expect(!model.undoServiceRemoval(id: receipt.id))
        #expect(model.draft == removed)
        #expect(model.lastServiceRemovalReceipt?.id == receipt.id)
    }

    @Test
    func reviewedBatchDoesNotCopyWorkAfterTheSourcePriceChanges() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        let locale = Locale(identifier: "en_US")
        model.load()
        let draft = try #require(model.draft)
        let milo = try #require(draft.horses.first { $0.horseName == "Milo" })
        #expect(model.requestOutcomeChange(for: milo.id, to: .serviced))
        #expect(model.saveProgress())

        let reviewedSource = try #require(model.batchWorkSourceChoices(locale: locale).first)
        let reviewedTarget = try #require(model.batchWorkTargetChoices(for: reviewedSource.id, locale: locale).first)

        let otherContext = ModelContext(graph.container)
        var updated = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: otherContext)
        let sourceIndex = try horseIndex(named: "Milo", in: updated)
        updated.horses[sourceIndex].workItems[0].amountMinorUnits += 500
        _ = try VisitSaveUseCase.saveProgress(draft: updated, in: otherContext)

        #expect(!model.applyReviewedWork(from: reviewedSource, to: [reviewedTarget], locale: locale))
        #expect(model.alert?.title == "Work Choices Changed")
        let refreshed = try #require(model.draft)
        let target = try #require(refreshed.horses.first { $0.id == reviewedTarget.id })
        #expect(target.outcome == .pending)
        #expect(target.workItems.isEmpty)
        let source = try #require(refreshed.horses.first { $0.id == reviewedSource.id })
        #expect(source.workItems.first?.amountMinorUnits == updated.horses[sourceIndex].workItems[0].amountMinorUnits)
    }

    @Test
    func invalidOrFailedBatchWorkPreservesTheRecoverableDraft() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            saving: { _, _ in throw VisitEditorTestFailure.unavailable }
        )
        model.load()
        let milo = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Milo" })
        )
        let scout = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Scout" })
        )
        #expect(model.requestOutcomeChange(for: milo.id, to: .serviced))
        let beforeInvalidApply = try #require(model.draft)

        #expect(!model.applyRecordedWork(from: milo.id, to: []))
        #expect(model.draft == beforeInvalidApply)
        #expect(model.alert?.title == "Couldn’t Apply Work")

        #expect(model.applyRecordedWork(from: milo.id, to: [scout.id]))
        let batchDraft = try #require(model.draft)
        #expect(!model.saveProgress())
        #expect(model.draft == batchDraft)
        #expect(model.isDirty)
        #expect(model.alert?.title == "Couldn’t Save Progress")
    }

    @Test
    func correctionModeNeverOffersOrAppliesBatchWork() throws {
        let graph = try makeVisitGraph()
        try completeVisit(
            graph: graph,
            completedAt: Date(timeIntervalSinceReferenceDate: 200)
        )
        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            mode: .correction
        )
        model.load()
        let draft = try #require(model.draft)
        let sourceID = try #require(
            draft.horses.first(where: { $0.horseName == "Milo" })?.id
        )
        let targetID = try #require(
            draft.horses.first(where: { $0.horseName == "Scout" })?.id
        )

        #expect(model.batchWorkSourceChoices.isEmpty)
        #expect(!model.canApplyWorkToHorses)
        #expect(!model.applyRecordedWork(from: sourceID, to: [targetID]))
        #expect(model.draft == draft)
    }

    @Test
    func aServicedHorseCannotBeMarkedNotServicedUntilWorkIsRemoved() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        var draft = try #require(model.draft)
        let index = try horseIndex(named: "Milo", in: draft)
        let horseID = draft.horses[index].id
        draft.horses[index].outcome = .serviced
        draft.horses[index].workNotes = "Watch for tenderness"
        model.draft = draft
        #expect(!model.requestOutcomeChange(for: horseID, to: .notServiced))
        #expect(model.draft == draft)
    }

    @Test
    func failedProgressSavePreservesDraftAndCannotLeakIntoLaterSaveOrReopen() throws {
        let directory = try TemporaryStoreFixtures.makeDirectory(
            prefix: "FarrierFlow-Failed-Visit-Progress-"
        )
        let storeURL = directory.appending(path: "FarrierFlow.store")

        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
            let graph = try makeVisitGraph(in: container.mainContext, container: container)
            let model = VisitEditorModel(
                visitID: graph.visitID,
                in: container,
                saving: { _, _ in throw VisitEditorTestFailure.unavailable }
            )
            model.load()

            var draft = try #require(model.draft)
            let miloIndex = try horseIndex(named: "Milo", in: draft)
            draft.horses[miloIndex].outcome = .serviced
            draft.horses[miloIndex].workNotes = "Unsaved work"
            model.draft = draft

            #expect(!model.saveProgress())
            #expect(model.isDirty)
            #expect(model.draft == draft)

            let verificationContext = ModelContext(container)
            let visit = try #require(
                verificationContext.model(for: graph.visitID) as? Visit
            )
            #expect(visit.completedAt == nil)
            #expect(visit.visitHorses.allSatisfy {
                $0.outcomeRawValue == VisitOutcome.pending.rawValue && $0.workNotes == nil
            })

            let unrelatedContext = ModelContext(container)
            let client = try #require(unrelatedContext.fetch(FetchDescriptor<Client>()).first)
            client.notes = "Unrelated later save"
            try DomainGraphValidator.save(unrelatedContext)
        }

        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
            let context = ModelContext(container)
            let visit = try #require(context.fetch(FetchDescriptor<Visit>()).first)

            #expect(visit.visitHorses.allSatisfy {
                $0.outcomeRawValue == VisitOutcome.pending.rawValue && $0.workNotes == nil
            })
            try DomainGraphValidator.validateAll(in: context)
        }
    }

    @Test
    func directSaveProgressRollbackDoesNotLeakMutatedValuesIntoLaterSaveOrReopen() throws {
        let directory = try TemporaryStoreFixtures.makeDirectory(
            prefix: "FarrierFlow-Direct-Failed-Visit-Progress-"
        )
        let storeURL = directory.appending(path: "FarrierFlow.store")

        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
            let graph = try makeVisitGraph(in: container.mainContext, container: container)
            let actionContext = ModelContext(container)
            var draft = try VisitSaveUseCase.loadDraft(
                visitID: graph.visitID,
                in: actionContext
            )
            let miloIndex = try horseIndex(named: "Milo", in: draft)
            draft.horses[miloIndex].outcome = .serviced
            draft.horses[miloIndex].workNotes = "Must not persist"
            var observedMutationBeforeFailure = false

            #expect(throws: VisitEditorTestFailure.unavailable) {
                try VisitSaveUseCase.saveProgress(
                    draft: draft,
                    in: actionContext,
                    saving: { context in
                        let visit = try #require(
                            context.model(for: graph.visitID) as? Visit
                        )
                        observedMutationBeforeFailure = visit.visitHorses.contains {
                            $0.outcomeRawValue == VisitOutcome.serviced.rawValue
                                && $0.workNotes == "Must not persist"
                        }
                        throw VisitEditorTestFailure.unavailable
                    }
                )
            }
            #expect(observedMutationBeforeFailure)

            let verificationContext = ModelContext(container)
            let visit = try #require(
                verificationContext.model(for: graph.visitID) as? Visit
            )
            #expect(visit.visitHorses.allSatisfy {
                $0.outcomeRawValue == VisitOutcome.pending.rawValue && $0.workNotes == nil
            })

            let unrelatedContext = ModelContext(container)
            let client = try #require(unrelatedContext.fetch(FetchDescriptor<Client>()).first)
            client.notes = "Later save after direct VisitSaveUseCase failure"
            try DomainGraphValidator.save(unrelatedContext)
        }

        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
            let context = ModelContext(container)
            let visit = try #require(context.fetch(FetchDescriptor<Visit>()).first)

            #expect(visit.visitHorses.allSatisfy {
                $0.outcomeRawValue == VisitOutcome.pending.rawValue && $0.workNotes == nil
            })
            try DomainGraphValidator.validateAll(in: context)
        }
    }

    @Test
    func conflictingOutcomeNotesSaveAndDiscardRestoresTheSavedProgress() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()
        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        draft.horses[miloIndex].outcome = .notServiced
        draft.horses[miloIndex].workNotes = "Horse could not be handled safely."
        model.draft = draft

        #expect(model.canSaveProgress)
        #expect(model.saveProgress())
        #expect(!model.isDirty)
        let saved = try #require(model.lastSavedDraft)
        model.setWorkNotes("Unsaved change", for: draft.horses[miloIndex].id)
        #expect(model.isDirty)
        model.discardUnsavedChanges()
        #expect(model.draft == saved)
        #expect(!model.isDirty)
    }

    @Test
    func completionPersistsDraftAndCompletedAtTogether() throws {
        let graph = try makeVisitGraph()
        let analytics = AnalyticsSpy()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()

        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        let scoutIndex = try horseIndex(named: "Scout", in: draft)
        draft.horses[miloIndex].outcome = .serviced
        draft.horses[miloIndex].workNotes = "  Applied front shoes  "
        draft.horses[scoutIndex].outcome = .notServiced
        model.draft = draft

        let completedAt = Date(timeIntervalSinceReferenceDate: 200)
        #expect(model.canComplete)
        #expect(model.completeVisit(at: completedAt, analyticsClient: analytics))
        #expect(!model.completeVisit(at: completedAt, analyticsClient: analytics))
        #expect(!model.isDirty)
        #expect(analytics.events == [.visitCompleted])

        let reconstructed = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            mode: .correction
        )
        reconstructed.load()

        #expect(reconstructed.loadState == .loaded)
        #expect(!reconstructed.canComplete)
        #expect(!reconstructed.completeVisit(
            at: completedAt,
            analyticsClient: analytics
        ))
        #expect(analytics.events == [.visitCompleted])

        let context = ModelContext(graph.container)
        let visit = try #require(context.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == completedAt)
        #expect(visit.visitHorses.contains {
            $0.outcomeRawValue == VisitOutcome.serviced.rawValue
                && $0.workNotes == "Applied front shoes"
        })
        try DomainGraphValidator.validateAll(in: context)
    }

    @Test(arguments: [
        [VisitOutcome.pending, .serviced],
        [.notServiced, .notServiced],
    ])
    func completionRejectsIncompleteOutcomes(_ outcomes: [VisitOutcome]) throws {
        let graph = try makeVisitGraph()
        let analytics = AnalyticsSpy()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()

        var draft = try #require(model.draft)
        for index in draft.horses.indices {
            draft.horses[index].outcome = outcomes[index]
        }
        model.draft = draft

        #expect(!model.canComplete)
        #expect(!model.completeVisit(
            at: Date(timeIntervalSinceReferenceDate: 200),
            analyticsClient: analytics
        ))
        #expect(analytics.events.isEmpty)

        let context = ModelContext(graph.container)
        let visit = try #require(context.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == nil)
    }

    @Test
    func completionBlockerTracksTheFirstCurrentRequirement() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()

        let milo = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Milo" })
        )
        let scout = try #require(
            model.draft?.horses.first(where: { $0.horseName == "Scout" })
        )

        #expect(model.completionBlocker == .pendingOutcomePreventsCompletion)

        #expect(!model.requestOutcomeChange(for: milo.id, to: .notServiced))
        #expect(model.requestOutcomeChange(for: milo.id, to: .serviced))
        #expect(model.requestOutcomeChange(for: scout.id, to: .notServiced))
        #expect(model.completionBlocker == nil)

        #expect(model.requestOutcomeChange(for: scout.id, to: .pending))
        #expect(model.completionBlocker == .pendingOutcomePreventsCompletion)
        #expect(!model.requestOutcomeChange(for: scout.id, to: .serviced))
        let choice = try #require(model.eligibleServices(for: scout.id).first)
        #expect(model.addService(choice.id, to: scout.id))
        #expect(model.completionBlocker == nil)
        #expect(model.canComplete)
    }

    @Test
    func failedCompletionPreservesDirtyDraftAndRollsBackPersistedValues() throws {
        let graph = try makeVisitGraph()
        let analytics = AnalyticsSpy()
        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            completing: { _, _, _ in throw VisitEditorTestFailure.unavailable }
        )
        model.load()

        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        let scoutIndex = try horseIndex(named: "Scout", in: draft)
        draft.horses[miloIndex].outcome = .serviced
        draft.horses[miloIndex].workNotes = "Unsaved completion"
        draft.horses[scoutIndex].outcome = .notServiced
        model.draft = draft

        #expect(!model.completeVisit(
            at: Date(timeIntervalSinceReferenceDate: 200),
            analyticsClient: analytics
        ))
        #expect(model.isDirty)
        #expect(model.draft == draft)
        #expect(analytics.events.isEmpty)

        let context = ModelContext(graph.container)
        let visit = try #require(context.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == nil)
        #expect(visit.visitHorses.allSatisfy {
            $0.outcomeRawValue == VisitOutcome.pending.rawValue && $0.workNotes == nil
        })
    }

    @Test
    func directCompletionRollbackRestoresNilTimestampAndPriorOutcomes() throws {
        let graph = try makeVisitGraph()
        let actionContext = ModelContext(graph.container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: actionContext)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        let scoutIndex = try horseIndex(named: "Scout", in: draft)
        draft.horses[miloIndex].outcome = .serviced
        draft.horses[scoutIndex].outcome = .notServiced
        var observedCompletedMutation = false

        #expect(throws: VisitEditorTestFailure.unavailable) {
            try VisitSaveUseCase.complete(
                draft: draft,
                completedAt: Date(timeIntervalSinceReferenceDate: 200),
                in: actionContext,
                saving: { context in
                    let visit = try #require(context.model(for: graph.visitID) as? Visit)
                    observedCompletedMutation = visit.completedAt != nil
                        && visit.visitHorses.contains {
                            $0.outcomeRawValue == VisitOutcome.serviced.rawValue
                        }
                    throw VisitEditorTestFailure.unavailable
                }
            )
        }
        #expect(observedCompletedMutation)

        let verificationContext = ModelContext(graph.container)
        let visit = try #require(verificationContext.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == nil)
        #expect(visit.visitHorses.allSatisfy {
            $0.outcomeRawValue == VisitOutcome.pending.rawValue && $0.workNotes == nil
        })
    }

    @Test
    func completionPreservesANotServicedReasonAndRejectsTimeBeforeVisitStart() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(visitID: graph.visitID, in: graph.container)
        model.load()

        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        let scoutIndex = try horseIndex(named: "Scout", in: draft)
        let miloWorkItem = try #require(draft.horses[miloIndex].workItems.first)
        draft.horses[miloIndex].outcome = .notServiced
        draft.horses[miloIndex].workNotes = "Horse unavailable"
        draft.horses[miloIndex].workItems = []
        draft.horses[scoutIndex].outcome = .serviced
        draft.horses[scoutIndex].workItems = [
            WorkItemDraft(
                serviceID: miloWorkItem.serviceID,
                serviceNameSnapshot: miloWorkItem.serviceNameSnapshot,
                amountMinorUnits: miloWorkItem.amountMinorUnits
            ),
        ]
        model.draft = draft
        #expect(model.canComplete)
        #expect(!model.completeVisit(at: Date(timeIntervalSinceReferenceDate: 99)))
        #expect(model.draft?.horses[miloIndex].workNotes == "Horse unavailable")

        let context = ModelContext(graph.container)
        let visit = try #require(context.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == nil)
    }

    @Test
    func correctionRejectsPendingAndPreservesCompletionMetadataAfterSave() throws {
        let graph = try makeVisitGraph()
        let completedAt = Date(timeIntervalSinceReferenceDate: 200)
        try completeVisit(graph: graph, completedAt: completedAt)

        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            mode: .correction
        )
        model.load()
        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        draft.horses[miloIndex].outcome = .pending
        model.draft = draft

        #expect(!model.canSaveCorrection)
        #expect(!model.saveCorrection())

        draft.horses[miloIndex].outcome = .serviced
        draft.horses[miloIndex].workNotes = "Corrected work notes"
        model.draft = draft
        #expect(model.canSaveCorrection)
        #expect(model.saveCorrection())

        let context = ModelContext(graph.container)
        let visit = try #require(context.model(for: graph.visitID) as? Visit)
        #expect(visit.completedAt == completedAt)
        #expect(visit.startedAt == Date(timeIntervalSinceReferenceDate: 100))
        #expect(visit.serviceLocationNameSnapshot == "North Field")
        #expect(visit.serviceLocationAddressSnapshot == nil)
        #expect(visit.appointment?.persistentModelID == graph.appointmentID)
        #expect(visit.barn?.persistentModelID == graph.barnID)
        #expect(visit.visitHorses.count == 2)
    }

    @Test
    func invoicedWorkAllowsCorrectionWithoutChangingInvoice() throws {
        let graph = try makeVisitGraph()
        try completeVisit(
            graph: graph,
            completedAt: Date(timeIntervalSinceReferenceDate: 200)
        )
        let context = ModelContext(graph.container)
        let visit = try #require(context.model(for: graph.visitID) as? Visit)
        let servicedVisitHorse = try #require(
            visit.visitHorses.first(where: { $0.horse?.name == "Milo" })
        )
        let client = try #require(servicedVisitHorse.horse?.client)
        let workItem = try #require(servicedVisitHorse.workItems.first)
        let profile = ModelFixtures.makeBusinessProfile(
            nextInvoiceNumber: 2,
            in: context
        )
        let invoice = ModelFixtures.makeInvoice(
            number: 1,
            client: client,
            businessProfile: profile,
            in: context
        )
        let invoiceVisit = ModelFixtures.makeInvoiceVisit(
            invoice: invoice,
            sourceVisit: visit,
            in: context
        )
        _ = try ModelFixtures.makeInvoiceLineItem(
            invoiceVisit: invoiceVisit,
            sourceWorkItem: workItem,
            in: context
        )
        try DomainGraphValidator.save(context)

        #expect(try VisitSaveUseCase.editorMode(visitID: graph.visitID, in: ModelContext(graph.container)) == .correction)
        #expect(try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: ModelContext(graph.container)).horses.count == 2)

        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            mode: .correction
        )
        model.load()

        #expect(model.loadState == .loaded)
        #expect(model.draft != nil)
    }

    @Test
    func backgroundFailureDefersItsErrorUntilTheSameProcessBecomesActive() throws {
        let graph = try makeVisitGraph()
        let model = VisitEditorModel(
            visitID: graph.visitID,
            in: graph.container,
            saving: { _, _ in throw VisitEditorTestFailure.unavailable }
        )
        model.load()
        var draft = try #require(model.draft)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        draft.horses[miloIndex].outcome = .serviced
        model.draft = draft

        #expect(!model.saveProgressForBackground())
        #expect(model.isDirty)
        #expect(model.alert == nil)

        model.surfacePendingBackgroundSaveErrorIfNeeded()

        #expect(model.alert?.title == "Couldn’t Save Progress")
        #expect(model.draft == draft)
    }

    @Test
    func discardingInProgressVisitKeepsScheduledHorseAssignments() throws {
        let graph = try makeVisitGraph()
        let context = ModelContext(graph.container)

        try VisitDiscardUseCase.discard(visitID: graph.visitID, in: context)

        let verificationContext = ModelContext(graph.container)
        #expect(try verificationContext.fetch(FetchDescriptor<Visit>()).isEmpty)
        #expect(try verificationContext.fetch(FetchDescriptor<VisitHorse>()).isEmpty)
        #expect(try verificationContext.fetch(FetchDescriptor<WorkItem>()).isEmpty)
        let appointments = try verificationContext.fetch(FetchDescriptor<Appointment>())
        #expect(appointments.map(\.persistentModelID) == [graph.appointmentID])
        #expect(appointments.first?.visit == nil)
        #expect(try verificationContext.fetchCount(FetchDescriptor<AppointmentHorse>()) == 2)
        #expect(appointments.first?.appointmentHorses.count == 2)
        #expect(try verificationContext.fetch(FetchDescriptor<Barn>()).count == 1)
        #expect(try verificationContext.fetch(FetchDescriptor<Horse>()).count == 2)
        #expect(try verificationContext.fetch(FetchDescriptor<Client>()).count == 1)
        try DomainGraphValidator.validateAll(in: verificationContext)
    }

    @Test
    func completedVisitCanBeDeleted() throws {
        let graph = try makeVisitGraph()
        try completeVisit(
            graph: graph,
            completedAt: Date(timeIntervalSinceReferenceDate: 200)
        )

        let context = ModelContext(graph.container)
        try VisitDiscardUseCase.discard(visitID: graph.visitID, in: context)
        #expect(try context.fetchCount(FetchDescriptor<Visit>()) == 0)
        let appointments = try context.fetch(FetchDescriptor<Appointment>())
        #expect(appointments.map(\.persistentModelID) == [graph.appointmentID])
        #expect(appointments.first?.visit == nil)
        #expect(appointments.first?.appointmentHorses.count == 2)
        #expect(try context.fetchCount(FetchDescriptor<VisitHorse>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkItem>()) == 0)
        try DomainGraphValidator.validateAll(in: context)
    }

    @Test
    func correctedCompletedVisitSurvivesStoreReopeningWithImmutableMetadata() throws {
        let directory = try TemporaryStoreFixtures.makeDirectory(
            prefix: "FarrierFlow-Completed-Visit-Correction-"
        )
        let storeURL = directory.appending(path: "FarrierFlow.store")
        let expectedStartedAt = Date(timeIntervalSinceReferenceDate: 100)
        let expectedCompletedAt = Date(timeIntervalSinceReferenceDate: 200)

        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
            let graph = try makeVisitGraph(in: container.mainContext, container: container)
            try completeVisit(graph: graph, completedAt: expectedCompletedAt)

            let actionContext = ModelContext(container)
            var correction = try VisitSaveUseCase.loadDraft(
                visitID: graph.visitID,
                in: actionContext
            )
            let miloIndex = try horseIndex(named: "Milo", in: correction)
            let scoutIndex = try horseIndex(named: "Scout", in: correction)
            let miloWorkItem = try #require(correction.horses[miloIndex].workItems.first)
            correction.horses[miloIndex].outcome = .notServiced
            correction.horses[miloIndex].workNotes = ""
            correction.horses[miloIndex].workItems = []
            correction.horses[scoutIndex].outcome = .serviced
            correction.horses[scoutIndex].workNotes = "Corrected work"
            correction.horses[scoutIndex].workItems = [
                WorkItemDraft(
                    serviceID: miloWorkItem.serviceID,
                    serviceNameSnapshot: miloWorkItem.serviceNameSnapshot,
                    amountMinorUnits: miloWorkItem.amountMinorUnits
                ),
            ]
            _ = try VisitSaveUseCase.saveCorrection(draft: correction, in: actionContext)
        }

        try autoreleasepool {
            let container = try ModelContainerFactory.persistentStoreTest(at: storeURL)
            let context = ModelContext(container)
            let visit = try #require(context.fetch(FetchDescriptor<Visit>()).first)
            #expect(visit.startedAt == expectedStartedAt)
            #expect(visit.completedAt == expectedCompletedAt)
            #expect(visit.serviceLocationNameSnapshot == "North Field")
            #expect(visit.appointment != nil)
            #expect(visit.barn != nil)
            #expect(visit.visitHorses.count == 2)
            #expect(visit.visitHorses.contains { $0.workNotes == "Corrected work" })
            try DomainGraphValidator.validateAll(in: context)
        }
    }

    private func makeVisitGraph(
        includesDefaultService: Bool = true
    ) throws -> VisitEditorGraph {
        let container = try ModelContainerFactory.inMemoryTest()
        return try makeVisitGraph(
            in: container.mainContext,
            container: container,
            includesDefaultService: includesDefaultService
        )
    }

    private func makeVisitGraph(
        in context: ModelContext,
        container: ModelContainer,
        includesDefaultService: Bool = true
    ) throws -> VisitEditorGraph {
        let client = Client(name: "Alex")
        let barn = Barn(name: "North Field")
        context.insert(client)
        context.insert(barn)

        let firstHorse = Horse(name: "Milo", client: client, currentBarn: barn)
        let secondHorse = Horse(name: "Scout", client: client, currentBarn: barn)
        context.insert(firstHorse)
        context.insert(secondHorse)
        client.horses.append(contentsOf: [firstHorse, secondHorse])
        barn.horses.append(contentsOf: [firstHorse, secondHorse])

        let appointment = ModelFixtures.makeAppointment(
            barn: barn,
            horses: [firstHorse, secondHorse],
            in: context
        )
        if includesDefaultService {
            let defaultService = ModelFixtures.makeService(
                name: "Front Shoes",
                defaultAmountMinorUnits: 12_500,
                in: context
            )
            firstHorse.defaultService = defaultService
            defaultService.horsesUsingAsDefault.append(firstHorse)
        }
        try DomainGraphValidator.save(context)
        let visitID = try VisitStartUseCase.start(
            appointmentID: appointment.persistentModelID,
            now: Date(timeIntervalSinceReferenceDate: 100),
            in: container
        )

        let recordingContext = ModelContext(container)
        if includesDefaultService,
           let serviceID = firstHorse.defaultService?.persistentModelID,
           let visit = try recordingContext.existingModel(Visit.self, for: visitID),
           let member = visit.visitHorses.first(where: { $0.horse?.persistentModelID == firstHorse.persistentModelID }),
           let service = try recordingContext.existingModel(Service.self, for: serviceID) {
            // These editor fixtures represent work already explicitly recorded.
            _ = ModelFixtures.makeWorkItem(service: service, visitHorse: member, in: recordingContext)
            try DomainGraphValidator.save(recordingContext)
        }

        return VisitEditorGraph(
            container: container,
            visitID: visitID,
            appointmentID: appointment.persistentModelID,
            barnID: barn.persistentModelID
        )
    }

    private func completeVisit(
        graph: VisitEditorGraph,
        completedAt: Date
    ) throws {
        let context = ModelContext(graph.container)
        var draft = try VisitSaveUseCase.loadDraft(visitID: graph.visitID, in: context)
        let miloIndex = try horseIndex(named: "Milo", in: draft)
        let scoutIndex = try horseIndex(named: "Scout", in: draft)
        draft.horses[miloIndex].outcome = .serviced
        draft.horses[scoutIndex].outcome = .notServiced
        _ = try VisitSaveUseCase.complete(
            draft: draft,
            completedAt: completedAt,
            in: context
        )
    }

    private func horseIndex(named horseName: String, in draft: VisitDraft) throws -> Int {
        try #require(draft.horses.firstIndex(where: { $0.horseName == horseName }))
    }
}

private struct VisitEditorGraph {
    let container: ModelContainer
    let visitID: PersistentIdentifier
    let appointmentID: PersistentIdentifier
    let barnID: PersistentIdentifier
}

private enum VisitEditorTestFailure: Error, Equatable {
    case unavailable
}
