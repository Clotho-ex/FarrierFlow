import CryptoKit
import Foundation
import Observation
import SwiftData

nonisolated enum VisitSummaryError: Error, Equatable {
    case unavailable, invalidSelection, changed, billingChanged, photographUnavailable, renderingFailed
}

nonisolated enum VisitSummaryRecipient: Hashable {
    case unselected, client(PersistentIdentifier), other
}

nonisolated struct VisitSummarySelection: Hashable {
    var recipient = VisitSummaryRecipient.unselected
    var visitHorseIDs = Set<PersistentIdentifier>()
    var noteIDs = Set<PersistentIdentifier>()
    var photographIDs = Set<UUID>()
    var includesNextAppointment = true
    var billingInvoiceID: PersistentIdentifier?
}

nonisolated struct ClientVisitSummarySource: Hashable {
    struct Client: Hashable, Identifiable {
        let id: PersistentIdentifier
        let name: String
        let contact: String?
        let alternateContact: String?
        var displayName: String { [name, contact].compactMap { $0 }.joined(separator: " · ") }
    }
    struct Booking: Hashable {
        let id: PersistentIdentifier
        let startDate: Date
        let location: String
        var timeZoneIdentifier: String? = nil
    }
    struct Billing: Hashable, Codable {
        enum Payment: Hashable, Codable {
            case due(minorUnits: Int64, currencyCode: String)
            case paid
        }
        let invoiceID: PersistentIdentifier
        let invoiceNumber: String
        let payment: Payment
        let coversMultipleVisits: Bool

        func formattedAmountDue(locale: Locale) -> String? {
            guard case .due(let minorUnits, let currencyCode) = payment,
                  let amount = MoneyFormatter.currency(minorUnits: minorUnits, currencyCode: currencyCode,
                    locale: locale, showsZeroAsComplimentary: false) else { return nil }
            return String(localized: "\(amount) \(currencyCode)", locale: locale)
        }
    }
    struct Photo: Hashable, Identifiable, Codable {
        let id: UUID
        let createdAt: Date
        let pixelWidth: Int
        let pixelHeight: Int
        let byteCount: Int64
        let isAvailable: Bool

        var item: PhotographItem {
            PhotographItem(id: id, createdAt: createdAt, pixelWidth: pixelWidth,
                           pixelHeight: pixelHeight, byteCount: byteCount,
                           availability: isAvailable ? .available : .unavailable)
        }
    }
    struct Horse: Hashable, Identifiable {
        let id: PersistentIdentifier
        let horseID: PersistentIdentifier
        let clientID: PersistentIdentifier
        let name: String
        let wasServiced: Bool
        let services: [String]
        let workNotes: String?
        let photographs: [Photo]
        let nextAppointment: Booking?
        var workNoteFormatting: Data? = nil
    }
    let visitID: PersistentIdentifier
    let startedAt: Date
    let completedAt: Date
    let location: String
    let businessName: String?
    let clients: [Client]
    let horses: [Horse]
    var billingByClient: [PersistentIdentifier: Billing] = [:]

    func recipientLabel(for client: Client, locale: Locale) -> String {
        guard let context = recipientContext(for: client.id, locale: locale) else { return client.displayName }
        return String(localized: "\(client.displayName) · \(context)", locale: locale)
    }

    func recipientIsAmbiguous(_ recipient: VisitSummaryRecipient, locale: Locale) -> Bool {
        guard case .client(let id) = recipient, let client = clients.first(where: { $0.id == id }) else { return false }
        let label = recipientLabel(for: client, locale: locale)
        return clients.contains { other in
            other.id != id && sameLabel(recipientLabel(for: other, locale: locale), label, locale: locale)
        }
    }

    func recipientContext(for clientID: PersistentIdentifier, locale: Locale) -> String? {
        guard let client = clients.first(where: { $0.id == clientID }) else { return nil }
        let matches = clients.filter { $0.id != clientID && sameLabel($0.displayName, client.displayName, locale: locale) }
        guard !matches.isEmpty else { return nil }

        let names = horseNames(for: clientID, locale: locale)
        if matches.contains(where: { sameLabel(horseNames(for: $0.id, locale: locale), names, locale: locale) }),
           let contact = client.alternateContact {
            return String(localized: "\(names) · \(contact)", locale: locale)
        }
        return names
    }

    private func horseNames(for clientID: PersistentIdentifier, locale: Locale) -> String {
        horses(for: .client(clientID)).map(\.name).sorted {
            $0.compare($1, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == .orderedAscending
        }
        .formatted(.list(type: .and).locale(locale))
    }

    private func sameLabel(_ left: String, _ right: String, locale: Locale) -> Bool {
        left.compare(right, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale) == .orderedSame
    }

    func billing(for recipient: VisitSummaryRecipient) -> Billing? {
        guard case .client(let id) = recipient else { return nil }
        return billingByClient[id]
    }

    func horses(for recipient: VisitSummaryRecipient) -> [Horse] {
        switch recipient {
        case .unselected: []
        case .other: horses
        case .client(let id): horses.filter { $0.clientID == id }
        }
    }

    @MainActor
    static func read(visitID: PersistentIdentifier, in container: ModelContainer,
                     library: PhotographLibrary, now: Date, locale: Locale, includesBilling: Bool = true) throws -> Self {
        let context = ModelContext(container)
        let detail = try VisitDetailModel.loadDetail(visitID: visitID, in: context, locale: locale, includesInvoices: false)
        guard let completedAt = detail.completedAt,
              let visit = try context.existingModel(Visit.self, for: visitID) else {
            throw VisitSummaryError.unavailable
        }
        let future = try context.fetch(FetchDescriptor<Appointment>(
            predicate: #Predicate { $0.startDate > now }, sortBy: [SortDescriptor(\.startDate)]
        )).filter { $0.visit?.completedAt == nil }.sorted {
            $0.startDate == $1.startDate ? $0.persistentModelID < $1.persistentModelID : $0.startDate < $1.startDate
        }
        var clients: [PersistentIdentifier: Client] = [:]
        let horses = try detail.horses.map { result in
            guard let member = visit.visitHorses.first(where: { $0.persistentModelID == result.id }),
                  member.visit === visit, let horse = member.horse, let client = horse.client,
                  let name = TextNormalization.optional(client.name) else { throw VisitSummaryError.unavailable }
            let phone = client.phone.flatMap(TextNormalization.optional)
            let email = client.email.flatMap(TextNormalization.optional)
            clients[client.persistentModelID] = Client(id: client.persistentModelID, name: name,
                contact: phone ?? email, alternateContact: phone == nil ? nil : email)
            let items = try library.items(for: result.id)
            guard Set(items.map(\.id)) == Set(member.photographs.map(\.id)),
                  member.photographs.allSatisfy({ $0.visitHorse === member }) else {
                throw VisitSummaryError.unavailable
            }
            let booking = future.first { appointment in
                appointment.appointmentHorses.contains { $0.appointment === appointment && $0.horse?.persistentModelID == result.horseID }
            }
            let next: Booking?
            if let booking {
                guard let barn = booking.barn, let location = TextNormalization.optional(barn.name) else {
                    throw VisitSummaryError.unavailable
                }
                next = Booking(id: booking.persistentModelID, startDate: booking.startDate, location: location, timeZoneIdentifier: booking.timeZoneIdentifier)
            } else { next = nil }
            return Horse(id: result.id, horseID: result.horseID, clientID: client.persistentModelID,
                         name: result.horseName, wasServiced: result.outcome == .serviced,
                         services: result.workItems.map(\.serviceNameSnapshot), workNotes: result.workNotes,
                         photographs: items.map { Photo(id: $0.id, createdAt: $0.createdAt,
                             pixelWidth: $0.pixelWidth, pixelHeight: $0.pixelHeight, byteCount: $0.byteCount,
                             isAvailable: $0.availability == .available) }, nextAppointment: next,
                         workNoteFormatting: result.workNoteFormatting)
        }
        guard Set(horses.map(\.horseID)).count == horses.count else { throw VisitSummaryError.unavailable }
        let profiles = try context.fetch(FetchDescriptor<BusinessProfile>())
        guard profiles.count <= 1 else { throw VisitSummaryError.unavailable }
        let billing = includesBilling
            ? availableBilling(for: visit, clientIDs: Set(clients.keys), locale: locale)
            : [:]
        return Self(visitID: visitID, startedAt: detail.startedAt, completedAt: completedAt,
                    location: detail.serviceLocationNameSnapshot,
                    businessName: profiles.first.flatMap { TextNormalization.optional($0.name) },
                    clients: clients.values.sorted {
                        let order = $0.name.localizedStandardCompare($1.name)
                        return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
                    }, horses: horses,
                    billingByClient: billing)
    }

    @MainActor
    private static func availableBilling(for visit: Visit, clientIDs: Set<PersistentIdentifier>, locale: Locale)
        -> [PersistentIdentifier: Billing] {
        var invoicesByClient: [PersistentIdentifier: [PersistentIdentifier: Invoice]] = [:]
        for link in visit.invoiceVisits {
            guard link.sourceVisit === visit, let invoice = link.invoice else {
                continue
            }
            guard let clientID = invoice.client?.persistentModelID, clientIDs.contains(clientID) else { continue }
            invoicesByClient[clientID, default: [:]][invoice.persistentModelID] = invoice
        }

        return invoicesByClient.compactMapValues { invoices in
            // An ambiguous or invalid invoice has no safe balance to share.
            guard invoices.count == 1, let invoice = invoices.values.first,
                  invoice.invoiceVisits.contains(where: { $0.sourceVisit === visit }),
                  invoice.invoiceVisits.allSatisfy({ group in
                      group.invoice === invoice && !group.lineItems.isEmpty &&
                      group.lineItems.allSatisfy { $0.invoiceVisit === group }
                  }),
                  let summary = try? InvoiceProjection.summary(from: invoice, locale: locale),
                  case .available(let balance) = summary.total else { return nil }
            return Billing(invoiceID: summary.id, invoiceNumber: summary.number,
                payment: summary.status == .paid ? .paid : .due(minorUnits: balance, currencyCode: summary.currencyCode),
                coversMultipleVisits: invoice.invoiceVisits.contains { $0.sourceVisit !== visit })
        }
    }
}

nonisolated struct VisitSummaryRequest: Hashable {
    let source: ClientVisitSummarySource
    let selection: VisitSummarySelection

    var billing: ClientVisitSummarySource.Billing? {
        guard let candidate = source.billing(for: selection.recipient),
              candidate.invoiceID == selection.billingInvoiceID else { return nil }
        return candidate
    }

    var withoutBilling: Self {
        var careSource = source
        careSource.billingByClient = [:]
        var choices = selection
        choices.billingInvoiceID = nil
        return Self(source: careSource, selection: choices)
    }

    func selectedHorses() throws -> [ClientVisitSummarySource.Horse] {
        guard selection.recipient != .unselected, !selection.visitHorseIDs.isEmpty else {
            throw VisitSummaryError.invalidSelection
        }
        let permitted: [ClientVisitSummarySource.Horse]
        switch selection.recipient {
        case .client(let id):
            guard source.clients.contains(where: { $0.id == id }) else { throw VisitSummaryError.invalidSelection }
            permitted = source.horses.filter { $0.clientID == id }
        case .other: permitted = source.horses
        case .unselected: throw VisitSummaryError.invalidSelection
        }
        guard selection.visitHorseIDs.isSubset(of: Set(permitted.map(\.id))),
              selection.noteIDs.isSubset(of: selection.visitHorseIDs) else { throw VisitSummaryError.invalidSelection }
        let horses = permitted.filter { selection.visitHorseIDs.contains($0.id) }
        guard horses.filter({ selection.noteIDs.contains($0.id) }).allSatisfy({
            TextNormalization.optional(noteText(for: $0)) != nil
        }) else { throw VisitSummaryError.invalidSelection }
        let photos = horses.flatMap(\.photographs)
        guard selection.photographIDs.isSubset(of: Set(photos.map(\.id))) else { throw VisitSummaryError.invalidSelection }
        guard photos.filter({ selection.photographIDs.contains($0.id) }).allSatisfy(\.isAvailable) else {
            throw VisitSummaryError.photographUnavailable
        }
        return horses
    }

    func noteText(for horse: ClientVisitSummarySource.Horse) -> String {
        horse.workNotes ?? ""
    }

    private func reviewedSource() throws -> VisitSummaryReviewedSource {
        let client = source.clients.first { selection.recipient == .client($0.id) }
        return VisitSummaryReviewedSource(visitID: source.visitID, startedAt: source.startedAt,
            location: source.location, businessName: source.businessName, clientName: client?.name,
            horses: try selectedHorses().map { horse in
                .init(id: horse.id, horseID: horse.horseID, clientID: horse.clientID, name: horse.name,
                    wasServiced: horse.wasServiced, services: horse.services,
                    approvedNoteSource: selection.noteIDs.contains(horse.id) ? horse.workNotes : nil,
                    approvedNoteFormatting: selection.noteIDs.contains(horse.id) ? horse.workNoteFormatting : nil,
                    photographs: horse.photographs.filter { selection.photographIDs.contains($0.id) },
                    nextAppointment: selection.includesNextAppointment ? horse.nextAppointment : nil)
            })
    }

    @MainActor
    func checkCurrent(in container: ModelContainer, library: PhotographLibrary, now: Date, locale: Locale) throws {
        let latest = try ClientVisitSummarySource.read(visitID: source.visitID, in: container,
                                                      library: library, now: now, locale: locale, includesBilling: billing != nil)
        let refreshed = VisitSummaryRequest(source: latest, selection: selection)
        guard !latest.recipientIsAmbiguous(selection.recipient, locale: locale),
              try reviewedSource() == refreshed.reviewedSource() else {
            throw VisitSummaryError.changed
        }
        guard billing == refreshed.billing else { throw VisitSummaryError.billingChanged }
        _ = try selectedHorses()
    }
}

private nonisolated struct VisitSummaryReviewedSource: Equatable {
    struct Horse: Equatable {
        let id: PersistentIdentifier
        let horseID: PersistentIdentifier
        let clientID: PersistentIdentifier
        let name: String
        let wasServiced: Bool
        let services: [String]
        let approvedNoteSource: String?
        let approvedNoteFormatting: Data?
        let photographs: [ClientVisitSummarySource.Photo]
        let nextAppointment: ClientVisitSummarySource.Booking?
    }
    let visitID: PersistentIdentifier
    let startedAt: Date
    let location: String
    let businessName: String?
    let clientName: String?
    let horses: [Horse]
}

@MainActor @Observable
final class ClientVisitSummaryModel {
    let visitID: PersistentIdentifier
    private(set) var source: ClientVisitSummarySource?
    var selection = VisitSummarySelection()
    private var savedSelection = VisitSummarySelection()
    @ObservationIgnored private var recipientLocale = Locale.current
    private(set) var isLoading = true
    init(visitID: PersistentIdentifier) { self.visitID = visitID }

    var availableHorses: [ClientVisitSummarySource.Horse] {
        source?.horses(for: selection.recipient) ?? []
    }
    var hasUnsavedChanges: Bool { source != nil && selection != savedSelection }
    var availableBilling: ClientVisitSummarySource.Billing? { source?.billing(for: selection.recipient) }
    var includesBilling: Bool {
        guard let availableBilling else { return false }
        return selection.billingInvoiceID == availableBilling.invoiceID
    }

    func includeBilling(_ included: Bool) {
        selection.billingInvoiceID = included ? availableBilling?.invoiceID : nil
    }

    var request: VisitSummaryRequest? {
        guard let source, !source.recipientIsAmbiguous(selection.recipient, locale: recipientLocale) else { return nil }
        let request = VisitSummaryRequest(source: source, selection: selection)
        do { _ = try request.selectedHorses(); return request } catch { return nil }
    }

    func includePhoto(_ photoID: UUID, for horseID: PersistentIdentifier, included: Bool) {
        guard selection.visitHorseIDs.contains(horseID),
              let horse = availableHorses.first(where: { $0.id == horseID }),
              let photo = horse.photographs.first(where: { $0.id == photoID }) else { return }
        if included, photo.isAvailable { selection.photographIDs.insert(photoID) }
        else { selection.photographIDs.remove(photoID) }
    }

    func save(in preferences: UserDefaults) -> Bool {
        guard let source else { return false }
        do {
            let key = try SavedVisitSummary.key(for: visitID)
            let draft = SavedVisitSummary(selection: selection, source: source)
            preferences.set(try JSONEncoder().encode(draft), forKey: key)
            savedSelection = selection
            return true
        } catch {
            return false
        }
    }

    func load(in container: ModelContainer, library: PhotographLibrary, now: Date, locale: Locale,
              preferences: UserDefaults? = nil) {
        recipientLocale = locale
        isLoading = true
        defer { isLoading = false }
        do {
            let latest = try ClientVisitSummarySource.read(visitID: visitID, in: container, library: library, now: now, locale: locale)
            if let source {
                selection = SavedVisitSummary(selection: selection, source: source).matching(latest)
                savedSelection = SavedVisitSummary(selection: savedSelection, source: source).matching(latest)
            } else {
                let stored = preferences.flatMap { SavedVisitSummary.read(for: visitID, in: $0) }
                selection = (stored ?? SavedVisitSummary(selection: VisitSummarySelection(), source: nil)).matching(latest)
                savedSelection = selection
            }
            source = latest
        } catch {
            source = nil
            selection.billingInvoiceID = nil
            selection.noteIDs.removeAll()
            selection.photographIDs.removeAll()
        }
    }

    func selectRecipient(_ recipient: VisitSummaryRecipient) {
        guard selection.recipient != recipient,
              source?.recipientIsAmbiguous(recipient, locale: recipientLocale) != true else { return }
        selection.recipient = recipient
        selection.billingInvoiceID = nil
        selection.noteIDs = []
        selection.photographIDs = []
        selection.visitHorseIDs = recipient == .other ? [] : Set(availableHorses.map(\.id))
    }

    func selectHorse(_ horse: ClientVisitSummarySource.Horse, selected: Bool) {
        guard availableHorses.contains(where: { $0.id == horse.id }) else { return }
        if selected { selection.visitHorseIDs.insert(horse.id) }
        else {
            selection.visitHorseIDs.remove(horse.id)
            selection.noteIDs.remove(horse.id)
            selection.photographIDs.subtract(horse.photographs.map(\.id))
        }
    }
}

// Store the export choices locally. Approval fingerprints let a reopened summary
// reject replaced notes and changed billing without storing their contents again.
private struct SavedVisitSummary: Codable {
    enum Recipient: Codable {
        case unselected, client(String), other
    }

    struct HorseApproval: Codable {
        let horseKey: String
        let clientKey: String
        let noteDigest: Data?
        let noteFormattingDigest: Data?
        let photos: [ClientVisitSummarySource.Photo]
    }

    let recipient: Recipient
    let includesNextAppointment: Bool
    let horses: [String: HorseApproval]
    let billingDigest: Data?

    init(selection: VisitSummarySelection, source: ClientVisitSummarySource?) {
        switch selection.recipient {
        case .unselected: recipient = .unselected
        case .client(let id): recipient = (try? Self.recordKey(id)).map(Recipient.client) ?? .unselected
        case .other: recipient = .other
        }
        includesNextAppointment = selection.includesNextAppointment
        let selected = source?.horses(for: selection.recipient).filter { selection.visitHorseIDs.contains($0.id) } ?? []
        horses = Dictionary(uniqueKeysWithValues: selected.compactMap { horse in
            guard let key = try? Self.recordKey(horse.id), let horseKey = try? Self.recordKey(horse.horseID),
                  let clientKey = try? Self.recordKey(horse.clientID) else { return nil }
            return (key, HorseApproval(horseKey: horseKey, clientKey: clientKey,
                noteDigest: selection.noteIDs.contains(horse.id) ? Self.noteDigest(horse.workNotes) : nil,
                noteFormattingDigest: selection.noteIDs.contains(horse.id) ? Self.noteFormattingDigest(horse.workNoteFormatting) : nil,
                photos: horse.photographs.filter { selection.photographIDs.contains($0.id) }))
        })
        let billing = source?.billing(for: selection.recipient)
        billingDigest = selection.billingInvoiceID == billing?.invoiceID ? Self.digest(billing) : nil
    }

    func matching(_ source: ClientVisitSummarySource) -> VisitSummarySelection {
        var current = VisitSummarySelection(includesNextAppointment: includesNextAppointment)
        switch recipient {
        case .unselected: break
        case .client(let clientKey):
            if let client = source.clients.first(where: { (try? Self.recordKey($0.id)) == clientKey }) {
                current.recipient = .client(client.id)
            }
        case .other: current.recipient = .other
        }
        if current.recipient == .unselected, source.clients.count == 1, let client = source.clients.first {
            current.recipient = .client(client.id)
            current.visitHorseIDs = Set(source.horses(for: current.recipient).map(\.id))
            return current
        }
        for horse in source.horses(for: current.recipient) {
            guard let key = try? Self.recordKey(horse.id), let approval = horses[key],
                  approval.horseKey == (try? Self.recordKey(horse.horseID)),
                  approval.clientKey == (try? Self.recordKey(horse.clientID)) else { continue }
            current.visitHorseIDs.insert(horse.id)
            if let noteDigest = approval.noteDigest, noteDigest == Self.noteDigest(horse.workNotes),
               approval.noteFormattingDigest == Self.noteFormattingDigest(horse.workNoteFormatting) {
                current.noteIDs.insert(horse.id)
            }
            current.photographIDs.formUnion(horse.photographs.filter {
                $0.isAvailable && approval.photos.contains($0)
            }.map(\.id))
        }
        if let billing = source.billing(for: current.recipient), let billingDigest, billingDigest == Self.digest(billing) {
            current.billingInvoiceID = billing.invoiceID
        }
        return current
    }

    static func key(for visitID: PersistentIdentifier) throws -> String {
        "visitSummary.choices.v1.\(try recordKey(visitID))"
    }

    static func read(for visitID: PersistentIdentifier, in preferences: UserDefaults) -> Self? {
        guard let key = try? key(for: visitID), let data = preferences.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    private static func recordKey(_ id: PersistentIdentifier) throws -> String {
        // Decode never supplies the identifiers used by live SwiftData sets.
        // Resolve each saved key back to the current record before using it.
        try encodedDigest(id).base64EncodedString()
    }

    private static func noteDigest(_ note: String?) -> Data? {
        note.map { Data(SHA256.hash(data: Data($0.utf8))) }
    }

    private static func noteFormattingDigest(_ formatting: Data?) -> Data? {
        formatting.map { Data(SHA256.hash(data: $0)) }
    }

    private static func digest(_ billing: ClientVisitSummarySource.Billing?) -> Data? {
        guard let billing else { return nil }
        return try? encodedDigest(billing)
    }

    private static func encodedDigest(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return Data(SHA256.hash(data: try encoder.encode(value)))
    }
}
