import Foundation
import Observation
import SwiftData
import SwiftUI

nonisolated enum AppointmentMessageKind: String, CaseIterable, Identifiable {
    case confirmation, preparation, runningLate
    var id: Self { self }
    var title: LocalizedStringResource {
        switch self {
        case .confirmation: "Appointment Reminder"
        case .preparation: "Get Horses Ready"
        case .runningLate: "Running Late"
        }
    }
}

nonisolated enum AppointmentMessageRecipient: Hashable {
    case unselected, client(PersistentIdentifier), other
}

nonisolated struct AppointmentMessageOptions: Equatable {
    var kind = AppointmentMessageKind.confirmation
    var recipient = AppointmentMessageRecipient.unselected
    var horseIDs = Set<PersistentIdentifier>()
    var includesAddress = true
    var includesArrivalNotes = false
    var includesAppointmentNotes = false
    var arrivalDate = Date.distantPast
}

nonisolated struct AppointmentMessageSource: Equatable {
    struct Client: Equatable, Identifiable {
        let id: PersistentIdentifier
        let name: String
        let phone: String?
        let email: String?
        var displayName: String { [name, phone ?? email].compactMap { $0 }.joined(separator: " · ") }
    }
    struct Horse: Equatable, Identifiable {
        let id: PersistentIdentifier
        let name: String
        let clientID: PersistentIdentifier
    }
    let startDate: Date
    let barnName: String
    let address: String?
    let arrivalNotes: String?
    let appointmentNotes: String?
    let businessName: String?
    let clients: [Client]
    let horses: [Horse]
    var timeZoneIdentifier: String? = nil

    enum ReadError: Error { case unavailable }

    @MainActor
    static func read(id: PersistentIdentifier, in container: ModelContainer) throws -> Self {
        let context = ModelContext(container)
        guard let appointment = try context.existingModel(Appointment.self, for: id),
              appointment.visit?.completedAt == nil, let barn = appointment.barn,
              let barnName = TextNormalization.optional(barn.name),
              !appointment.appointmentHorses.isEmpty else { throw ReadError.unavailable }
        var clients: [PersistentIdentifier: Client] = [:]
        var horses: [Horse] = []
        for member in appointment.appointmentHorses {
            guard member.appointment === appointment, let horse = member.horse, let client = horse.client,
                  horse.appointmentHorses.contains(where: { $0 === member }),
                  let horseName = TextNormalization.optional(horse.name),
                  let clientName = TextNormalization.optional(client.name) else { throw ReadError.unavailable }
            clients[client.persistentModelID] = Client(id: client.persistentModelID, name: clientName,
                phone: client.phone.flatMap(TextNormalization.optional),
                email: client.email.flatMap(TextNormalization.optional))
            horses.append(Horse(id: horse.persistentModelID, name: horseName, clientID: client.persistentModelID))
        }
        guard Set(horses.map(\.id)).count == horses.count else { throw ReadError.unavailable }
        let profiles = try context.fetch(FetchDescriptor<BusinessProfile>())
        guard profiles.count <= 1 else { throw ReadError.unavailable }
        return Self(startDate: appointment.startDate, barnName: barnName,
            address: barn.address.flatMap(TextNormalization.optional),
            arrivalNotes: barn.contactNotes.flatMap(TextNormalization.optional),
            appointmentNotes: appointment.notes.flatMap(TextNormalization.optional),
            businessName: profiles.first.flatMap { TextNormalization.optional($0.name) },
            clients: clients.values.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }, horses: horses.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }, timeZoneIdentifier: appointment.timeZoneIdentifier)
    }
}

nonisolated struct AppointmentMessagePayload: Equatable {
    let body: String
    let phone: String?
    let email: String?
    let subject: String
    let htmlBody: String

    var emailURL: URL? {
        if let email, !EmailAddress.isValid(email) { return nil }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = email ?? ""
        components.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        // Some email apps decode a literal plus as a space in query values.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}

nonisolated struct AppointmentMessageDraftSnapshot: Equatable {
    let kind: AppointmentMessageKind
    let recipient: AppointmentMessageRecipient
    let client: AppointmentMessageSource.Client?
    let horses: [AppointmentMessageSource.Horse]
    let startDate: Date
    let barnName: String
    let address: String?
    let arrivalNotes: String?
    let appointmentNotes: String?
    let businessName: String?
    let arrivalDate: Date?
    let timeZoneIdentifier: String?

    init(source: AppointmentMessageSource, options: AppointmentMessageOptions) {
        timeZoneIdentifier = source.timeZoneIdentifier
        kind = options.kind
        recipient = options.recipient
        client = source.clients.first { options.recipient == .client($0.id) }
        horses = source.horses.filter { options.horseIDs.contains($0.id) }
        startDate = source.startDate
        barnName = source.barnName
        address = options.includesAddress ? source.address : nil
        arrivalNotes = options.includesArrivalNotes ? source.arrivalNotes : nil
        appointmentNotes = options.includesAppointmentNotes ? source.appointmentNotes : nil
        businessName = source.businessName
        arrivalDate = options.kind == .runningLate ? options.arrivalDate : nil
    }
}

nonisolated enum AppointmentMessageText {
    private static func dateLabel(locale: Locale) -> String { String(localized: "Date:", locale: locale) }
    private static func horsesLabel(locale: Locale) -> String { String(localized: "Horses:", locale: locale) }
    private static func arrivalLabel(locale: Locale) -> String { String(localized: "ETA:", locale: locale) }

    static func date(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .complete, time: .shortened, locale: locale,
            calendar: calendar, timeZone: calendar.timeZone).timeZone(.specificName(.short)))
    }

    private static func messageDate(_ date: Date, includesDate: Bool = true, calendar: Calendar, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: includesDate ? .abbreviated : .omitted, time: .shortened,
            locale: locale, calendar: calendar, timeZone: calendar.timeZone).timeZone(.specificName(.short)))
    }

    static func build(source: AppointmentMessageSource, options: AppointmentMessageOptions,
                      calendar: Calendar, locale: Locale) -> String {
        var calendar = calendar
        if let identifier = source.timeZoneIdentifier, let zone = TimeZone(identifier: identifier) { calendar.timeZone = zone }
        let client = source.clients.first { options.recipient == .client($0.id) }
        let greeting = client.map { String(localized: "Hi \($0.name),", locale: locale) }
            ?? String(localized: "Hi,", locale: locale)
        let start = messageDate(source.startDate, calendar: calendar, locale: locale)
        let names = source.horses.filter { options.horseIDs.contains($0.id) }.map(\.name)
            .formatted(.list(type: .and).locale(locale))
        let introduction: String
        switch options.kind {
        case .confirmation:
            introduction = String(localized: "Confirming our appointment at \(source.barnName) on \(start) for \(names).", locale: locale)
        case .preparation:
            introduction = String(localized: "I’ll be at \(source.barnName) on \(start). Please have \(names) ready.", locale: locale)
        case .runningLate:
            let arrival = messageDate(options.arrivalDate,
                includesDate: !calendar.isDate(source.startDate, inSameDayAs: options.arrivalDate), calendar: calendar, locale: locale)
            introduction = String(localized: "Running late for our appointment at \(source.barnName) on \(start) for \(names). ETA: \(arrival).", locale: locale)
        }
        var paragraphs = ["\(greeting) \(introduction)"]
        if options.includesAddress, let address = source.address {
            paragraphs.append(String(localized: "Address: \(address)", locale: locale))
        }
        if options.includesArrivalNotes, let notes = source.arrivalNotes {
            paragraphs.append(String(localized: "Arrival notes:\n\(notes)", locale: locale))
        }
        if options.includesAppointmentNotes, let notes = source.appointmentNotes {
            paragraphs.append(String(localized: "Appointment notes:\n\(notes)", locale: locale))
        }
        paragraphs.append(source.businessName.map { String(localized: "Thanks, \($0)", locale: locale) }
            ?? String(localized: "Thank you.", locale: locale))
        return paragraphs.joined(separator: "\n")
    }

    static func subject(kind: AppointmentMessageKind, startDate: Date, calendar: Calendar, locale: Locale) -> String {
        let date = startDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted,
            locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        switch kind {
        case .confirmation: return String(localized: "Appointment confirmation — \(date)", locale: locale)
        case .preparation: return String(localized: "Appointment preparation — \(date)", locale: locale)
        case .runningLate: return String(localized: "Running late — \(date)", locale: locale)
        }
    }

    @MainActor
    static func emailHTML(body: String, locale: Locale) -> String {
        emailHTML(body: AttributedString(body), locale: locale)
    }

    @MainActor
    static func emailHTML(body: AttributedString, locale: Locale) -> String {
        let prefixes = [dateLabel(locale: locale), horsesLabel(locale: locale), arrivalLabel(locale: locale)]
        let lines = body.characters.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let styled = body[line.startIndex..<line.endIndex]
            let html = styled.runs.map { run in
                emailHTML(run: run, text: String(styled[run.range].characters))
            }.joined()
            let isField = prefixes.contains { line.starts(with: $0 + " ") }
            return isField ? "<strong>\(html)</strong>" : html
        }
        // Format the edited text itself; never reinsert facts the farrier removed.
        return "<html><head><meta charset=\"utf-8\"></head><body><div dir=\"auto\" style=\"font-family:-apple-system,sans-serif;font-size:17px;white-space:pre-wrap;overflow-wrap:anywhere\">\(lines.joined(separator: "\n"))</div></body></html>"
    }

    @MainActor
    private static func emailHTML(run: AttributedString.Runs.Run, text: String) -> String {
        var html = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
        if #available(iOS 26, *) {
            let font = run.swiftUI.font?.resolve(in: EnvironmentValues().fontResolutionContext)
            if run.swiftUI.underlineStyle != nil { html = "<u>\(html)</u>" }
            if font?.isItalic == true { html = "<em>\(html)</em>" }
            if font?.isBold == true { html = "<strong>\(html)</strong>" }
        }
        return html
    }
}

@available(iOS 26, *)
enum AppointmentMessageListStyle: Equatable {
    case bullets, numbers

    func apply(to draft: inout AttributedString, selection: inout AttributedTextSelection) {
        let ranges: [Range<AttributedString.Index>]
        switch selection.indices(in: draft) {
        case .insertionPoint(let point): ranges = [point..<point]
        case .ranges(let selected): ranges = Array(selected.ranges)
        }

        let characters = draft.characters
        let lineOffsets = Set(ranges.flatMap { range in
            let previousNewline = characters[..<range.lowerBound].lastIndex(where: \.isNewline)
            let first = previousNewline.map { characters.index(after: $0) } ?? characters.startIndex
            let next = characters[range].indices.compactMap { index -> AttributedString.Index? in
                let next = characters.index(after: index)
                return characters[index].isNewline && next < range.upperBound ? next : nil
            }
            return ([first] + next).map { characters.distance(from: characters.startIndex, to: $0) }
        }).sorted()
        let caretAtLineStart = ranges.first.flatMap { range -> Int? in
            guard range.isEmpty, let start = lineOffsets.first,
                  characters.distance(from: characters.startIndex, to: range.lowerBound) == start else { return nil }
            return start
        }

        draft.transform(updating: &selection) { draft in
            for (number, offset) in lineOffsets.enumerated().reversed() {
                let start = draft.characters.index(draft.startIndex, offsetBy: offset)
                let existing = String(draft.characters[start...].prefix(12))
                let oldMarker = existing.range(of: #"^(?:• |[0-9]+\. )"#, options: .regularExpression)
                    .map { existing[$0].count } ?? 0
                let end = draft.characters.index(start, offsetBy: oldMarker)
                let marker = self == .bullets ? "• " : "\(number + 1). "
                draft.replaceSubrange(start..<end, with: AttributedString(marker))
            }
        }
        if let caretAtLineStart {
            let markerLength = self == .bullets ? 2 : 3
            selection = AttributedTextSelection(insertionPoint:
                draft.characters.index(draft.startIndex, offsetBy: caretAtLineStart + markerLength))
        }
    }
}

@MainActor
@Observable
final class AppointmentMessageModel {
    let appointmentID: PersistentIdentifier
    private(set) var source: AppointmentMessageSource?
    private(set) var isLoading = true
    private(set) var needsReload = false
    var options = AppointmentMessageOptions()
    var formattedBody = AttributedString()
    var body: String {
        get { String(formattedBody.characters) }
        set { formattedBody = AttributedString(newValue) }
    }
    var alert: FeatureAlert?
    private var initializedArrival = false
    private var initializedRecipient = false
    private var generatedSource: AppointmentMessageSource?
    private var generatedOptions: AppointmentMessageOptions?
    private var generatedBody = ""
    private var generatedEmailSubject = ""
    private var generatedLocale = Locale.current

    init(appointmentID: PersistentIdentifier) { self.appointmentID = appointmentID }

    var availableHorses: [AppointmentMessageSource.Horse] {
        guard let source else { return [] }
        switch options.recipient {
        case .unselected: return []
        case .other: return source.horses
        case .client(let id): return source.horses.filter { $0.clientID == id }
        }
    }
    var selectedClient: AppointmentMessageSource.Client? {
        source?.clients.first { options.recipient == .client($0.id) }
    }
    var canGenerate: Bool {
        source != nil && !needsReload && options.recipient != .unselected && !options.horseIDs.isEmpty
            && options.horseIDs.isSubset(of: Set(availableHorses.map(\.id)))
    }
    var hasDraft: Bool { generatedSource != nil }
    var hasManualEdits: Bool { formattedBody != AttributedString(generatedBody) }
    var preview: AppointmentMessageDraftSnapshot? {
        guard let generatedSource, let generatedOptions else { return nil }
        return AppointmentMessageDraftSnapshot(source: generatedSource, options: generatedOptions)
    }
    var needsDraftUpdate: Bool {
        hasDraft && (needsReload || !canGenerate || preview != currentSnapshot)
    }
    var canShare: Bool {
        canGenerate && hasDraft && !needsDraftUpdate
            && TextNormalization.optional(body) != nil
    }
    private var currentSnapshot: AppointmentMessageDraftSnapshot? {
        source.map { AppointmentMessageDraftSnapshot(source: $0, options: options) }
    }

    func load(in context: ModelContext, now: Date, calendar: Calendar = .current, locale: Locale = .current) {
        isLoading = true
        do {
            let latest = try AppointmentMessageSource.read(id: appointmentID, in: context.container)
            source = latest
            needsReload = false
            if !initializedRecipient {
                if latest.clients.count == 1, let client = latest.clients.first {
                    selectRecipient(.client(client.id))
                }
                initializedRecipient = true
            }
            if !initializedArrival {
                options.arrivalDate = max(latest.startDate, now).addingTimeInterval(15 * 60)
                initializedArrival = true
            }
            if case .client(let id) = options.recipient, !latest.clients.contains(where: { $0.id == id }) {
                selectRecipient(.unselected)
            }
            options.horseIDs.formIntersection(Set(availableHorses.map(\.id)))
        } catch {
            source = nil
            needsReload = true
        }
        isLoading = false
        refreshDraftIfUnedited(now: now, calendar: calendar, locale: locale)
    }

    func refreshDraftIfUnedited(now: Date, calendar: Calendar, locale: Locale) {
        guard !hasManualEdits, canGenerate, arrivalGuidance(now: now) == nil else { return }
        generateDraft(now: now, calendar: calendar, locale: locale)
    }

    func selectRecipient(_ recipient: AppointmentMessageRecipient) {
        guard options.recipient != recipient else { return }
        options.recipient = recipient
        options.includesArrivalNotes = false
        options.includesAppointmentNotes = false
        options.horseIDs = recipient == .other ? [] : Set(availableHorses.map(\.id))
    }

    func selectHorse(_ id: PersistentIdentifier, selected: Bool) {
        guard availableHorses.contains(where: { $0.id == id }) else { return }
        if selected { options.horseIDs.insert(id) }
        else { options.horseIDs.remove(id) }
    }

    func selectArrival(minutesFromNow: Int, now: Date) {
        guard [15, 30, 60].contains(minutesFromNow) else { return }
        options.arrivalDate = now.addingTimeInterval(TimeInterval(minutesFromNow * 60))
    }

    func arrivalGuidance(now: Date) -> LocalizedStringResource? {
        guard options.kind == .runningLate, let source else { return nil }
        if options.arrivalDate <= now { return "Choose an arrival time later than now." }
        if options.arrivalDate <= source.startDate { return "Choose an arrival time later than the scheduled start." }
        return nil
    }

    @discardableResult
    func generateDraft(now: Date, calendar: Calendar, locale: Locale, replacingEdits: Bool = false) -> Bool {
        guard canGenerate, let source else { return false }
        guard !hasManualEdits || replacingEdits else { return false }
        guard validateArrival(now: now) else { return false }
        body = AppointmentMessageText.build(source: source, options: options, calendar: calendar, locale: locale)
        generatedBody = body
        var messageCalendar = calendar
        if let identifier = source.timeZoneIdentifier, let zone = TimeZone(identifier: identifier) { messageCalendar.timeZone = zone }
        generatedEmailSubject = AppointmentMessageText.subject(kind: options.kind, startDate: source.startDate,
            calendar: messageCalendar, locale: locale)
        generatedLocale = locale
        generatedSource = source
        generatedOptions = options
        alert = nil
        return true
    }

    func checkForChanges(in context: ModelContext) {
        guard source != nil else { return }
        do { _ = acceptRefresh(try AppointmentMessageSource.read(id: appointmentID, in: context.container)) }
        catch { needsReload = true }
    }

    func prepareShare(in context: ModelContext, now: Date) -> AppointmentMessagePayload? {
        do {
            let latest = try AppointmentMessageSource.read(id: appointmentID, in: context.container)
            guard acceptRefresh(latest) else {
                throw AppointmentMessageSource.ReadError.unavailable
            }
        } catch {
            needsReload = true
            alert = FeatureAlert(title: "Appointment Changed",
                message: "The appointment or its client details have changed. Your text is still here. Reload the appointment and update the draft before sharing.")
            return nil
        }
        guard canShare else {
            alert = FeatureAlert(title: "Update the Draft",
                message: "Create or update the draft using your current choices before sharing. The message must contain text.")
            return nil
        }
        guard validateArrival(now: now) else { return nil }
        return AppointmentMessagePayload(body: body, phone: selectedClient?.phone, email: selectedClient?.email,
            subject: generatedEmailSubject, htmlBody: AppointmentMessageText.emailHTML(body: formattedBody, locale: generatedLocale))
    }

    private func acceptRefresh(_ latest: AppointmentMessageSource) -> Bool {
        guard source != nil,
              AppointmentMessageDraftSnapshot(source: latest, options: options) == currentSnapshot else {
            needsReload = true
            return false
        }
        // Refresh excluded details without invalidating the reviewed text.
        source = latest
        needsReload = false
        return true
    }

    private func validateArrival(now: Date) -> Bool {
        if let guidance = arrivalGuidance(now: now) {
            alert = FeatureAlert(title: "Review Arrival Time",
                message: guidance)
            return false
        }
        return true
    }
}
