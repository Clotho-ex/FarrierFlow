import Foundation
import SwiftData

nonisolated enum InvoiceEligibilityError: Error, Equatable {
    case clientUnavailable
    case invalidVisit
    case invalidSourceRelationship
    case invalidWorkItem
    case subtotalOverflow
}

@MainActor
enum InvoiceEligibilityRules {
    static func choices(
        for clientID: PersistentIdentifier,
        in context: ModelContext
    ) throws -> [InvoiceVisitChoice] {
        guard let client = try context.existingModel(Client.self, for: clientID) else {
            throw InvoiceEligibilityError.clientUnavailable
        }

        let visits = try pendingCompletedVisits(in: context, for: client)
        return try visits.compactMap { visit in
            let work = try eligibleWorkItemsByClient(in: visit)[client.persistentModelID] ?? []
            return try choice(for: visit, workItems: work)
        }.sorted(by: choicePrecedes)
    }

    static func firstChoice(in choices: [InvoiceVisitChoice]) -> InvoiceVisitChoice? {
        choices.min(by: choicePrecedes)
    }

    static func pendingChoicesByClient(in context: ModelContext) throws -> [PersistentIdentifier: [InvoiceVisitChoice]] {
        var choices: [PersistentIdentifier: [InvoiceVisitChoice]] = [:]
        for visit in try pendingCompletedVisits(in: context) {
            for (clientID, candidate) in try pendingChoices(in: visit) {
                choices[clientID, default: []].append(candidate)
            }
        }
        return choices
    }

    private static func pendingCompletedVisits(in context: ModelContext, for client: Client? = nil) throws -> [Visit] {
        let descriptor = FetchDescriptor<WorkItem>(predicate: #Predicate {
            $0.invoiceLineItem == nil && $0.billingHoldID == nil
        })
        var visited = Set<PersistentIdentifier>()
        return try context.fetch(descriptor).compactMap { item in
            guard let member = item.visitHorse, let visit = member.visit, visit.completedAt != nil,
                  client == nil || member.horse?.client === client,
                  visited.insert(visit.persistentModelID).inserted else { return nil }
            return visit
        }
    }

    static func eligibleWorkItems(for client: Client, in visit: Visit) throws -> [WorkItem] {
        try orderedWorkItems(eligibleWorkItemsByClient(in: visit)[client.persistentModelID] ?? [])
    }

    static func eligibleClientIDs(in visit: Visit) throws -> Set<PersistentIdentifier> {
        Set(try pendingChoices(in: visit).keys)
    }

    static func pendingChoices(in visit: Visit) throws -> [PersistentIdentifier: InvoiceVisitChoice] {
        try eligibleWorkItemsByClient(in: visit).compactMapValues { try choice(for: visit, workItems: $0) }
    }

    private static func eligibleWorkItemsByClient(in visit: Visit) throws -> [PersistentIdentifier: [WorkItem]] {
        guard let completedAt = visit.completedAt else { return [:] }
        guard completedAt >= visit.startedAt,
              TextNormalization.required(visit.serviceLocationNameSnapshot) != nil else {
            throw InvoiceEligibilityError.invalidVisit
        }
        var result: [PersistentIdentifier: [WorkItem]] = [:]
        for member in visit.visitHorses {
            guard member.visit === visit, let client = member.horse?.client else {
                throw InvoiceEligibilityError.invalidSourceRelationship
            }
            for item in member.workItems {
                guard item.visitHorse === member else {
                    throw InvoiceEligibilityError.invalidWorkItem
                }
                guard item.invoiceLineItem == nil, item.billingHoldID == nil else { continue }
                // Generation validates inverse membership in the complete graph before saving.
                guard TextNormalization.required(item.serviceNameSnapshot) == item.serviceNameSnapshot,
                      item.amountMinorUnits >= 0, BusinessCurrency.isSupported(item.currencyCode),
                      item.service.map({ $0.currencyCode == item.currencyCode }) ?? true else {
                    throw InvoiceEligibilityError.invalidWorkItem
                }
                result[client.persistentModelID, default: []].append(item)
            }
        }
        return result
    }

    private static func choice(for visit: Visit, workItems: [WorkItem]) throws -> InvoiceVisitChoice? {
        guard !workItems.isEmpty else { return nil }
        let subtotal: Int64
        do { subtotal = try CheckedMoneyTotal.sum(workItems.map(\.amountMinorUnits)) }
        catch { throw InvoiceEligibilityError.subtotalOverflow }
        guard let currency = workItems.first?.currencyCode,
              workItems.allSatisfy({ $0.currencyCode == currency }) else {
            throw InvoiceEligibilityError.invalidWorkItem
        }
        guard let location = TextNormalization.required(visit.serviceLocationNameSnapshot) else {
            throw InvoiceEligibilityError.invalidVisit
        }
        let horseNames = Set(workItems.compactMap { $0.visitHorse?.horse?.name })
            .sorted(using: String.StandardComparator(.localizedStandard))
        return InvoiceVisitChoice(id: visit.persistentModelID, visitDate: visit.startedAt,
            serviceLocationName: location, eligibleWorkItemCount: workItems.count,
            subtotalMinorUnits: subtotal, currencyCode: currency, eligibleHorseNames: horseNames)
    }

    private static func choicePrecedes(_ left: InvoiceVisitChoice, _ right: InvoiceVisitChoice) -> Bool {
        if left.visitDate != right.visitDate { return left.visitDate < right.visitDate }
        let order = left.serviceLocationName.localizedStandardCompare(right.serviceLocationName)
        if order != .orderedSame { return order == .orderedAscending }
        return String(describing: left.id) < String(describing: right.id)
    }

    static func orderedVisits(_ visits: [Visit]) -> [Visit] {
        visits.sorted { left, right in
            if left.startedAt != right.startedAt {
                return left.startedAt < right.startedAt
            }
            let nameOrder = left.serviceLocationNameSnapshot.localizedStandardCompare(
                right.serviceLocationNameSnapshot
            )
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return String(describing: left.persistentModelID)
                < String(describing: right.persistentModelID)
        }
    }

    private static func orderedWorkItems(_ workItems: [WorkItem]) -> [WorkItem] {
        workItems.sorted { left, right in
            let leftHorseName = left.visitHorse?.horse?.name ?? ""
            let rightHorseName = right.visitHorse?.horse?.name ?? ""
            let horseOrder = leftHorseName.localizedStandardCompare(rightHorseName)
            if horseOrder != .orderedSame {
                return horseOrder == .orderedAscending
            }
            let serviceOrder = left.serviceNameSnapshot.localizedStandardCompare(
                right.serviceNameSnapshot
            )
            if serviceOrder != .orderedSame {
                return serviceOrder == .orderedAscending
            }
            if left.amountMinorUnits != right.amountMinorUnits {
                return left.amountMinorUnits < right.amountMinorUnits
            }
            return String(describing: left.persistentModelID)
                < String(describing: right.persistentModelID)
        }
    }
}
