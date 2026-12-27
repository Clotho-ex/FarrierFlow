import Foundation
import SwiftData

nonisolated enum VisitHorseChoiceText {
    static func key(_ value: String, locale: Locale) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }
}

nonisolated struct VisitBatchWorkChoice: Equatable, Identifiable {
    let horse: VisitHorseDraft
    let context: VisitHorseContext?
    let violation: VisitBatchWorkViolation?
    var distinctions: [Distinction] = []
    var hasMatchingName = false
    var isAmbiguous = false
    var recordingIdentityIsAmbiguous = false
    var stableDetails: [VisitHorseRecordingIdentity.Detail] = []

    var id: PersistentIdentifier { horse.id }
    var horseName: String { horse.horseName }
    var workItems: [WorkItemDraft] { horse.workItems }
    var hasUnresolvedIdentity: Bool { isAmbiguous || recordingIdentityIsAmbiguous }
    var isSelectable: Bool { violation == nil && !hasUnresolvedIdentity }
    var recipient: VisitWorkRecipient { VisitWorkRecipient(id: id, horseName: horseName, stableDetails: stableDetails) }

    struct Distinction: Equatable, Identifiable {
        let kind: Kind
        let value: String?

        var id: Kind { kind }

        enum Kind: Hashable {
            case client, recordedWork, plannedService, safetyNotes, workNotes

            var title: LocalizedStringResource {
                switch self {
                case .client: "Client"
                case .recordedWork: "Recorded Work"
                case .plannedService: "Planned Service"
                case .safetyNotes: "Safety Notes"
                case .workNotes: "Work Notes"
                }
            }

            var emptyTitle: LocalizedStringResource {
                switch self {
                case .client: "No Client"
                case .recordedWork: "No Recorded Services"
                case .plannedService: "No Planned Service"
                case .safetyNotes: "No Safety Notes"
                case .workNotes: "No Work Notes"
                }
            }
        }
    }

    static func sources(
        in draft: VisitDraft, contexts: [PersistentIdentifier: VisitHorseContext], locale: Locale
    ) -> [Self] {
        let choices = draft.horses.compactMap { horse -> Self? in
            guard VisitRules.batchSourceViolation(for: horse) == nil else { return nil }
            return Self(horse: horse, context: contexts[horse.id], violation: nil)
        }
        return distinguish(choices, by: [.client, .recordedWork, .plannedService, .safetyNotes, .workNotes], locale: locale)
    }

    static func targets(
        in draft: VisitDraft, excluding sourceID: PersistentIdentifier,
        contexts: [PersistentIdentifier: VisitHorseContext], locale: Locale
    ) -> [Self] {
        let identities = VisitHorseRecordingIdentity.choices(in: draft, contexts: contexts)
        let choices = draft.horses.compactMap { horse -> Self? in
            guard horse.id != sourceID else { return nil }
            return Self(
                horse: horse, context: contexts[horse.id], violation: VisitRules.batchTargetViolation(for: horse),
                recordingIdentityIsAmbiguous: identities[horse.id]?.isAmbiguous != false
            )
        }
        return distinguish(choices, by: [.client, .safetyNotes, .plannedService, .workNotes, .recordedWork], locale: locale)
            .map { choice in
                guard let identity = identities[choice.id], choice.hasMatchingName || !identity.details.isEmpty else {
                    return choice
                }
                var result = choice
                result.stableDetails = identity.stableDetails
                let identification = identity.details.map { detail in
                    let kind: Distinction.Kind
                    switch detail.kind {
                    case .client: kind = .client
                    case .safetyNotes: kind = .safetyNotes
                    case .plannedService: kind = .plannedService
                    }
                    return Distinction(kind: kind, value: detail.value)
                }
                result.distinctions = identification + choice.distinctions.filter { distinction in
                    !identification.contains { $0.kind == distinction.kind }
                }
                return result
            }
    }

    private static func distinguish(
        _ choices: [Self], by kinds: [Distinction.Kind], locale: Locale
    ) -> [Self] {
        let nameGroups = Dictionary(grouping: choices) { VisitHorseChoiceText.key($0.horseName, locale: locale) }
        return choices.map { choice in
            let nameKey = VisitHorseChoiceText.key(choice.horseName, locale: locale)
            guard var matching = nameGroups[nameKey]?.filter({ $0.id != choice.id }), !matching.isEmpty else {
                return choice
            }
            var result = choice
            result.hasMatchingName = true
            for kind in kinds where !matching.isEmpty {
                let value = choice.distinction(kind, locale: locale)
                let key = VisitHorseChoiceText.key(value ?? "", locale: locale)
                let remaining = matching.filter {
                    VisitHorseChoiceText.key($0.distinction(kind, locale: locale) ?? "", locale: locale) == key
                }
                if remaining.count < matching.count {
                    result.distinctions.append(Distinction(kind: kind, value: value))
                    matching = remaining
                }
            }
            result.isAmbiguous = choice.violation == nil && matching.contains { $0.violation == nil }
            return result
        }
    }

    func distinction(_ kind: Distinction.Kind, locale: Locale) -> String? {
        switch kind {
        case .client:
            context?.clientName.flatMap(TextNormalization.optional)
        case .plannedService:
            horse.plannedService.flatMap { TextNormalization.optional($0.name) }
        case .safetyNotes:
            context?.safetyNotes.flatMap(TextNormalization.optional)
        case .workNotes:
            TextNormalization.optional(horse.workNotes)
        case .recordedWork:
            TextNormalization.optional(workItems.map { item in
                let amount = MoneyFormatter.currency(
                    minorUnits: item.amountMinorUnits, currencyCode: item.currencyCode, locale: locale,
                    showsZeroAsComplimentary: false
                ) ?? String(localized: "Unavailable", locale: locale)
                let price = String(localized: "\(amount) \(item.currencyCode)", locale: locale)
                return String(localized: "\(item.serviceNameSnapshot) · \(price)", locale: locale)
            }.formatted(.list(type: .and).locale(locale)))
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
            && lhs.horse.horseID == rhs.horse.horseID
            && lhs.horseName == rhs.horseName
            && lhs.context == rhs.context
            && lhs.horse.outcome == rhs.horse.outcome
            && lhs.horse.plannedService == rhs.horse.plannedService
            && lhs.horse.plannedServiceIsArchived == rhs.horse.plannedServiceIsArchived
            && lhs.horse.workNotes == rhs.horse.workNotes
            && lhs.violation == rhs.violation
            && lhs.distinctions == rhs.distinctions
            && lhs.hasMatchingName == rhs.hasMatchingName
            && lhs.isAmbiguous == rhs.isAmbiguous
            && lhs.recordingIdentityIsAmbiguous == rhs.recordingIdentityIsAmbiguous
            && lhs.stableDetails == rhs.stableDetails
            // Saving an otherwise unchanged draft assigns persistent IDs to its work items.
            && lhs.workItems.count == rhs.workItems.count
            && zip(lhs.workItems, rhs.workItems).allSatisfy { left, right in
                left.serviceID == right.serviceID
                    && left.serviceNameSnapshot == right.serviceNameSnapshot
                    && left.currencyCode == right.currencyCode
                    && left.amountMinorUnits == right.amountMinorUnits
                    && left.serviceIsArchived == right.serviceIsArchived
            }
    }
}
