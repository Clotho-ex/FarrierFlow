import Foundation
import Observation
import SwiftData

nonisolated enum VisitSummaryError: Error, Equatable {
    case unavailable, invalidSelection, changed, photographUnavailable, renderingFailed
}

nonisolated enum VisitSummaryRecipient: Hashable {
    case unselected, client(PersistentIdentifier), other
}

nonisolated struct VisitSummarySelection: Hashable {
    var recipient = VisitSummaryRecipient.unselected
    var visitHorseIDs = Set<PersistentIdentifier>()
    var noteIDs = Set<PersistentIdentifier>()
    var clientNotes: [PersistentIdentifier: String] = [:]
    var photographIDs = Set<UUID>()
    var includesNextAppointment = true
}

nonisolated struct ClientVisitSummarySource: Hashable {
    struct Client: Hashable, Identifiable {
        let id: PersistentIdentifier
        let name: String
        let contact: String?
        var displayName: String { [name, contact].compactMap { $0 }.joined(separator: " · ") }
    }
    struct Booking: Hashable {
        let id: PersistentIdentifier
        let startDate: Date
        let location: String
        var timeZoneIdentifier: String? = nil
    }
    struct Photo: Hashable, Identifiable {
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
    }
    let visitID: PersistentIdentifier
    let startedAt: Date
    let completedAt: Date
    let location: String
    let businessName: String?
    let clients: [Client]
    let horses: [Horse]

    @MainActor
    static func read(visitID: PersistentIdentifier, in container: ModelContainer,
                     library: PhotographLibrary, now: Date, locale: Locale) throws -> Self {
        let context = ModelContext(container)
        let detail = try VisitDetailModel.loadDetail(visitID: visitID, in: context, locale: locale)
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
            clients[client.persistentModelID] = Client(id: client.persistentModelID, name: name,
                contact: client.phone.flatMap(TextNormalization.optional) ?? client.email.flatMap(TextNormalization.optional))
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
                             isAvailable: $0.availability == .available) }, nextAppointment: next)
        }
        guard Set(horses.map(\.horseID)).count == horses.count else { throw VisitSummaryError.unavailable }
        let profiles = try context.fetch(FetchDescriptor<BusinessProfile>())
        guard profiles.count <= 1 else { throw VisitSummaryError.unavailable }
        return Self(visitID: visitID, startedAt: detail.startedAt, completedAt: completedAt,
                    location: detail.serviceLocationNameSnapshot,
                    businessName: profiles.first.flatMap { TextNormalization.optional($0.name) },
                    clients: clients.values.sorted {
                        let order = $0.name.localizedStandardCompare($1.name)
                        return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
                    }, horses: horses)
    }
}

nonisolated struct VisitSummaryRequest: Hashable {
    let source: ClientVisitSummarySource
    let selection: VisitSummarySelection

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
        selection.clientNotes[horse.id] ?? horse.workNotes ?? ""
    }

    private func reviewedSource() throws -> VisitSummaryReviewedSource {
        let client = source.clients.first { selection.recipient == .client($0.id) }
        return VisitSummaryReviewedSource(visitID: source.visitID, startedAt: source.startedAt,
            location: source.location, businessName: source.businessName, clientName: client?.name,
            horses: try selectedHorses().map { horse in
                .init(id: horse.id, horseID: horse.horseID, clientID: horse.clientID, name: horse.name,
                    wasServiced: horse.wasServiced, services: horse.services,
                    // A corrected saved note needs approval again, including for an edited client copy.
                    approvedNoteSource: selection.noteIDs.contains(horse.id) ? horse.workNotes : nil,
                    photographs: horse.photographs.filter { selection.photographIDs.contains($0.id) },
                    nextAppointment: selection.includesNextAppointment ? horse.nextAppointment : nil)
            })
    }

    @MainActor
    func checkCurrent(in container: ModelContainer, library: PhotographLibrary, now: Date, locale: Locale) throws {
        let latest = try ClientVisitSummarySource.read(visitID: source.visitID, in: container,
                                                      library: library, now: now, locale: locale)
        let refreshed = VisitSummaryRequest(source: latest, selection: selection)
        guard try reviewedSource() == refreshed.reviewedSource() else {
            throw VisitSummaryError.changed
        }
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

nonisolated struct VisitSummaryNoteEdit: Identifiable {
    let id: UUID
    let horseName: String
    let text: String
}

@MainActor @Observable
final class ClientVisitSummaryModel {
    let visitID: PersistentIdentifier
    private(set) var source: ClientVisitSummarySource?
    var selection = VisitSummarySelection()
    private(set) var isLoading = true
    private struct NoteOrigin {
        let id = UUID()
        let horseID: PersistentIdentifier
        let clientID: PersistentIdentifier
        var horseName: String
        var sourceNotes: String?
        var initialText: String
    }
    private var noteOrigins: [PersistentIdentifier: NoteOrigin] = [:]
    private var recoveredEdits: [VisitSummaryNoteEdit] = []

    init(visitID: PersistentIdentifier) { self.visitID = visitID }

    var availableHorses: [ClientVisitSummarySource.Horse] {
        switch selection.recipient {
        case .unselected: []
        case .other: source?.horses ?? []
        case .client(let id): source?.horses.filter { $0.clientID == id } ?? []
        }
    }
    var request: VisitSummaryRequest? {
        guard let source else { return nil }
        let request = VisitSummaryRequest(source: source, selection: selection)
        do { _ = try request.selectedHorses(); return request } catch { return nil }
    }

    var hasManualNoteEdits: Bool {
        !recoveredEdits.isEmpty || selection.clientNotes.contains { id, text in
            text != (noteOrigins[id]?.initialText ?? "")
        }
    }

    var retainedEdits: [VisitSummaryNoteEdit] {
        recoveredEdits + selection.clientNotes.sorted { $0.key < $1.key }.compactMap { id, text in
            guard let origin = noteOrigins[id], text != origin.initialText,
                  source == nil || !selection.visitHorseIDs.contains(id) else { return nil }
            return VisitSummaryNoteEdit(id: origin.id, horseName: origin.horseName, text: text)
        }
    }

    func noteText(for horse: ClientVisitSummarySource.Horse) -> String {
        selection.clientNotes[horse.id] ?? horse.workNotes ?? ""
    }

    func editNote(_ text: String, for horseID: PersistentIdentifier) {
        guard availableHorses.contains(where: { $0.id == horseID }), selection.visitHorseIDs.contains(horseID) else { return }
        selection.clientNotes[horseID] = text
    }

    func includePhoto(_ photoID: UUID, for horseID: PersistentIdentifier, included: Bool) {
        guard selection.visitHorseIDs.contains(horseID),
              let horse = availableHorses.first(where: { $0.id == horseID }),
              let photo = horse.photographs.first(where: { $0.id == photoID }) else { return }
        if included, photo.isAvailable { selection.photographIDs.insert(photoID) }
        else { selection.photographIDs.remove(photoID) }
    }

    func load(in container: ModelContainer, library: PhotographLibrary, now: Date, locale: Locale) {
        isLoading = true
        defer { isLoading = false }
        do {
            let latest = try ClientVisitSummarySource.read(visitID: visitID, in: container, library: library, now: now, locale: locale)
            for id in Array(noteOrigins.keys) {
                guard var origin = noteOrigins[id] else { continue }
                guard let horse = latest.horses.first(where: { $0.id == id }),
                      horse.horseID == origin.horseID, horse.clientID == origin.clientID else {
                    if let text = selection.clientNotes[id], text != origin.initialText {
                        recoveredEdits.append(VisitSummaryNoteEdit(id: origin.id, horseName: origin.horseName, text: text))
                    }
                    selection.clientNotes.removeValue(forKey: id)
                    noteOrigins.removeValue(forKey: id)
                    selection.visitHorseIDs.remove(id)
                    selection.noteIDs.remove(id)
                    continue
                }
                if origin.sourceNotes != horse.workNotes {
                    selection.noteIDs.remove(id)
                    if selection.clientNotes[id] == origin.initialText {
                        selection.clientNotes[id] = horse.workNotes ?? ""
                        origin.initialText = horse.workNotes ?? ""
                    }
                    origin.sourceNotes = horse.workNotes
                }
                origin.horseName = horse.name
                noteOrigins[id] = origin
            }
            let unchanged = latest.horses.flatMap { horse in
                let previous = source?.horses.first { $0.id == horse.id && $0.horseID == horse.horseID && $0.clientID == horse.clientID }
                return horse.photographs.filter { $0.isAvailable && previous?.photographs.contains($0) == true }
            }
            selection.photographIDs.formIntersection(Set(unchanged.map(\.id)))
            self.source = latest
            if case .client(let id) = selection.recipient, !latest.clients.contains(where: { $0.id == id }) {
                selection.recipient = .unselected
            }
            selection.visitHorseIDs.formIntersection(Set(availableHorses.map(\.id)))
            selection.noteIDs.formIntersection(selection.visitHorseIDs)
            selection.photographIDs.formIntersection(Set(availableHorses.filter {
                selection.visitHorseIDs.contains($0.id)
            }.flatMap(\.photographs).map(\.id)))
            seedNotes()
        } catch {
            source = nil
        }
    }

    func selectRecipient(_ recipient: VisitSummaryRecipient) {
        guard selection.recipient != recipient else { return }
        selection.recipient = recipient
        selection.noteIDs = []
        selection.photographIDs = []
        selection.clientNotes = [:]
        noteOrigins = [:]
        recoveredEdits = []
        selection.visitHorseIDs = recipient == .other ? [] : Set(availableHorses.map(\.id))
        seedNotes()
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

    private func seedNotes() {
        for horse in availableHorses where noteOrigins[horse.id] == nil {
            let text = horse.workNotes ?? ""
            noteOrigins[horse.id] = NoteOrigin(horseID: horse.horseID, clientID: horse.clientID,
                horseName: horse.name, sourceNotes: horse.workNotes, initialText: text)
            selection.clientNotes[horse.id] = text
        }
    }
}
