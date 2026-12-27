import Foundation
import SwiftData

nonisolated enum VisitHorseChoiceText {
    static func key(_ value: String, locale: Locale) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }
}

nonisolated struct VisitHorseRecordingIdentity: Hashable {
    struct Detail: Hashable, Identifiable {
        enum Kind: Hashable {
            case client, plannedService, safetyNotes

            var title: LocalizedStringResource {
                switch self {
                case .client: "Client"
                case .plannedService: "Planned Service"
                case .safetyNotes: "Safety Notes"
                }
            }

            var emptyTitle: LocalizedStringResource {
                switch self {
                case .client: "No Client"
                case .plannedService: "No Planned Service"
                case .safetyNotes: "No Safety Notes"
                }
            }
        }

        let kind: Kind
        let value: String?
        var id: Kind { kind }

        func text(locale: Locale) -> String {
            var title = value == nil ? kind.emptyTitle : kind.title
            title.locale = locale
            let label = String(localized: title)
            guard let value else { return label }
            return String(localized: "\(label): \(value)", locale: locale)
        }
    }

    let horseID: PersistentIdentifier
    let name: String
    let clientID: PersistentIdentifier?
    let clientName: String?
    let plannedService: String?
    let safetyNotes: String?
    let details: [Detail]
    let isAmbiguous: Bool

    var stableDetails: [Detail] { details.filter { $0.kind != .plannedService } }

    @MainActor
    static func choices(for visit: Visit) -> [PersistentIdentifier: Self] {
        let facts = visit.visitHorses.compactMap { membership -> Facts? in
            guard let horse = membership.horse else { return nil }
            return Facts(
                id: membership.persistentModelID, horseID: horse.persistentModelID, name: horse.name,
                clientID: horse.client?.persistentModelID, clientName: horse.client?.name,
                plannedService: VisitSaveUseCase.plannedService(for: horse, in: visit)?.name,
                safetyNotes: horse.safetyNotes
            )
        }
        return choices(for: facts)
    }

    struct Facts {
        let id: PersistentIdentifier
        let horseID: PersistentIdentifier
        let name: String
        let clientID: PersistentIdentifier?
        let clientName: String?
        let plannedService: String?
        let safetyNotes: String?

        func value(for kind: Detail.Kind) -> String? {
            switch kind {
            case .client: clientName.flatMap(TextNormalization.optional)
            case .plannedService: plannedService.flatMap(TextNormalization.optional)
            case .safetyNotes: safetyNotes.flatMap(TextNormalization.optional)
            }
        }
    }

    static func choices(
        in draft: VisitDraft, contexts: [PersistentIdentifier: VisitHorseContext], locale: Locale = .current
    ) -> [PersistentIdentifier: Self] {
        choices(for: draft.horses.map { horse in
            let context = contexts[horse.id]
            return Facts(
                id: horse.id, horseID: horse.horseID, name: horse.horseName,
                clientID: context?.clientID, clientName: context?.clientName,
                plannedService: horse.plannedService?.name, safetyNotes: context?.safetyNotes
            )
        }, locale: locale)
    }

    static func choices(for records: [Facts], locale: Locale = .current) -> [PersistentIdentifier: Self] {
        let nameGroups = Dictionary(grouping: records) {
            VisitHorseChoiceText.key($0.name, locale: locale)
        }
        return records.reduce(into: [:]) { choices, horse in
            let nameKey = VisitHorseChoiceText.key(horse.name, locale: locale)
            let peers = nameGroups[nameKey, default: []].filter { $0.id != horse.id }
            var matches = peers
            var details: [Detail] = []
            for kind: Detail.Kind in [.client, .safetyNotes] where !matches.isEmpty {
                guard let value = horse.value(for: kind), let key = stableKey(value, kind: kind, locale: locale)
                else { continue }
                let remaining = matches.filter { candidate in
                    candidate.value(for: kind).flatMap { stableKey($0, kind: kind, locale: locale) } == key
                }
                if remaining.count < matches.count {
                    details.append(Detail(kind: kind, value: value))
                    matches = remaining
                }
            }
            let planned = horse.value(for: .plannedService)
            let planKey = VisitHorseChoiceText.key(planned ?? "", locale: locale)
            if peers.contains(where: {
                VisitHorseChoiceText.key($0.value(for: .plannedService) ?? "", locale: locale) != planKey
            }) {
                details.append(Detail(kind: .plannedService, value: planned))
            }
            choices[horse.id] = Self(
                horseID: horse.horseID,
                name: horse.name,
                clientID: horse.clientID,
                clientName: horse.value(for: .client),
                plannedService: horse.value(for: .plannedService),
                safetyNotes: horse.value(for: .safetyNotes),
                details: details,
                isAmbiguous: !matches.isEmpty
            )
        }
    }

    private static func stableKey(_ value: String, kind: Detail.Kind, locale: Locale) -> String? {
        let folded = VisitHorseChoiceText.key(value, locale: locale)
        let key = String(folded.unicodeScalars.filter(CharacterSet.alphanumerics.contains))
        guard !key.isEmpty else { return nil }
        if kind == .safetyNotes, [
            "na", "notapplicable", "none", "unknown", "nosafetynotes", "nosafetyissues", "noissues",
            "noconcerns", "nospecialhandling", "noproblems", "nothingtonote", "normal", "standard",
        ].contains(key) {
            return nil
        }
        return key
    }
}
