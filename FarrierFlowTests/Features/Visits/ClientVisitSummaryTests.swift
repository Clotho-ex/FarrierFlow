import Foundation
import LinkPresentation
import PDFKit
import SwiftData
import Testing
import UIKit
@testable import FarrierFlow

@Suite("Client visit summary", .serialized)
@MainActor
struct ClientVisitSummaryTests {
    @Test
    func explicitRecipientUsesPerformedSnapshotsWithoutPrivateOrUnapprovedContent() throws {
        let graph = try Graph()
        let model = graph.model()
        #expect(model.request == nil)
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let request = try #require(model.request)
        #expect(model.availableBilling == nil)
        #expect(request.billing == nil)
        let text = try graph.text(request)
        #expect(text.contains("Alex Carter") && text.contains("Milo") && text.contains("Peanut"))
        #expect(text.contains("Performed Trim") && text.contains("No upcoming appointment"))
        for excluded in ["Willow", "Casey Morgan", "SAFETY_SECRET", "CLIENT_SECRET", "BARN_SECRET", "APPOINTMENT_SECRET", "APPROVED_WORK_NOTE", "OTHER_HORSE_NOTE", "Planned Only", "Renamed Service", "12345", "alex@example.test", "+15550101001"] {
            #expect(!text.contains(excluded))
        }
        #expect(try request.content(calendar: graph.calendar, locale: graph.locale).photographs.isEmpty)
        #expect(try graph.context.fetchCount(FetchDescriptor<Visit>()) == 2)
        #expect(try graph.context.fetchCount(FetchDescriptor<WorkItem>()) == 3)
    }

    @Test
    func savingChoicesRestoresThisVisitAndRevalidatesPrivateContent() throws {
        let graph = try Graph()
        let suite = "VisitSummaryTests.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let invoiceID = try graph.invoice(for: graph.alex, visits: [graph.visitID])

        func open(_ id: PersistentIdentifier) -> ClientVisitSummaryModel {
            let model = ClientVisitSummaryModel(visitID: id)
            model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale, preferences: preferences)
            return model
        }

        let model = open(graph.visitID)
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        model.selection.noteIDs.insert(milo.id)
        model.includePhoto(graph.photoID, for: milo.id, included: true)
        model.includeBilling(true)
        model.selection.includesNextAppointment = false
        #expect(model.hasUnsavedChanges)
        #expect(open(graph.visitID).selection.recipient == .unselected)
        #expect(model.save(in: preferences))
        #expect(!model.hasUnsavedChanges)

        let reopened = open(graph.visitID)
        #expect(reopened.selection == model.selection)
        #expect(reopened.includesBilling && !reopened.hasUnsavedChanges)
        reopened.includeBilling(false)
        #expect(reopened.hasUnsavedChanges)
        #expect(open(graph.visitID).includesBilling)
        #expect(open(graph.unservicedVisitID).selection.noteIDs.isEmpty)
        #expect(!open(graph.unservicedVisitID).includesBilling)

        let writer = ModelContext(graph.container)
        let horse = try #require(try writer.existingModel(VisitHorse.self, for: milo.id))
        horse.workNotes = "Corrected work notes require a fresh review."
        try DomainGraphValidator.save(writer)
        try InvoicePaymentUseCase.recordPayment(invoiceID: invoiceID, method: .cash, receivedAt: graph.now,
                                                note: nil, in: writer)

        let changed = open(graph.visitID)
        #expect(changed.selection.noteIDs.isEmpty)
        #expect(!changed.includesBilling && !changed.hasUnsavedChanges)
        #expect(changed.selection.photographIDs == [graph.photoID])
        #expect(changed.availableBilling?.payment == .paid)
        changed.selectRecipient(.client(graph.casey.persistentModelID))
        #expect(changed.selection.noteIDs.isEmpty && changed.selection.photographIDs.isEmpty)
        #expect(!changed.includesBilling)
    }

    @Test
    func soleClientIsSelectedWithoutApprovingNotes() throws {
        let graph = try Graph()
        let visitID = try graph.addAlexVisit(amountMinorUnits: 5_400)
        let context = ModelContext(graph.container)
        let visit = try #require(try context.existingModel(Visit.self, for: visitID))
        let horse = try #require(visit.visitHorses.first)
        horse.workNotes = "Review before including this note"
        try DomainGraphValidator.save(context)
        let model = ClientVisitSummaryModel(visitID: visitID)

        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)

        #expect(model.selection.recipient == .client(graph.alex.persistentModelID))
        #expect(model.selection.visitHorseIDs == [horse.persistentModelID])
        #expect(model.selection.noteIDs.isEmpty && model.selection.photographIDs.isEmpty && !model.includesBilling)
        #expect(try !graph.text(try #require(model.request)).contains("Review before including this note"))
    }

    @Test
    func formattingChangesRequireASecondApprovalWithoutChangingTheNoteText() throws {
        let graph = try Graph()
        let suite = "VisitSummaryNoteFormatting.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        let note = try #require(milo.workNotes)
        model.selection.noteIDs.insert(milo.id)
        let previouslyApproved = try #require(model.request)
        #expect(model.save(in: preferences))

        let writer = ModelContext(graph.container)
        let horse = try #require(try writer.existingModel(VisitHorse.self, for: milo.id))
        let formatting = try #require(WorkNoteFormatting.data(
            for: note, spans: [.init(location: 0, length: 8, italic: true)]
        ))
        horse.workNoteFormatting = formatting
        try DomainGraphValidator.save(writer)

        #expect(throws: VisitSummaryError.changed) {
            try previouslyApproved.checkCurrent(in: graph.container, library: graph.library,
                                                now: graph.now, locale: graph.locale)
        }
        let reopened = ClientVisitSummaryModel(visitID: graph.visitID)
        reopened.load(in: graph.container, library: graph.library, now: graph.now,
                      locale: graph.locale, preferences: preferences)
        #expect(reopened.selection.noteIDs.isEmpty)
        reopened.selection.noteIDs.insert(milo.id)
        #expect(reopened.save(in: preferences))

        let reviewedFormatting = ClientVisitSummaryModel(visitID: graph.visitID)
        reviewedFormatting.load(in: graph.container, library: graph.library, now: graph.now,
                                locale: graph.locale, preferences: preferences)
        let refreshed = try #require(reviewedFormatting.availableHorses.first { $0.id == milo.id })
        #expect(refreshed.workNotes == note && refreshed.workNoteFormatting == formatting)
        #expect(reviewedFormatting.selection.noteIDs == [milo.id])
    }

    @Test
    func reloadingAfterAnInvoiceIsCreatedPreservesTheSummaryDraftAndLeavesBillingOff() throws {
        let graph = try Graph()
        let otherVisit = try graph.addAlexVisit(amountMinorUnits: 5_400)
        _ = try graph.invoice(for: graph.alex, visits: [otherVisit])
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))

        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        let peanut = try #require(model.availableHorses.first { $0.name == "Peanut" })
        model.selectHorse(peanut, selected: false)
        model.selection.noteIDs.insert(milo.id)
        model.includePhoto(graph.photoID, for: milo.id, included: true)
        model.selection.includesNextAppointment = false
        let draft = model.selection

        let invoiceID = try graph.invoice(for: graph.alex, visits: [graph.visitID])
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)

        #expect(model.selection == draft)
        #expect(model.availableBilling?.invoiceID == invoiceID)
        #expect(model.request?.billing == nil)
        model.includeBilling(true)
        #expect(model.request?.billing?.invoiceID == invoiceID)

    }

    @Test
    func aCompletedVisitWithoutBillableWorkHasNoInvoiceClients() throws {
        let graph = try Graph()
        let model = ClientVisitSummaryModel(visitID: graph.unservicedVisitID)
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.request != nil)
        #expect(model.availableBilling == nil)
        let detail = try VisitDetailModel.loadDetail(visitID: graph.unservicedVisitID, in: graph.context)
        #expect(detail.invoiceClients.isEmpty)
    }

    @Test
    func theVisitCanInvoiceRemainingWorkWithoutChangingTheExistingInvoice() throws {
        let graph = try Graph()
        let visit = try #require(try graph.context.existingModel(Visit.self, for: graph.visitID))
        let profile = try #require(try graph.context.fetch(FetchDescriptor<BusinessProfile>()).first)
        let work = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" }?.workItems.first)
        let invoice = ModelFixtures.makeInvoice(number: 1, client: graph.alex, businessProfile: profile,
            invoiceDate: graph.now, dueDate: nil, in: graph.context)
        let invoiceVisit = ModelFixtures.makeInvoiceVisit(invoice: invoice, sourceVisit: visit, in: graph.context)
        _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: invoiceVisit, sourceWorkItem: work, in: graph.context)
        profile.nextInvoiceNumber = 2
        try DomainGraphValidator.save(graph.context)

        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(try InvoiceEligibilityRules.eligibleWorkItems(for: graph.alex, in: visit).count == 1)
        #expect(model.availableBilling?.invoiceID == invoice.persistentModelID)
        let detail = try VisitDetailModel.loadDetail(visitID: graph.visitID, in: graph.context)
        #expect(detail.invoices.map(\.id) == [invoice.persistentModelID])
        #expect(Set(detail.invoiceClients.map(\.id)) == [graph.alex.persistentModelID, graph.casey.persistentModelID])
    }

    @Test
    func billingUsesTheClientsFullInvoiceAndRequiresOptInForEachRecipient() throws {
        let graph = try Graph()
        let extraVisit = try graph.addAlexVisit(amountMinorUnits: 5_400)
        let invoiceID = try graph.invoice(for: graph.alex, visits: [graph.visitID, extraVisit])
        _ = try graph.invoice(for: graph.casey, visits: [graph.visitID])

        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        model.selectHorse(milo, selected: false)
        #expect(model.request?.billing == nil)
        #expect(!model.includesBilling)
        #expect(try !graph.text(try #require(model.request)).contains("Billing"))

        model.includeBilling(true)
        let request = try #require(model.request)
        let billing = try #require(request.billing)
        #expect(billing.invoiceID == invoiceID)
        #expect(billing.invoiceNumber == "0001")
        #expect(billing.payment == .due(minorUnits: 30_090, currencyCode: "USD"))
        #expect(billing.coversMultipleVisits)
        let text = try graph.text(request)
        #expect(text.contains("Invoice Balance: $300.90 USD"))
        #expect(text.contains("This invoice also covers other visits."))
        #expect(text.contains("As of:"))
        #expect(try !graph.text(request.withoutBilling).contains("Billing"))

        model.selectRecipient(.client(graph.casey.persistentModelID))
        #expect(model.availableBilling?.payment == .due(minorUnits: 12_345, currencyCode: "USD"))
        #expect(model.availableBilling?.coversMultipleVisits == false)
        #expect(!model.includesBilling)
        model.selectRecipient(.other)
        #expect(model.availableBilling == nil)
        model.includeBilling(true)
        #expect(!model.includesBilling)
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.request?.billing == nil)
    }

    @Test
    func aNewPaymentInvalidatesTheReviewedBalanceAndRequiresFreshApproval() async throws {
        let graph = try Graph()
        let invoiceID = try graph.invoice(for: graph.alex, visits: [graph.visitID])
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.includeBilling(true)
        let request = try #require(model.request)
        #expect(request.billing?.payment == .due(minorUnits: 24_690, currencyCode: "USD"))
        let preview = VisitSummaryPreviewModel()
        await preview.prepare(request, in: graph.container, library: graph.library, now: graph.now,
            calendar: graph.calendar, locale: graph.locale, writer: .init(root: graph.directory))
        let document = try #require(preview.document)

        try InvoicePaymentUseCase.recordPayment(invoiceID: invoiceID, method: .cash, receivedAt: graph.now,
            note: "PRIVATE PAYMENT NOTE", in: ModelContext(graph.container))
        #expect(preview.checkedDocument(request, in: graph.container, library: graph.library, now: graph.now, locale: graph.locale) == nil)
        #expect(preview.failure == .billingChanged)
        #expect(!FileManager.default.fileExists(atPath: document.url.path))
        try request.withoutBilling.checkCurrent(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)

        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.availableBilling?.payment == .paid)
        #expect(!model.includesBilling)
        model.includeBilling(true)
        #expect(model.request?.billing?.payment == .paid)
        let text = try graph.text(try #require(model.request))
        #expect(text.contains("Payment Status: Paid"))
        #expect(!text.contains("Amount Due") && !text.contains("PRIVATE PAYMENT NOTE"))
    }

    @Test
    func multipleInvoicesForTheSameRecipientLeaveBillingUnavailable() throws {
        let graph = try Graph()
        let visit = try #require(try graph.context.existingModel(Visit.self, for: graph.visitID))
        let profile = try #require(try graph.context.fetch(FetchDescriptor<BusinessProfile>()).first)
        let items = visit.visitHorses.filter { $0.horse?.client === graph.alex }.flatMap(\.workItems)
        for (index, item) in items.enumerated() {
            let invoice = ModelFixtures.makeInvoice(number: Int64(index + 1), client: graph.alex, businessProfile: profile,
                invoiceDate: graph.now, dueDate: nil, in: graph.context)
            let invoiceVisit = ModelFixtures.makeInvoiceVisit(invoice: invoice, sourceVisit: visit, in: graph.context)
            _ = try ModelFixtures.makeInvoiceLineItem(invoiceVisit: invoiceVisit, sourceWorkItem: item, in: graph.context)
        }
        profile.nextInvoiceNumber = 3
        try DomainGraphValidator.save(graph.context)

        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.availableBilling == nil)
        model.includeBilling(true)
        #expect(try #require(model.request).billing == nil)
    }

    @Test
    func invalidPaymentEvidenceOmitsBillingFromAnOtherwiseAvailableSummary() throws {
        let graph = try Graph()
        let invoiceID = try graph.invoice(for: graph.alex, visits: [graph.visitID])
        let context = ModelContext(graph.container)
        let invoice = try #require(try context.existingModel(Invoice.self, for: invoiceID))
        let wrongPayment = Payment(amountMinorUnits: 1, currencyCode: "USD", receivedAt: graph.now,
            method: .cash, source: .manual, invoice: invoice)
        context.insert(wrongPayment)
        try invoice.recordCompletedPayment(wrongPayment)
        try context.save()

        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.availableBilling == nil)
        #expect(try graph.text(try #require(model.request)).contains("Performed Trim"))
    }

    @Test
    func unrelatedHorseNotesDoNotInvalidateTheReviewedClientPDF() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let request = try #require(model.request)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        let willow = try #require(visit.visitHorses.first { $0.horse?.name == "Willow" })
        willow.workNotes = "An unrelated owner’s excluded note"
        try DomainGraphValidator.save(other)
        try request.checkCurrent(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
    }

    @Test
    func savedNotesRequireExplicitApprovalEveryTimeAHorseIsReincluded() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        #expect(try !graph.text(try #require(model.request)).contains("APPROVED_WORK_NOTE"))

        model.selection.noteIDs.insert(milo.id)
        #expect(try graph.text(try #require(model.request)).contains("APPROVED_WORK_NOTE"))

        model.selectHorse(milo, selected: false)
        model.selectHorse(milo, selected: true)
        #expect(model.selection.noteIDs.isEmpty)
        #expect(try !graph.text(try #require(model.request)).contains("APPROVED_WORK_NOTE"))
    }

    @Test
    func correctionsRequireApprovalOfTheNewSavedNote() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.selection.includesNextAppointment = false
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        let requestWithoutNote = try #require(model.request)
        model.selection.noteIDs.insert(milo.id)
        let requestWithNote = try #require(model.request)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        let member = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" })
        member.workNotes = "Corrected saved work note"
        let client = try #require(try other.existingModel(Client.self, for: graph.alex.persistentModelID))
        client.phone = "+15550101009"
        let booking = try #require(try other.existingModel(Appointment.self, for: graph.bookingID))
        booking.startDate = graph.now.addingTimeInterval(9 * 86400)
        try DomainGraphValidator.save(other)
        try requestWithoutNote.checkCurrent(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(throws: VisitSummaryError.changed) {
            try requestWithNote.checkCurrent(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        }
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.selection.noteIDs.isEmpty)
        model.selection.noteIDs.insert(milo.id)
        let content = try #require(model.request).content(calendar: graph.calendar, locale: graph.locale)
        #expect(content.paragraphs.contains { $0.text == "Corrected saved work note" })
        model.selection.photographIDs.insert(graph.photoID)
        let photo = try #require(model.request).content(calendar: graph.calendar, locale: graph.locale).photographs.first
        #expect(photo?.caption.contains("Milo") == true)
    }

    @Test
    func ownershipChangeRequiresNewApprovalEvenForTheSameSavedNote() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        model.selection.noteIDs.insert(milo.id)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        let newOwner = try #require(try other.existingModel(Client.self, for: graph.casey.persistentModelID))
        for member in visit.visitHorses { member.horse?.client = newOwner }
        try DomainGraphValidator.save(other)
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.selection.recipient == .client(graph.casey.persistentModelID))
        #expect(model.selection.noteIDs.isEmpty)
        #expect(try !graph.text(try #require(model.request)).contains("APPROVED_WORK_NOTE"))
        visit.completedAt = nil
        try DomainGraphValidator.save(other)
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.request == nil)
    }

    @Test
    func longPhotoCaptionsPaginateWithoutLosingHorseOrDate() throws {
        let graph = try Graph()
        let caption = "Milo " + String(repeating: "Long horse name words ", count: 700) + "HorseNameEndMarker · Oct 22 2026"
        let content = VisitSummaryPDFContent(paragraphs: [.init(text: "Summary", style: .title)],
            photographs: [.init(id: graph.photoID, caption: caption)], locale: graph.locale)
        let document = try #require(PDFDocument(data: VisitSummaryPDFRenderer().render(content, fileStore: graph.fileStore)))
        #expect(document.pageCount > 2)
        let text = try #require(document.string)
        #expect(text.contains("Milo") && text.contains("HorseNameEndMarker") && text.contains("Oct 22 2026"))
    }

    @Test
    func duplicateClientNamesHaveStableIdentityOrderAcrossFreshReads() throws {
        let graph = try Graph()
        graph.alex.name = "Owner"
        graph.casey.name = "Owner"
        try DomainGraphValidator.save(graph.context)
        let expected = [graph.alex.persistentModelID, graph.casey.persistentModelID].sorted()
        for _ in 0..<12 {
            let source = try ClientVisitSummarySource.read(visitID: graph.visitID, in: graph.container,
                library: graph.library, now: graph.now, locale: graph.locale)
            #expect(source.clients.map(\.id) == expected)
        }
    }

    @Test
    func matchingRecipientNamesAndContactsIdentifyTheClientsOwnVisitHorses() throws {
        let graph = try Graph()
        var source = try ClientVisitSummarySource.read(visitID: graph.visitID, in: graph.container,
            library: graph.library, now: graph.now, locale: graph.locale)
        #expect(source.recipientContext(for: graph.alex.persistentModelID, locale: graph.locale) == nil)

        graph.alex.name = "Owner"
        graph.casey.name = "Owner"
        graph.alex.phone = nil
        graph.casey.phone = nil
        graph.alex.email = nil
        graph.casey.email = nil
        try DomainGraphValidator.save(graph.context)
        source = try ClientVisitSummarySource.read(visitID: graph.visitID, in: graph.container,
            library: graph.library, now: graph.now, locale: graph.locale)

        let alex = try #require(source.clients.first { $0.id == graph.alex.persistentModelID })
        let casey = try #require(source.clients.first { $0.id == graph.casey.persistentModelID })
        #expect(source.recipientLabel(for: alex, locale: graph.locale) == "Owner · Milo and Peanut")
        #expect(source.recipientLabel(for: casey, locale: graph.locale) == "Owner · Willow")
        #expect(source.recipientContext(for: alex.id, locale: graph.locale) == "Milo and Peanut")
        #expect(source.recipientContext(for: casey.id, locale: graph.locale) == "Willow")
    }

    @Test
    func indistinguishableRecipientsNeedDistinctContactBeforeSharing() throws {
        let graph = try Graph(sameHorseNames: true)
        graph.alex.name = "Owner"
        graph.casey.name = "Owner"
        graph.casey.phone = graph.alex.phone
        graph.casey.email = "casey@example.test"
        try DomainGraphValidator.save(graph.context)

        let model = graph.model()
        let source = try #require(model.source)
        let alex = try #require(source.clients.first { $0.id == graph.alex.persistentModelID })
        let casey = try #require(source.clients.first { $0.id == graph.casey.persistentModelID })
        #expect(source.recipientContext(for: alex.id, locale: graph.locale) == "Milo · alex@example.test")
        #expect(source.recipientContext(for: casey.id, locale: graph.locale) == "Milo · casey@example.test")
        model.selectRecipient(.client(alex.id))
        let reviewed = try #require(model.request)

        graph.casey.email = graph.alex.email
        try DomainGraphValidator.save(graph.context)
        #expect(throws: VisitSummaryError.changed) {
            try reviewed.checkCurrent(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        }
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.request == nil)
        let fresh = graph.model()
        fresh.selectRecipient(.client(casey.id))
        #expect(fresh.selection.recipient == .unselected)
    }

    @Test
    func notesAndPhotosAreExplicitAndResetAcrossRecipientsAndHorseDeselection() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        model.selection.noteIDs.insert(milo.id)
        model.selection.photographIDs.insert(graph.photoID)
        let content = try #require(model.request).content(calendar: graph.calendar, locale: graph.locale)
        #expect(content.paragraphs.contains { $0.text == "APPROVED_WORK_NOTE" })
        #expect(content.photographs.map(\.id) == [graph.photoID])
        model.selectHorse(milo, selected: false)
        #expect(model.selection.noteIDs.isEmpty && model.selection.photographIDs.isEmpty)
        model.selectHorse(milo, selected: true)
        model.selection.noteIDs.insert(milo.id)
        model.selection.photographIDs.insert(graph.photoID)
        model.selectRecipient(.client(graph.casey.persistentModelID))
        #expect(model.availableHorses.map(\.name) == ["Willow"])
        #expect(model.selection.noteIDs.isEmpty && model.selection.photographIDs.isEmpty)
        let caseyRequest = try #require(model.request)
        #expect(try !graph.text(caseyRequest).contains("Milo"))
        model.selectRecipient(.other)
        #expect(model.request == nil)
        let willow = try #require(model.availableHorses.first { $0.name == "Willow" })
        model.selectHorse(willow, selected: true)
        let text = try graph.text(try #require(model.request))
        #expect(text.contains("Willow") && !text.contains("Casey Morgan"))
    }

    @Test(arguments: [0, 1, 2])
    func forgedSelectionsCannotCrossClientHorseOrPhotoBoundaries(kind: Int) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.casey.persistentModelID))
        let source = try #require(model.source)
        let milo = try #require(source.horses.first { $0.name == "Milo" })
        switch kind {
        case 0: model.selection.visitHorseIDs.insert(milo.id)
        case 1: model.selection.noteIDs.insert(milo.id)
        default: model.selection.photographIDs.insert(graph.photoID)
        }
        #expect(model.request == nil)
        #expect(throws: VisitSummaryError.invalidSelection) {
            try VisitSummaryRequest(source: source, selection: model.selection).selectedHorses()
        }
    }

    @Test
    func nextAppointmentsExcludePastAndCompletedWorkAndCanBeOmitted() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        #expect(milo.nextAppointment?.startDate == graph.now.addingTimeInterval(7 * 86400))
        #expect(try graph.text(try #require(model.request)).contains("Next Appointment"))
        model.selection.includesNextAppointment = false
        let text = try graph.text(try #require(model.request))
        #expect(!text.contains("Next Appointment") && !text.contains("No upcoming appointment"))
    }

    @Test(arguments: ["notes", "work", "owner", "booking", "photo", "completion", "deletion", "business", "location"])
    func freshContextBlocksChangedOrDeletedSource(change: String) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        model.selection.noteIDs.insert(milo.id)
        model.selection.photographIDs.insert(graph.photoID)
        let request = try #require(model.request)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        let member = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" })
        switch change {
        case "notes": member.workNotes = "Changed note"
        case "work": member.workItems.first?.serviceNameSnapshot = "Changed performed work"
        case "owner": member.horse?.client = try other.existingModel(Client.self, for: graph.casey.persistentModelID)
        case "booking":
            let booking = try #require(try other.existingModel(Appointment.self, for: graph.bookingID))
            booking.startDate = graph.now.addingTimeInterval(8 * 86400)
        case "photo":
            let photo = try #require(member.photographs.first)
            other.delete(photo)
        case "completion": visit.completedAt = nil
        case "deletion": try RecordDeletionRules.delete(visit, in: other)
        case "business": try other.fetch(FetchDescriptor<BusinessProfile>()).first?.name = "Changed business"
        default: visit.serviceLocationNameSnapshot = "Changed location"
        }
        try DomainGraphValidator.save(other)
        #expect(throws: (any Error).self) {
            try request.checkCurrent(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        }
    }

    @Test
    func reloadClearsApprovalsForChangedNotesAndOwnership() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let milo = try #require(model.availableHorses.first { $0.name == "Milo" })
        model.selection.noteIDs.insert(milo.id)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        let member = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" })
        member.workNotes = "A new unapproved note"
        try DomainGraphValidator.save(other)
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.selection.noteIDs.isEmpty)
        member.horse?.client = try other.existingModel(Client.self, for: graph.casey.persistentModelID)
        try DomainGraphValidator.save(other)
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.selection.recipient == .client(graph.alex.persistentModelID))
        #expect(!model.selection.visitHorseIDs.contains(milo.id))
        #expect(model.request != nil)
    }

    @Test
    func reassigningAPhotoRequiresApprovalForItsNewHorse() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.selection.photographIDs.insert(graph.photoID)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        let milo = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" })
        let peanut = try #require(visit.visitHorses.first { $0.horse?.name == "Peanut" })
        let photo = try #require(milo.photographs.first)
        photo.visitHorse = peanut
        try DomainGraphValidator.save(other)
        model.load(in: graph.container, library: graph.library, now: graph.now, locale: graph.locale)
        #expect(model.source != nil)
        #expect(model.source?.horses.first { $0.name == "Peanut" }?.photographs.map(\.id) == [graph.photoID])
        #expect(model.selection.photographIDs.isEmpty)
    }

    @Test
    func pdfCentersTitleAndLabelsVisitContextBeforeEachHorse() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let request = try #require(model.request)
        let content = try request.content(calendar: graph.calendar, locale: graph.locale)
        let pdf = try #require(PDFDocument(data: VisitSummaryPDFRenderer().render(content, fileStore: graph.fileStore)))
        let page = try #require(pdf.page(at: 0))
        let title = try #require(pdf.findString("Visit Summary", withOptions: []).first)
        #expect(abs(title.bounds(for: page).midX - page.bounds(for: .mediaBox).midX) < 3)

        let text = try #require(page.string)
        for label in ["Prepared by:", "Client: Alex Carter", "Visit date:", "Location:"] {
            let metadata = try #require(text.range(of: label))
            let horse = try #require(text.range(of: "Milo"))
            #expect(metadata.lowerBound < horse.lowerBound)
        }
        #expect(text.contains("Work performed: Performed Trim") && text.contains("Next Appointment"))
        #expect(content.paragraphs.contains { $0.label == "Work performed" && $0.style == .metadata })
    }

    @Test(arguments: ["bold", "italic", "underline"])
    func savedFormattingChangesTheRenderedNoteCard(_ style: String) throws {
        let note = "Front feet balanced. Check again in six weeks."
        let formatting = try #require(WorkNoteFormatting.data(
            for: note,
            spans: [.init(location: 0, length: 19, bold: style == "bold", italic: style == "italic",
                          underline: style == "underline")]
        ))

        func render(_ formatting: Data?) throws -> Data {
            let text = WorkNoteText.attributedNote(note, formatting: formatting, font: .systemFont(ofSize: 17))
            let size = CGSize(width: 300, height: 80)
            let image = UIGraphicsImageRenderer(size: size).image { _ in
                text.draw(with: CGRect(origin: .zero, size: size), options: .usesLineFragmentOrigin, context: nil)
            }
            let pixels = try #require(image.cgImage?.dataProvider?.data)
            return pixels as Data
        }

        let plain = try render(nil)
        let styled = try render(formatting)
        #expect(styled != plain)
    }

    @Test(arguments: ["bold", "italic", "underline"])
    func pdfRendersFormattingAndListMarkersOnlyForIncludedNotes(_ style: String) throws {
        let graph = try Graph()
        let writer = ModelContext(graph.container)
        let visit = try #require(try writer.existingModel(Visit.self, for: graph.visitID))
        let milo = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" })
        let note = "Check front shoes\n• Raise front feet\n1. Open gate"
        milo.workNotes = note
        try DomainGraphValidator.save(writer)

        let plainModel = graph.model()
        plainModel.selectRecipient(.client(graph.alex.persistentModelID))
        plainModel.selection.noteIDs.insert(milo.persistentModelID)
        let plainRequest = try #require(plainModel.request)
        let plainContent = try plainRequest.content(calendar: graph.calendar, locale: graph.locale)

        let formatting = try #require(WorkNoteFormatting.data(
            for: note,
            spans: [.init(location: 0, length: 17, bold: style == "bold", italic: style == "italic",
                          underline: style == "underline")]
        ))
        milo.workNoteFormatting = formatting
        try DomainGraphValidator.save(writer)
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let excluded = try #require(model.request).content(calendar: graph.calendar, locale: graph.locale)
        #expect(!excluded.paragraphs.contains { $0.text == note || $0.noteFormatting != nil })

        model.selection.noteIDs.insert(milo.persistentModelID)
        let included = try #require(model.request).content(calendar: graph.calendar, locale: graph.locale)
        let paragraph = try #require(included.paragraphs.first { $0.text == note })
        #expect(paragraph.noteFormatting == formatting)
        let renderer = VisitSummaryPDFRenderer()
        let plainPDF = try #require(PDFDocument(data: renderer.render(plainContent, fileStore: graph.fileStore)))
        let richPDF = try #require(PDFDocument(data: renderer.render(included, fileStore: graph.fileStore)))
        let plainPage = try #require(plainPDF.page(at: 0))
        let richPage = try #require(richPDF.page(at: 0))
        let text = try #require(richPDF.string)
        #expect(text.contains("Check front shoes"))
        #expect(text.contains("• Raise front feet") && text.contains("1. Open gate"))
        #expect(!text.contains("OTHER_HORSE_NOTE"))

        let size = VisitSummaryPDFRenderer.pageBounds.size
        let plainImage = try #require(plainPage.thumbnail(of: size, for: .mediaBox).pngData())
        let richImage = try #require(richPage.thumbnail(of: size, for: .mediaBox).pngData())
        #expect(richImage != plainImage)
    }

    @Test
    func pdfPaginatesCompleteApprovedTextAndOnlySelectedPhotos() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let request = try #require(model.request)
        var paragraphs = try request.content(calendar: graph.calendar, locale: graph.locale).paragraphs
        paragraphs.append(.init(text: String(repeating: "Long work notes with readable words. ", count: 900) + "FinalApprovedNoteMarker", style: .body))
        let content = VisitSummaryPDFContent(paragraphs: paragraphs,
            photographs: [.init(id: graph.photoID, caption: "Photo 1")], locale: graph.locale)
        let original = try Data(contentsOf: graph.fileStore.canonicalURL(for: graph.photoID))
        let data = try VisitSummaryPDFRenderer().render(content, fileStore: graph.fileStore)
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount > 2)
        let text = try #require(pdf.string)
        #expect(text.components(separatedBy: .whitespacesAndNewlines).joined().contains("FinalApprovedNoteMarker"))
        #expect(text.contains("Performed Trim"))
        #expect(text.contains("Photo 1"))
        #expect(!text.contains("SAFETY_SECRET") && !text.contains("Willow"))
        #expect(try Data(contentsOf: graph.fileStore.canonicalURL(for: graph.photoID)) == original)
    }

    @Test
    func missingSelectedPhotoFailsRatherThanSilentlyDisappearing() throws {
        let graph = try Graph()
        let content = VisitSummaryPDFContent(paragraphs: [.init(text: "Summary", style: .title)],
            photographs: [.init(id: UUID(), caption: "Selected missing photo")], locale: graph.locale)
        #expect(throws: VisitSummaryError.photographUnavailable) {
            try VisitSummaryPDFRenderer().render(content, fileStore: graph.fileStore)
        }
    }

    @Test
    func corruptSelectedPhotoFailsAndTemporaryDocumentRemovalIsScoped() throws {
        let graph = try Graph()
        try Data("Not an image".utf8).write(to: graph.fileStore.canonicalURL(for: graph.photoID))
        let content = VisitSummaryPDFContent(paragraphs: [.init(text: "Summary", style: .title)],
            photographs: [.init(id: graph.photoID, caption: "Selected photo")], locale: graph.locale)
        #expect(throws: VisitSummaryError.photographUnavailable) {
            try VisitSummaryPDFRenderer().render(content, fileStore: graph.fileStore)
        }
        let first = try VisitSummaryDocument(data: Data("First".utf8), root: graph.directory)
        let second = try VisitSummaryDocument(data: Data("Second".utf8), root: graph.directory)
        #expect(first.url != second.url)
        first.remove()
        #expect(!FileManager.default.fileExists(atPath: first.url.path))
        #expect(FileManager.default.fileExists(atPath: second.url.path))
        #expect(FileManager.default.fileExists(atPath: graph.fileStore.canonicalURL(for: graph.photoID).path))
        second.remove()
    }

    @Test
    func shareFilenameKeepsOwnerNamesInsideOneSafePathComponent() throws {
        let title = "Farrier / Shop — Ridge: Side"
        let document = try VisitSummaryDocument(data: Data(), title: title, filename: "../\(title)/2026-12-17")
        defer { document.remove() }
        #expect(document.title == title)
        #expect(document.url.lastPathComponent == "Farrier Shop — Ridge Side 2026-12-17.pdf")
        #expect(document.url.deletingLastPathComponent().lastPathComponent.hasPrefix("FarrierFlow-VisitSummary-"))
    }

    @Test(arguments: [false, true])
    func shareCompletionDistinguishesCancellationAndFailure(didFail: Bool) async throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { $0.beginPage() }
        let document = try VisitSummaryDocument(data: data)
        defer { document.remove() }
        let result = await withCheckedContinuation { continuation in
            let controller = VisitSummaryShareSheet(document: document) {
                continuation.resume(returning: $0)
            }.makeController()
            controller.completionWithItemsHandler?(nil, false, nil,
                didFail ? NSError(domain: "VisitSummaryTests", code: 1) : nil)
        }
        #expect(result == didFail)
    }

    @Test
    func preparedPDFIsScopedCleanedAndCannotBeSharedAfterACorrection() async throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let request = try #require(model.request)
        let preview = VisitSummaryPreviewModel()
        await preview.prepare(request, in: graph.container, library: graph.library, now: graph.now,
            calendar: graph.calendar, locale: graph.locale, writer: .init(root: graph.directory))
        let document = try #require(preview.document)
        let pdf = try #require(PDFDocument(url: document.url))
        #expect(document.title == "Test Farrier — North Field")
        #expect(document.url.lastPathComponent.hasPrefix("Test Farrier — North Field — "))
        #expect(document.url.pathExtension == "pdf")
        #expect(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == document.title)
        #expect(pdf.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String == "Test Farrier")
        let controller = UIActivityViewController(activityItems: [document.url], applicationActivities: nil)
        let shareItem = VisitSummaryShareItem(document: document)
        let metadata = try #require(shareItem.activityViewControllerLinkMetadata(controller))
        #expect(metadata.title == document.title)
        #expect(metadata.url == document.url)
        #expect(metadata.imageProvider != nil)
        #expect(shareItem.activityViewController(controller, itemForActivityType: nil) as? URL == document.url)
        #expect(preview.checkedDocument(request, in: graph.container, library: graph.library, now: graph.now, locale: graph.locale) != nil)
        let other = ModelContext(graph.container)
        let visit = try #require(try other.existingModel(Visit.self, for: graph.visitID))
        visit.serviceLocationNameSnapshot = "Corrected location"
        try DomainGraphValidator.save(other)
        #expect(preview.checkedDocument(request, in: graph.container, library: graph.library, now: graph.now, locale: graph.locale) == nil)
        #expect(!FileManager.default.fileExists(atPath: document.url.path))
        #expect(preview.failure == .changed)
        #expect(FileManager.default.fileExists(atPath: graph.fileStore.canonicalURL(for: graph.photoID).path))
    }

    @Test
    func cancellingPreparationLeavesNoExportAndDoesNotChangeRecords() async throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        let request = try #require(model.request)
        let preview = VisitSummaryPreviewModel()
        let task = Task {
            await preview.prepare(request, in: graph.container, library: graph.library, now: graph.now,
                calendar: graph.calendar, locale: graph.locale, writer: .init(root: graph.directory))
        }
        task.cancel()
        await task.value
        #expect(preview.document == nil && preview.failure == nil && !preview.isPreparing)
        #expect(try FileManager.default.contentsOfDirectory(atPath: graph.directory.path).allSatisfy { !$0.hasPrefix("FarrierFlow-VisitSummary-") })
        #expect(try graph.context.fetchCount(FetchDescriptor<Visit>()) == 2)
        #expect(try graph.context.fetchCount(FetchDescriptor<Photograph>()) == 1)
    }

    @MainActor
    private final class Graph {
        let container: ModelContainer
        let context: ModelContext
        let directory: URL
        let fileStore: PhotographFileStore
        let library: PhotographLibrary
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let locale = Locale(identifier: "en_US")
        let calendar = Calendar(identifier: .gregorian)
        let alex: Client
        let casey: Client
        let visitID: PersistentIdentifier
        let unservicedVisitID: PersistentIdentifier
        let bookingID: PersistentIdentifier
        let photoID = UUID()
        init(sameHorseNames: Bool = false) throws {
            container = try ModelContainerFactory.inMemoryTest()
            context = ModelContext(container)
            directory = FileManager.default.temporaryDirectory.appending(path: "VisitSummaryTests-\(UUID())")
            fileStore = PhotographFileStore(rootURL: directory.appending(path: "Photos"))
            library = PhotographLibrary(container: container, fileStore: fileStore, protectedDataAvailable: { true })
            try fileStore.prepareDirectories()
            alex = Client(name: "Alex Carter", phone: "+15550101001", email: "alex@example.test", notes: "CLIENT_SECRET")
            casey = Client(name: "Casey Morgan")
            let barn = Barn(name: "North Field", contactNotes: "BARN_SECRET")
            context.insert(alex); context.insert(casey); context.insert(barn)
            let fixtureContext = context
            let pairs = sameHorseNames ? [("Milo", alex), ("Milo", casey)]
                : [("Milo", alex), ("Peanut", alex), ("Willow", casey)]
            let horses = pairs.map {
                let horse = Horse(name: $0.0, safetyNotes: "SAFETY_SECRET", client: $0.1, currentBarn: barn)
                fixtureContext.insert(horse)
                return horse
            }
            let appointment = ModelFixtures.makeAppointment(startDate: now.addingTimeInterval(-3600), barn: barn, horses: horses, in: context)
            appointment.notes = "APPOINTMENT_SECRET"
            let visit = ModelFixtures.makeVisit(startedAt: appointment.startDate, completedAt: now.addingTimeInterval(-1800), appointment: appointment, in: context)
            let service = ModelFixtures.makeService(name: "Renamed Service", in: context)
            for member in visit.visitHorses {
                member.outcomeRawValue = VisitOutcome.serviced.rawValue
                member.workNotes = member.horse?.name == "Milo" ? "APPROVED_WORK_NOTE" : "OTHER_HORSE_NOTE"
                let work = WorkItem(serviceNameSnapshot: "Performed Trim", amountMinorUnits: 12345, service: service, visitHorse: member)
                context.insert(work); member.workItems.append(work)
            }
            let milo = try #require(visit.visitHorses.first { $0.horse?.name == "Milo" })
            let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 16)).image { draw in
                UIColor.systemOrange.setFill(); draw.fill(CGRect(x: 0, y: 0, width: 24, height: 16))
            }
            let data = try #require(image.jpegData(compressionQuality: 0.8))
            try data.write(to: fileStore.canonicalURL(for: photoID), options: [.atomic, .completeFileProtection])
            let photo = Photograph(id: photoID, createdAt: now, pixelWidth: 24, pixelHeight: 16, byteCount: Int64(data.count), visitHorse: milo)
            context.insert(photo); milo.photographs.append(photo)
            let booking = ModelFixtures.makeAppointment(startDate: now.addingTimeInterval(7 * 86400), barn: barn, horses: [horses[0]], in: context)
            _ = ModelFixtures.makeAppointment(startDate: now.addingTimeInterval(-86400), barn: barn, horses: [horses[0]], in: context)
            let completedBooking = ModelFixtures.makeAppointment(startDate: now.addingTimeInterval(86400), barn: barn, horses: [horses[0]], in: context)
            let completed = ModelFixtures.makeVisit(startedAt: now.addingTimeInterval(-600), completedAt: now.addingTimeInterval(-300), appointment: completedBooking, in: context)
            for member in completed.visitHorses { member.outcomeRawValue = VisitOutcome.notServiced.rawValue }
            _ = ModelFixtures.makeBusinessProfile(name: "Test Farrier", in: context)
            try DomainGraphValidator.save(context)
            visitID = visit.persistentModelID
            unservicedVisitID = completed.persistentModelID
            bookingID = booking.persistentModelID
        }
        deinit { try? FileManager.default.removeItem(at: directory) }
        func model() -> ClientVisitSummaryModel {
            let model = ClientVisitSummaryModel(visitID: visitID)
            model.load(in: container, library: library, now: now, locale: locale)
            return model
        }
        func invoice(for client: Client, visits: Set<PersistentIdentifier>) throws -> PersistentIdentifier {
            try InvoiceGenerationUseCase.generate(.init(clientID: client.persistentModelID,
                selectedVisitIDs: visits, invoiceDate: now, dueDate: nil, note: ""), in: ModelContext(container))
        }
        func addAlexVisit(amountMinorUnits: Int64) throws -> PersistentIdentifier {
            let visit = try #require(try context.existingModel(Visit.self, for: visitID))
            let horse = try #require(visit.visitHorses.first { $0.horse?.client === alex }?.horse)
            let barn = try #require(horse.currentBarn)
            let start = now.addingTimeInterval(-7200)
            let appointment = ModelFixtures.makeAppointment(startDate: start, barn: barn, horses: [horse], in: context)
            let additional = ModelFixtures.makeVisit(startedAt: start, completedAt: start.addingTimeInterval(600),
                appointment: appointment, in: context)
            let member = try #require(additional.visitHorses.first)
            member.outcomeRawValue = VisitOutcome.serviced.rawValue
            let service = ModelFixtures.makeService(name: "Second Trim", in: context)
            let work = WorkItem(serviceNameSnapshot: service.name, amountMinorUnits: amountMinorUnits, service: service, visitHorse: member)
            context.insert(work)
            member.workItems.append(work)
            try DomainGraphValidator.save(context)
            return additional.persistentModelID
        }
        func text(_ request: VisitSummaryRequest) throws -> String {
            try request.content(calendar: calendar, locale: locale, reviewedAt: now).paragraphs.map(\.text).joined(separator: "\n")
        }
    }
}
