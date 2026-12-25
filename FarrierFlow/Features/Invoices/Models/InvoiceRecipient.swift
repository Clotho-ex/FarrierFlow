import Foundation
import SwiftData

nonisolated struct InvoiceRecipient: Identifiable, Hashable {
    let id: PersistentIdentifier
    let name: String
    let detail: String?
    let isAmbiguous: Bool

    func label(locale: Locale) -> String {
        guard let detail else { return name }
        return String(localized: "\(name) · \(detail)", locale: locale)
    }

    @MainActor
    static func current(for client: Client, in context: ModelContext,
                        locale: Locale, visitID: PersistentIdentifier? = nil) throws -> Self {
        if let visitID, let visit = try context.existingModel(Visit.self, for: visitID),
           let recipient = try eligible(in: visit, locale: locale).first(where: { $0.id == client.persistentModelID }) {
            return recipient
        }
        let clients = try context.fetch(FetchDescriptor<Client>())
        let groups = clientsByName(clients, locale: locale)
        guard groups.values.contains(where: { $0.count > 1 }) else {
            return InvoiceRecipient(id: client.persistentModelID, name: client.name, detail: nil, isAmbiguous: false)
        }
        let choices = try InvoiceEligibilityRules.pendingChoicesByClient(in: context)
        guard let recipient = resolve(among: clients, choices: choices, locale: locale)[client.persistentModelID] else {
            throw InvoiceEligibilityError.clientUnavailable
        }
        return recipient
    }

    @MainActor
    static func eligible(in visit: Visit, locale: Locale) throws -> [Self] {
        let choices = try InvoiceEligibilityRules.pendingChoices(in: visit).mapValues { [$0] }
        var eligibleClients: [PersistentIdentifier: Client] = [:]
        for member in visit.visitHorses {
            if let client = member.horse?.client, choices[client.persistentModelID] != nil {
                eligibleClients[client.persistentModelID] = client
            }
        }
        return resolve(among: Array(eligibleClients.values), choices: choices, locale: locale).values.sorted {
            let order = $0.label(locale: locale).compare($1.label(locale: locale),
                options: [.caseInsensitive, .numeric], locale: locale)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    @MainActor
    static func resolve(
        among clients: [Client], choices: [PersistentIdentifier: [InvoiceVisitChoice]], locale: Locale
    ) -> [PersistentIdentifier: Self] {
        let groups = clientsByName(clients, locale: locale)
        var recipients: [PersistentIdentifier: Self] = [:]
        var qualifiedDetails: [PersistentIdentifier: String] = [:]
        for group in groups.values {
            if let client = group.first, group.count == 1 {
                let id = client.persistentModelID
                recipients[id] = Self(id: id, name: client.name, detail: nil, isAmbiguous: false)
                continue
            }
            let detailByClient = Dictionary(uniqueKeysWithValues: group.map {
                ($0.persistentModelID, details(for: $0, choices: choices, locale: locale))
            })
            for client in group {
                let id = client.persistentModelID
                let own = detailByClient[id, default: [:]]
                let others = detailByClient.filter { $0.key != id }.values
                let fields = distinguishingFields(in: own, from: Array(others), locale: locale)
                let display = fields.compactMap { own[$0] }.formatted(.list(type: .and).locale(locale))
                recipients[id] = Self(id: id, name: client.name,
                    detail: fields.isEmpty ? nil : display, isAmbiguous: fields.isEmpty)
                if !fields.isEmpty {
                    qualifiedDetails[id] = fields.compactMap { field in
                        own[field].map { value in
                            String(localized: "\(field.title(locale: locale)) · \(value)", locale: locale)
                        }
                    }.formatted(.list(type: .and).locale(locale))
                }
            }
        }

        // Compare the displayed label too: text from a phone field can match a horse name.
        let firstCollisions = duplicateLabels(in: recipients, choices: choices, locale: locale)
        for id in firstCollisions {
            guard let recipient = recipients[id], let qualified = qualifiedDetails[id] else { continue }
            recipients[id] = Self(id: id, name: recipient.name, detail: qualified, isAmbiguous: false)
        }
        for id in duplicateLabels(in: recipients, choices: choices, locale: locale) {
            guard let recipient = recipients[id] else { continue }
            recipients[id] = Self(id: id, name: recipient.name, detail: nil, isAmbiguous: true)
        }
        return recipients
    }

    private static func duplicateLabels(
        in recipients: [PersistentIdentifier: Self], choices: [PersistentIdentifier: [InvoiceVisitChoice]],
        locale: Locale
    ) -> [PersistentIdentifier] {
        let selectable = recipients.values.filter { !$0.isAmbiguous && choices[$0.id] != nil }
        let labels = Dictionary(grouping: selectable) { comparisonKey($0.label(locale: locale), locale: locale) }
        return labels.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) }
    }

    private static func distinguishingFields(
        in own: [DetailField: String], from others: [[DetailField: String]], locale: Locale
    ) -> [DetailField] {
        let fields = DetailField.allCases.filter { own[$0] != nil }
        func matches(_ other: [DetailField: String], _ field: DetailField) -> Bool {
            guard let value = own[field], let otherValue = other[field] else { return false }
            return equal(value, otherValue, phone: field == .phone, locale: locale)
        }
        if let unique = fields.first(where: { field in !others.contains { matches($0, field) } }) {
            return [unique]
        }
        return !fields.isEmpty && !others.contains { other in fields.allSatisfy { matches(other, $0) } }
            ? fields : []
    }

    private enum DetailField: CaseIterable {
        case phone, email, horses, locations

        func title(locale: Locale) -> String {
            switch self {
            case .phone: String(localized: "Phone", locale: locale)
            case .email: String(localized: "Email", locale: locale)
            case .horses: String(localized: "Horses", locale: locale)
            case .locations: String(localized: "Service Locations", locale: locale)
            }
        }
    }

    @MainActor
    private static func clientsByName(_ clients: [Client], locale: Locale) -> [String: [Client]] {
        Dictionary(grouping: clients) { comparisonKey($0.name, locale: locale) }
    }

    @MainActor
    private static func details(
        for client: Client, choices: [PersistentIdentifier: [InvoiceVisitChoice]], locale: Locale
    ) -> [DetailField: String] {
        let pending = choices[client.persistentModelID]
        let horses = pending?.flatMap(\.eligibleHorseNames) ?? client.horses.map(\.name)
        let locations = pending?.map(\.serviceLocationName) ?? client.horses.compactMap { $0.currentBarn?.name }
        var details: [DetailField: String] = [:]
        details[.phone] = client.phone.flatMap(TextNormalization.optional)
        details[.email] = client.email.flatMap(TextNormalization.optional)
        details[.horses] = formattedList(horses, locale: locale)
        details[.locations] = formattedList(locations, locale: locale)
        return details
    }

    private static func formattedList(_ values: [String], locale: Locale) -> String? {
        let sorted = Set(values).sorted {
            let comparison = $0.compare($1, options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: locale)
            return comparison == .orderedSame ? $0 < $1 : comparison == .orderedAscending
        }
        return sorted.isEmpty ? nil : sorted.formatted(.list(type: .and).locale(locale))
    }

    private static func comparisonKey(_ value: String, locale: Locale) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
    }

    private static func equal(_ left: String, _ right: String, phone: Bool = false, locale: Locale) -> Bool {
        if phone {
            let leftDigits = left.filter(\.isNumber)
            let rightDigits = right.filter(\.isNumber)
            if !leftDigits.isEmpty, !rightDigits.isEmpty { return leftDigits == rightDigits }
        }
        return comparisonKey(left, locale: locale) == comparisonKey(right, locale: locale)
    }
}
