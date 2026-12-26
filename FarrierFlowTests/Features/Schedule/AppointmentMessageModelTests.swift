import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import FarrierFlow

@Suite("Appointment messages", .serialized)
@MainActor
struct AppointmentMessageModelTests {
    @Test
    func singleClientOpensWithAReadyDraftWithoutSelectingHorses() throws {
        let graph = try Graph()
        graph.horses[2].client = graph.alex
        try DomainGraphValidator.save(graph.context)
        let model = AppointmentMessageModel(appointmentID: graph.appointment.persistentModelID)
        model.load(in: graph.context, now: graph.now, calendar: graph.calendar, locale: graph.locale)
        #expect(model.options.recipient == .client(graph.alex.persistentModelID))
        #expect(model.options.horseIDs == Set(graph.horses.map(\.persistentModelID)))
        #expect(model.hasDraft && model.canShare)
        #expect(model.body.contains("Milo") && model.body.contains("Willow"))
        model.options.kind = .preparation
        model.refreshDraftIfUnedited(now: graph.now, calendar: graph.calendar, locale: graph.locale)
        #expect(model.canShare && model.body.contains("Please have"))
        model.body += " KEEP MY EDIT"
        let edited = model.body
        model.options.includesAddress = false
        model.refreshDraftIfUnedited(now: graph.now, calendar: graph.calendar, locale: graph.locale)
        #expect(model.body == edited)
        #expect(model.needsDraftUpdate && !model.canShare)
    }

    @Test
    func choosingAMultiClientRecipientAutomaticallyDraftsOnlyTheirHorses() throws {
        let graph = try Graph()
        let model = graph.model()
        #expect(model.options.recipient == .unselected && !model.hasDraft)
        model.selectRecipient(.client(graph.casey.persistentModelID))
        model.refreshDraftIfUnedited(now: graph.now, calendar: graph.calendar, locale: graph.locale)
        #expect(model.canShare)
        #expect(model.body.contains("Willow"))
        #expect(!model.body.contains("Milo") && !model.body.contains("Alex"))
    }

    @Test
    func draftUsesTheSavedBarnTimeZoneWhenThePhoneIsElsewhere() throws {
        let graph = try Graph()
        var phoneCalendar = graph.calendar
        phoneCalendar.timeZone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        var source = try #require(graph.model().source)
        source.timeZoneIdentifier = "America/New_York"
        var options = AppointmentMessageOptions()
        options.recipient = .client(graph.alex.persistentModelID)
        options.horseIDs = Set(graph.horses.prefix(2).map(\.persistentModelID))
        let draft = AppointmentMessageText.formattedDraft(source: source, options: options,
            calendar: phoneCalendar, locale: graph.locale)
        let text = String(draft.characters)
        #expect(text.contains("6:00") && text.contains("EDT"))
        #expect(!text.contains("10:00"))
    }

    @Test
    @available(iOS 26, *)
    func handoffKeepsStyledMailAndReadablePlainText() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        var draft = AttributedString("Bring & check <boots>")
        draft.swiftUI.font = .body.bold().italic()
        draft.swiftUI.underlineStyle = .single
        model.formattedBody = draft

        #expect(model.hasManualEdits)
        let payload = try #require(model.prepareShare(in: graph.context, now: graph.now))
        #expect(payload.body == "Bring & check <boots>")
        #expect(payload.htmlBody.contains("<strong><em><u>Bring &amp; check &lt;boots&gt;</u></em></strong>"))
    }

    @Test
    @available(iOS 26, *)
    func formattingWithoutChangingWordsProtectsTheDraftFromAutomaticReplacement() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        try #require(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        let originalText = model.body
        model.formattedBody.swiftUI.underlineStyle = .single
        let formattedDraft = model.formattedBody

        model.options.kind = .preparation
        model.refreshDraftIfUnedited(now: graph.now, calendar: graph.calendar, locale: graph.locale)

        #expect(model.hasManualEdits)
        #expect(model.needsDraftUpdate)
        #expect(model.body == originalText)
        #expect(model.formattedBody == formattedDraft)
    }

    @Test
    @available(iOS 26, *)
    func changingListStylesReplacesMarkersWithoutChangingText() {
        var draft = AttributedString("Bring boots\nOpen the gate\nThank you.")
        var selection = AttributedTextSelection(range: draft.startIndex..<draft.endIndex)
        RichTextListStyle.numbers.apply(to: &draft, selection: &selection)
        #expect(String(draft.characters) == "1. Bring boots\n2. Open the gate\n3. Thank you.")

        selection = AttributedTextSelection(range: draft.startIndex..<draft.endIndex)
        RichTextListStyle.bullets.apply(to: &draft, selection: &selection)
        #expect(String(draft.characters) == "• Bring boots\n• Open the gate\n• Thank you.")
    }

    @Test
    @available(iOS 26, *)
    func startingAListPlacesTheCursorAfterTheMarker() {
        var draft = AttributedString()
        var selection = AttributedTextSelection(insertionPoint: draft.startIndex)
        RichTextListStyle.bullets.apply(to: &draft, selection: &selection)
        draft.replaceSelection(&selection, withCharacters: "Bring boots")
        #expect(String(draft.characters) == "• Bring boots")
    }

    @Test
    @available(iOS 26, *)
    func returnContinuesListsAndLeavesAnEmptyItem() {
        var draft = AttributedString("• Bring boots")
        var selection = AttributedTextSelection(insertionPoint: draft.endIndex)
        var previous = draft
        draft.replaceSelection(&selection, withCharacters: "\n")
        RichTextListStyle.continueAfterReturn(from: previous, in: &draft, selection: &selection)
        #expect(String(draft.characters) == "• Bring boots\n• ")
        #expect(RichTextListStyle.bullets.isActive(in: draft, selection: selection))
        previous = draft
        draft.replaceSelection(&selection, withCharacters: "\n")
        RichTextListStyle.continueAfterReturn(from: previous, in: &draft, selection: &selection)
        #expect(String(draft.characters) == "• Bring boots\n")
        #expect(!RichTextListStyle.bullets.isActive(in: draft, selection: selection))
    }

    @Test
    @available(iOS 26, *)
    func returningInsideNumberedListKeepsTheCursorAndRenumbersFollowingItems() throws {
        var draft = AttributedString("8. Bring boots\n9. Open the gate\n10. Take notes")
        let firstNewline = draft.characters.firstIndex(where: \.isNewline)
        let newline = try #require(firstNewline)
        var selection = AttributedTextSelection(insertionPoint: newline)
        let previous = draft
        draft.replaceSelection(&selection, withCharacters: "\n")
        RichTextListStyle.continueAfterReturn(from: previous, in: &draft, selection: &selection)
        draft.replaceSelection(&selection, withCharacters: "Check shoes")
        #expect(String(draft.characters) == "8. Bring boots\n9. Check shoes\n10. Open the gate\n11. Take notes")
    }

    @Test
    @available(iOS 26, *)
    func selectedTextKeepsItsWeightWhenItalicAndUnderlineAreToggled() throws {
        var draft = AttributedString("Keep upright, bring boots")
        let range = try #require(draft.range(of: "bring boots"))
        var selection = AttributedTextSelection(range: range)
        for style in RichTextStyle.allCases {
            draft.transformAttributes(in: &selection) { style.set(true, on: &$0) }
        }
        let html = AppointmentMessageText.emailHTML(body: draft)
        #expect(html.contains("Keep upright, <strong><em><u>bring boots</u></em></strong>"))
        draft.transformAttributes(in: &selection) { RichTextStyle.italic.set(false, on: &$0) }
        #expect(AppointmentMessageText.emailHTML(body: draft).contains("<strong><u>bring boots</u></strong>"))
    }

    @Test
    func emailUsesOnlyTheReviewedClientsContactAndPreservesEditedFieldLines() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.body = "Hello Alex,\nDate: My revised time\nHorses: Milo & Peanut\nKeep <this> & \"that\" exactly."
        let payload = try #require(model.prepareShare(in: graph.context, now: graph.now))
        #expect(payload.email == "alex@example.test")
        #expect(payload.subject.contains("confirmation") && payload.subject.contains("Oct 22, 2026"))
        #expect(payload.body == model.body)
        #expect(payload.htmlBody.contains("Date: My revised time"))
        #expect(payload.htmlBody.contains("Horses: Milo &amp; Peanut"))
        #expect(!payload.htmlBody.contains("<strong>"))
        #expect(payload.htmlBody.contains("Keep &lt;this&gt; &amp; &quot;that&quot; exactly."))
        #expect(!payload.htmlBody.contains("North Field") && !payload.htmlBody.contains("Willow"))
        model.selectRecipient(.client(graph.casey.persistentModelID))
        #expect(model.prepareShare(in: graph.context, now: graph.now) == nil)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale, replacingEdits: true))
        #expect(try #require(model.prepareShare(in: graph.context, now: graph.now)).email == nil)
    }

    @Test
    func anotherRecipientNeverInheritsAnOwnersEmail() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.other)
        model.selectHorse(graph.horses[0].persistentModelID, selected: true)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        let payload = try #require(model.prepareShare(in: graph.context, now: graph.now))
        #expect(payload.phone == nil && payload.email == nil)
        #expect(!payload.htmlBody.contains("Alex Carter") && !payload.htmlBody.contains("alex@example.test"))
    }

    @Test
    func defaultDraftSeparatesAppointmentDetailsAndKeepsTheDateAndZone() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("Hi Alex Carter,\n\nConfirming our appointment.\n\n"))
        #expect(!model.body.contains("Thursday"))
        #expect(model.body.contains("Date: Oct 22, 2026"))
        #expect(model.body.contains("\nLocation: North Field\nHorses: Milo and Peanut"))
        #expect(model.body.contains("GMT"))
        #expect(!model.hasManualEdits)
        if #available(iOS 26, *) {
            #expect(AppointmentMessageText.emailHTML(body: model.formattedBody)
                .contains("<strong>Location:</strong> North Field"))
        }
    }

    @Test
    func lateDraftOnlyRepeatsTheDateWhenArrivalMovesToAnotherDay() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.kind = .runningLate
        model.options.arrivalDate = graph.start.addingTimeInterval(900)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.components(separatedBy: "Oct 22, 2026").count == 2)
        model.options.arrivalDate = graph.start.addingTimeInterval(86_400 + 900)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("Oct 22, 2026") && model.body.contains("Oct 23, 2026"))
    }

    @Test
    func explicitRecipientScopesHorsesAndExcludesInternalAndOptInNotes() throws {
        let graph = try Graph()
        let model = graph.model()
        #expect(model.source?.clients.count == 2)
        #expect(!model.canGenerate)
        #expect(!model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.options.horseIDs == Set(graph.horses.prefix(2).map(\.persistentModelID)))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("Alex Carter"))
        #expect(model.body.contains("Milo") && model.body.contains("Peanut"))
        #expect(model.body.contains("North Field") && model.body.contains("100 Test Lane"))
        for excluded in ["Casey Morgan", "Willow", "SAFETY_SECRET", "CLIENT_SECRET", "ARRIVAL_NOTE", "APPOINTMENT_NOTE"] {
            #expect(!model.body.contains(excluded))
        }
        let payload = try #require(model.prepareShare(in: graph.context, now: graph.now))
        #expect(payload.phone == "+15550101001")
        #expect(payload.body == model.body)
        #expect(try graph.context.fetchCount(FetchDescriptor<Appointment>()) == 1)
        #expect(try graph.context.fetchCount(FetchDescriptor<Visit>()) == 0)
    }

    @Test
    func notesRequireOptInAndRecipientChangesRetainTextButRequireAnUpdate() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.includesArrivalNotes = true
        model.options.includesAppointmentNotes = true
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("ARRIVAL_NOTE") && model.body.contains("APPOINTMENT_NOTE"))
        let oldBody = model.body
        model.selectRecipient(.client(graph.casey.persistentModelID))
        #expect(!model.options.includesArrivalNotes && !model.options.includesAppointmentNotes)
        #expect(model.options.horseIDs == [graph.horses[2].persistentModelID])
        #expect(model.body == oldBody)
        #expect(!model.canShare)
        #expect(model.prepareShare(in: graph.context, now: graph.now) == nil)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("Casey Morgan") && model.body.contains("Willow"))
        #expect(!model.body.contains("Alex Carter") && !model.body.contains("Milo"))
        #expect(!model.body.contains("ARRIVAL_NOTE") && !model.body.contains("APPOINTMENT_NOTE"))
    }

    @Test
    func anotherRecipientRequiresExplicitHorseSelectionAndNoPhoneIsInferred() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.other)
        #expect(!model.canGenerate)
        model.selectHorse(graph.horses[2].persistentModelID, selected: true)
        model.options.includesAddress = false
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("Willow"))
        #expect(!model.body.contains("Milo") && !model.body.contains("100 Test Lane"))
        #expect(!model.body.contains("Alex Carter") && !model.body.contains("Casey Morgan"))
        #expect(try #require(model.prepareShare(in: graph.context, now: graph.now)).phone == nil)
    }

    @Test(arguments: AppointmentMessageKind.allCases)
    func templatesAreEditableAndDoNotOverwriteManualChanges(kind: AppointmentMessageKind) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.kind = kind
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        switch kind {
        case .confirmation: #expect(model.body.contains("Confirming"))
        case .preparation: #expect(model.body.contains("Please have the horses below ready")
                                    && model.body.contains("Horses: Milo and Peanut"))
        case .runningLate: #expect(model.body.contains("ETA:"))
        }
        model.body += "\nCUSTOM EDIT"
        model.options.includesAddress = false
        #expect(!model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.body.contains("CUSTOM EDIT"))
        #expect(!model.canShare)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale, replacingEdits: true))
        #expect(!model.body.contains("CUSTOM EDIT") && !model.body.contains("100 Test Lane"))
        model.body += "\nAPPROVED EDIT"
        #expect(try #require(model.prepareShare(in: graph.context, now: graph.now)).body.contains("APPROVED EDIT"))
    }

    @Test
    func runningLateCannotShareAnExpiredOrEarlierArrival() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.kind = .runningLate
        model.options.arrivalDate = graph.start
        #expect(!model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.alert?.title == "Review Arrival Time")
        model.options.arrivalDate = graph.start.addingTimeInterval(900)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.prepareShare(in: graph.context, now: graph.start.addingTimeInterval(900)) == nil)
        #expect(model.alert?.title == "Review Arrival Time")
    }

    @Test(arguments: SourceChange.allCases)
    fileprivate func freshReadBlocksChangesDeletionAndCompletion(change: SourceChange) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        if change == .notes { model.options.includesAppointmentNotes = true }
        if change == .arrivalNotes { model.options.includesArrivalNotes = true }
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.body += "\nKEEP MY TEXT"
        let other = ModelContext(graph.container)
        let appointment = try #require(try other.existingModel(Appointment.self, for: graph.appointment.persistentModelID))
        let barn = try #require(appointment.barn)
        switch change {
        case .date: appointment.startDate = graph.start.addingTimeInterval(86_400)
        case .timeZone: appointment.timeZoneIdentifier = "America/New_York"
        case .notes: appointment.notes = "Changed appointment note"
        case .arrivalNotes: barn.contactNotes = "Changed included arrival note"
        case .address: barn.address = "Changed included address"
        case .barnName: barn.name = "Changed barn"
        case .horseName:
            let horse = try #require(try other.existingModel(Horse.self, for: graph.horses[0].persistentModelID))
            horse.name = "Changed selected horse"
        case .businessName:
            let profile = try #require(try other.fetch(FetchDescriptor<BusinessProfile>()).first)
            profile.name = "Changed signature"
        case .email:
            let client = try #require(try other.existingModel(Client.self, for: graph.alex.persistentModelID))
            client.email = "changed@example.test"
        case .phone:
            let client = try #require(try other.existingModel(Client.self, for: graph.alex.persistentModelID))
            client.phone = "+15550109999"
        case .owner:
            let horse = try #require(try other.existingModel(Horse.self, for: graph.horses[0].persistentModelID))
            let newOwner = try #require(try other.existingModel(Client.self, for: graph.casey.persistentModelID))
            horse.client = newOwner
        case .deleted: try RecordDeletionRules.delete(appointment, in: other)
        case .completed:
            let visit = ModelFixtures.makeVisit(startedAt: graph.start, completedAt: graph.start.addingTimeInterval(60),
                appointment: appointment, in: other)
            for member in visit.visitHorses { member.outcomeRawValue = "notServiced" }
        }
        try DomainGraphValidator.save(other)
        #expect(model.prepareShare(in: graph.context, now: graph.now) == nil)
        #expect(model.needsReload)
        #expect(model.alert?.title == "Appointment Changed")
        #expect(model.body.contains("KEEP MY TEXT"))
        model.load(in: graph.context, now: graph.now)
        #expect(model.body.contains("KEEP MY TEXT"))
        #expect(!model.canShare)
        if change == .deleted || change == .completed { #expect(model.source == nil) }
        else {
            #expect(!model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
            #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale, replacingEdits: true))
            let payload = try #require(model.prepareShare(in: graph.context, now: graph.now))
            if change == .phone { #expect(payload.phone == "+15550109999") }
            if change == .email { #expect(payload.email == "changed@example.test") }
            if change == .owner { #expect(!payload.body.contains("Milo")) }
            if change == .date { #expect(payload.body.contains("Oct 23, 2026")) }
            if change == .timeZone { #expect(payload.body.contains("EDT")) }
        }
    }

    @Test(arguments: UnusedChange.allCases, RefreshPath.allCases)
    fileprivate func unusedChangesPreserveAnEditedDraft(change: UnusedChange, refresh: RefreshPath) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.includesAddress = false
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.body += "\nKEEP MY WORDING"
        let reviewedText = model.body
        let other = ModelContext(graph.container)
        let appointment = try #require(try other.existingModel(Appointment.self, for: graph.appointment.persistentModelID))
        let barn = try #require(appointment.barn)
        switch change {
        case .appointmentNotes: appointment.notes = "New excluded appointment note"
        case .arrivalNotes: barn.contactNotes = "New excluded arrival note"
        case .address: barn.address = "New excluded address"
        case .otherContact:
            let client = try #require(try other.existingModel(Client.self, for: graph.casey.persistentModelID))
            client.phone = "+15550109999"
            client.name = "Another owner"
        case .otherHorse:
            let horse = try #require(try other.existingModel(Horse.self, for: graph.horses[2].persistentModelID))
            horse.name = "Another horse"
        }
        try DomainGraphValidator.save(other)
        switch refresh {
        case .background: model.checkForChanges(in: graph.context)
        case .reload: model.load(in: graph.context, now: graph.now)
        case .handoff: break
        }
        #expect(model.prepareShare(in: graph.context, now: graph.now)?.body == reviewedText)
        #expect(model.canShare)
        #expect(!model.needsReload)
        #expect(model.body == reviewedText)
        #expect(model.hasManualEdits)
        if change == .appointmentNotes {
            #expect(model.source?.appointmentNotes == "New excluded appointment note")
            model.options.includesAppointmentNotes = true
            #expect(!model.canShare)
        }
    }

    @Test(arguments: [AppointmentMessageKind.confirmation, .preparation])
    func unusedArrivalChoiceDoesNotInvalidateEditedText(kind: AppointmentMessageKind) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.kind = kind
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.body += "\nKEEP MY WORDING"
        model.options.arrivalDate = graph.start.addingTimeInterval(7200)
        #expect(model.canShare)
        #expect(model.prepareShare(in: graph.context, now: graph.now)?.body == model.body)
    }

    @Test(arguments: [15, 30, 60])
    func arrivalShortcutsUseCurrentTimeAndKeepLateValidation(minutes: Int) throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.kind = .runningLate
        let now = graph.start.addingTimeInterval(-30 * 60)
        model.selectArrival(minutesFromNow: minutes, now: now)
        #expect(model.options.arrivalDate == now.addingTimeInterval(TimeInterval(minutes * 60)))
        if minutes <= 30 {
            #expect(model.arrivalGuidance(now: now) != nil)
            #expect(!model.generateDraft(now: now, calendar: graph.calendar, locale: graph.locale))
        } else {
            #expect(model.arrivalGuidance(now: now) == nil)
            #expect(model.generateDraft(now: now, calendar: graph.calendar, locale: graph.locale))
            #expect(model.prepareShare(in: graph.context, now: model.options.arrivalDate) == nil)
            #expect(String(localized: try #require(model.arrivalGuidance(now: model.options.arrivalDate))).contains("later than now"))
        }
    }

    @Test
    func previewRetainsItsOriginalRecipientHorsesAndTimingUntilReplacement() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.body += "\nKEEP THIS"
        let preview = try #require(model.preview)
        #expect(preview.client?.name == "Alex Carter")
        #expect(Set(preview.horses.map(\.name)) == ["Milo", "Peanut"])
        #expect(preview.startDate == graph.start)
        model.selectRecipient(.client(graph.casey.persistentModelID))
        #expect(model.preview == preview)
        #expect(model.needsDraftUpdate)
        #expect(!model.canShare)
        #expect(!model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale, replacingEdits: true))
        #expect(model.preview?.client?.name == "Casey Morgan")
        #expect(model.preview?.horses.map(\.name) == ["Willow"])
        #expect(!model.needsDraftUpdate)
    }

    @Test
    func manualRecipientStillRequiresReviewWhenASelectedHorseChangesOwner() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.other)
        model.selectHorse(graph.horses[0].persistentModelID, selected: true)
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        let other = ModelContext(graph.container)
        let horse = try #require(try other.existingModel(Horse.self, for: graph.horses[0].persistentModelID))
        let newOwner = try #require(try other.existingModel(Client.self, for: graph.casey.persistentModelID))
        horse.client = newOwner
        try DomainGraphValidator.save(other)
        model.checkForChanges(in: graph.context)
        #expect(model.needsReload)
        #expect(model.needsDraftUpdate)
        #expect(model.prepareShare(in: graph.context, now: graph.now) == nil)
    }

    @Test
    func emptyEditsAndForgedHorseSelectionsCannotBeShared() throws {
        let graph = try Graph()
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        model.options.horseIDs.insert(graph.horses[2].persistentModelID)
        #expect(!model.canGenerate)
        #expect(!model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.options.horseIDs = [graph.horses[0].persistentModelID]
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        model.body = " \n "
        #expect(!model.canShare)
        #expect(model.prepareShare(in: graph.context, now: graph.now) == nil)
    }

    @Test
    func missingPhoneAndBusinessProfileStillAllowAManualShareDraft() throws {
        let graph = try Graph()
        graph.alex.phone = nil
        graph.alex.email = nil
        for profile in try graph.context.fetch(FetchDescriptor<BusinessProfile>()) { graph.context.delete(profile) }
        try DomainGraphValidator.save(graph.context)
        let model = graph.model()
        model.selectRecipient(.client(graph.alex.persistentModelID))
        #expect(model.generateDraft(now: graph.now, calendar: graph.calendar, locale: graph.locale))
        let payload = try #require(model.prepareShare(in: graph.context, now: graph.now))
        #expect(payload.phone == nil)
        #expect(payload.body.contains("Thank you."))
    }

    @Test
    func dateFormattingIncludesTheLocalZoneAcrossRepeatedClockTimes() throws {
        let graph = try Graph()
        var calendar = graph.calendar
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let first = try #require(ISO8601DateFormatter().date(from: "2026-11-01T05:30:00Z"))
        let second = try #require(ISO8601DateFormatter().date(from: "2026-11-01T06:30:00Z"))
        let a = AppointmentMessageText.date(first, calendar: calendar, locale: graph.locale)
        let b = AppointmentMessageText.date(second, calendar: calendar, locale: graph.locale)
        #expect(a != b)
        #expect(a.contains("EDT"))
        #expect(b.contains("EST"))
    }

    fileprivate enum SourceChange: CaseIterable {
        case date, timeZone, notes, phone, email, owner, horseName, barnName, address, arrivalNotes, businessName, deleted, completed
    }
    fileprivate enum UnusedChange: CaseIterable { case appointmentNotes, arrivalNotes, address, otherContact, otherHorse }
    fileprivate enum RefreshPath: CaseIterable { case background, reload, handoff }

    @MainActor
    private final class Graph {
        let container: ModelContainer
        let context: ModelContext
        let now: Date
        let start: Date
        let calendar: Calendar
        let locale = Locale(identifier: "en_US")
        let alex: Client
        let casey: Client
        let horses: [Horse]
        let appointment: Appointment
        init() throws {
            container = try ModelContainerFactory.inMemoryTest()
            context = ModelContext(container)
            now = try #require(ISO8601DateFormatter().date(from: "2026-10-22T09:00:00Z"))
            start = now.addingTimeInterval(3600)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
            self.calendar = calendar
            alex = Client(name: "Alex Carter", phone: "+15550101001", email: "alex@example.test", notes: "CLIENT_SECRET")
            casey = Client(name: "Casey Morgan", phone: "+15550101002")
            let barn = Barn(name: "North Field", address: "100 Test Lane", contactNotes: "ARRIVAL_NOTE")
            for client in [alex, casey] { context.insert(client) }
            context.insert(barn)
            let fixtureContext = context
            horses = [("Milo", alex), ("Peanut", alex), ("Willow", casey)].map {
                let horse = Horse(name: $0.0, safetyNotes: "SAFETY_SECRET", client: $0.1, currentBarn: barn)
                fixtureContext.insert(horse)
                return horse
            }
            appointment = ModelFixtures.makeAppointment(startDate: start, barn: barn, horses: horses, in: context)
            appointment.timeZoneIdentifier = "GMT"
            appointment.notes = "APPOINTMENT_NOTE"
            _ = ModelFixtures.makeBusinessProfile(name: "Test Farrier", in: context)
            try DomainGraphValidator.save(context)
        }
        func model() -> AppointmentMessageModel {
            let model = AppointmentMessageModel(appointmentID: appointment.persistentModelID)
            model.load(in: context, now: now)
            return model
        }
    }
}
