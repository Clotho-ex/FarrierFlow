import Foundation
import Observation
import OSLog
import SwiftData

nonisolated enum VisitDetailLoadState: Equatable {
    case loading
    case loaded
    case failed
}

nonisolated struct VisitWorkItemResult: Equatable, Identifiable {
    let id: PersistentIdentifier
    let serviceID: PersistentIdentifier?
    let serviceNameSnapshot: String
    let amountMinorUnits: Int64
    let currencyCode: String
    let serviceIsArchived: Bool?
}

nonisolated struct VisitHorseResult: Equatable, Identifiable {
    let id: PersistentIdentifier
    let horseID: PersistentIdentifier
    let horseName: String
    let clientName: String?
    let outcome: VisitOutcome
    let workNotes: String?
    let workItems: [VisitWorkItemResult]
    let subtotal: MoneyAvailability
}

nonisolated struct VisitInvoiceClient: Equatable, Identifiable {
    let id: PersistentIdentifier
    let name: String
    let contact: String?

    var label: String { [name, contact].compactMap { $0 }.joined(separator: " · ") }
}

nonisolated struct VisitDetail: Equatable {
    let visitID: PersistentIdentifier
    let startedAt: Date
    let completedAt: Date?
    let timeZoneIdentifier: String?
    let serviceLocationNameSnapshot: String
    let serviceLocationAddressSnapshot: String?
    let barnID: PersistentIdentifier?
    let currencyCode: String
    let horses: [VisitHorseResult]
    let total: MoneyAvailability
    let invoices: [InvoiceSummary]
    let invoiceClients: [VisitInvoiceClient]
    let isCorrectionLocked: Bool
}

nonisolated enum VisitDetailLoadError: Error, Equatable {
    case visitUnavailable
    case invalidVisit
}

@MainActor
@Observable
final class VisitDetailModel {
    private static let logger = Logger(
        subsystem: "com.farrierflow.yusufcan.FarrierFlow",
        category: "VisitDetail"
    )

    @ObservationIgnored
    private let container: ModelContainer
    @ObservationIgnored
    private let loading: (PersistentIdentifier, ModelContext, Locale) throws -> VisitDetail

    private(set) var loadState: VisitDetailLoadState = .loading
    private(set) var detail: VisitDetail?
    private(set) var editorMode: VisitEditorMode = .inProgress
    private(set) var isCorrectionLocked = false
    private(set) var hasScheduledAppointment = false
    var alert: FeatureAlert?

    let visitID: PersistentIdentifier

    init(
        visitID: PersistentIdentifier,
        in container: ModelContainer,
        loading: @escaping (PersistentIdentifier, ModelContext, Locale) throws -> VisitDetail = {
            try VisitDetailModel.loadDetail(visitID: $0, in: $1, locale: $2)
        }
    ) {
        self.visitID = visitID
        self.container = container
        self.loading = loading
    }

    func load(locale: Locale = .current) {
        // Corrections save in another context; read committed values on every reload.
        let context = ModelContext(container)
        loadState = .loading
        do {
            let loadedDetail = try loading(visitID, context, locale)
            hasScheduledAppointment = try context.existingModel(Visit.self, for: visitID)?.appointment != nil
            detail = loadedDetail
            editorMode = loadedDetail.completedAt == nil ? .inProgress : .correction
            isCorrectionLocked = loadedDetail.isCorrectionLocked
            alert = nil
            loadState = .loaded
        } catch {
            loadState = .failed
            detail = nil
            isCorrectionLocked = false
            Self.logger.error("Failed to load visit detail: \(error, privacy: .public)")
            alert = FeatureAlert(
                title: "Visit Unavailable",
                message: "The visit couldn’t be loaded. Try again."
            )
        }
    }

    func retry(locale: Locale = .current) {
        load(locale: locale)
    }

    static func loadDetail(
        visitID: PersistentIdentifier,
        in context: ModelContext,
        locale: Locale = .current,
        includesInvoices: Bool = true
    ) throws -> VisitDetail {
        guard let visit = try context.existingModel(Visit.self, for: visitID) else {
            throw VisitDetailLoadError.visitUnavailable
        }
        try validateForDetail(visit)

        let horses = try visit.visitHorses.map { visitHorse in
            guard visitHorse.visit === visit, let horse = visitHorse.horse,
                  let outcome = VisitOutcome(rawValue: visitHorse.outcomeRawValue)
            else {
                throw VisitDetailLoadError.invalidVisit
            }
            let workItems = try workItemResults(for: visitHorse, locale: locale)
            return VisitHorseResult(
                id: visitHorse.persistentModelID,
                horseID: horse.persistentModelID,
                horseName: horse.name,
                clientName: horse.client.flatMap { TextNormalization.optional($0.name) },
                outcome: outcome,
                workNotes: TextNormalization.optional(visitHorse.workNotes ?? ""),
                workItems: workItems,
                subtotal: try CheckedMoneyTotal.projectedSubtotal(
                    workItems.map(\.amountMinorUnits),
                    unavailableWhenEmpty: false
                )
            )
        }.sorted { lhs, rhs in
            let horseNameOrder = lhs.horseName.compare(
                rhs.horseName,
                options: [.caseInsensitive, .diacriticInsensitive],
                range: nil,
                locale: locale
            )
            if horseNameOrder != .orderedSame {
                return horseNameOrder == .orderedAscending
            }
            return lhs.id < rhs.id
        }

        var profileDescriptor = FetchDescriptor<BusinessProfile>()
        profileDescriptor.fetchLimit = 2
        let profiles = try context.fetch(profileDescriptor)
        guard profiles.count <= 1 else {
            throw VisitDetailLoadError.invalidVisit
        }
        let workItemCurrencyCodes = Set(
            horses.flatMap(\.workItems).map(\.currencyCode)
        )
        guard workItemCurrencyCodes.count <= 1 else {
            throw VisitDetailLoadError.invalidVisit
        }
        let currencyCode = profiles.first?.currencyCode
            ?? workItemCurrencyCodes.first
            ?? BusinessCurrency.unitedStatesDollar.rawValue
        guard BusinessCurrency.isSupported(currencyCode),
              workItemCurrencyCodes.allSatisfy({ $0 == currencyCode })
        else {
            throw VisitDetailLoadError.invalidVisit
        }

        var invoiceIDs = Set<PersistentIdentifier>()
        let invoiceVisits = includesInvoices ? visit.invoiceVisits : []
        let invoices = try invoiceVisits.compactMap { invoiceVisit -> InvoiceSummary? in
            guard invoiceVisit.sourceVisit === visit, let invoice = invoiceVisit.invoice,
                  invoice.invoiceVisits.contains(where: { $0 === invoiceVisit })
            else {
                throw VisitDetailLoadError.invalidVisit
            }
            guard invoiceIDs.insert(invoice.persistentModelID).inserted else { return nil }
            return try InvoiceProjection.summary(from: invoice, locale: locale)
        }.sorted {
            if $0.invoiceDate != $1.invoiceDate { return $0.invoiceDate > $1.invoiceDate }
            return $0.number.localizedStandardCompare($1.number) == .orderedDescending
        }

        return VisitDetail(
            visitID: visitID,
            startedAt: visit.startedAt,
            completedAt: visit.completedAt,
            timeZoneIdentifier: visit.appointment?.timeZoneIdentifier,
            serviceLocationNameSnapshot: visit.serviceLocationNameSnapshot,
            serviceLocationAddressSnapshot: visit.serviceLocationAddressSnapshot,
            barnID: visit.barn?.persistentModelID,
            currencyCode: currencyCode,
            horses: horses,
            total: try CheckedMoneyTotal.projectedTotal(horses.map(\.subtotal)),
            invoices: invoices,
            invoiceClients: includesInvoices ? invoiceClients(for: visit, locale: locale) : [],
            isCorrectionLocked: InvoiceDomainRules.isCorrectionLocked(visit)
        )
    }

    private static func invoiceClients(for visit: Visit, locale: Locale) -> [VisitInvoiceClient] {
        do {
            let eligible = try InvoiceEligibilityRules.eligibleClientIDs(in: visit)
            var clients: [PersistentIdentifier: VisitInvoiceClient] = [:]
            for member in visit.visitHorses {
                guard let client = member.horse?.client,
                      eligible.contains(client.persistentModelID) else { continue }
                let id = client.persistentModelID
                let contact = TextNormalization.optional(client.email ?? "") ?? TextNormalization.optional(client.phone ?? "")
                clients[id] = VisitInvoiceClient(id: id, name: client.name, contact: contact)
            }
            return clients.values.sorted {
                let order = $0.label.compare($1.label, options: [.caseInsensitive, .numeric], locale: locale)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
        } catch {
            logger.error("Could not check invoice eligibility for visit: \(error, privacy: .private)")
            return []
        }
    }

    private static func workItemResults(
        for visitHorse: VisitHorse,
        locale: Locale
    ) throws -> [VisitWorkItemResult] {
        let results = try visitHorse.workItems.map { workItem in
            guard
                workItem.visitHorse === visitHorse,
                TextNormalization.required(workItem.serviceNameSnapshot)
                    == workItem.serviceNameSnapshot,
                workItem.amountMinorUnits >= 0,
                BusinessCurrency.isSupported(workItem.currencyCode),
                workItem.service.map({ $0.currencyCode == workItem.currencyCode }) ?? true
            else {
                throw VisitDetailLoadError.invalidVisit
            }

            if let service = workItem.service,
               !service.workItems.contains(where: {
                   $0.persistentModelID == workItem.persistentModelID
               }) {
                throw VisitDetailLoadError.invalidVisit
            }

            return VisitWorkItemResult(
                id: workItem.persistentModelID,
                serviceID: workItem.service?.persistentModelID,
                serviceNameSnapshot: workItem.serviceNameSnapshot,
                amountMinorUnits: workItem.amountMinorUnits,
                currencyCode: workItem.currencyCode,
                serviceIsArchived: workItem.service?.isArchived
            )
        }

        return results.sorted { lhs, rhs in
            let nameOrder = lhs.serviceNameSnapshot.compare(
                rhs.serviceNameSnapshot,
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric],
                range: nil,
                locale: locale
            )
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            if lhs.amountMinorUnits != rhs.amountMinorUnits {
                return lhs.amountMinorUnits < rhs.amountMinorUnits
            }
            let leftServiceID = lhs.serviceID.map(String.init(describing:)) ?? ""
            let rightServiceID = rhs.serviceID.map(String.init(describing:)) ?? ""
            if leftServiceID != rightServiceID {
                return leftServiceID < rightServiceID
            }
            return lhs.id < rhs.id
        }
    }

    // Historical snapshots remain readable after removal from the schedule,
    // including when the current service-location reference is unavailable.
    private static func validateForDetail(_ visit: Visit) throws {
        guard
            TextNormalization.required(visit.serviceLocationNameSnapshot) != nil,
            !visit.visitHorses.isEmpty
        else {
            throw VisitDetailLoadError.invalidVisit
        }

        let appointment = visit.appointment
        let appointmentBarn = appointment?.barn ?? visit.barn
        if let appointment {
            guard appointment.visit === visit, appointment.barn != nil,
                  !appointment.appointmentHorses.isEmpty else { throw VisitDetailLoadError.invalidVisit }
        }
        if let visitBarn = visit.barn, let appointmentBarn, visitBarn !== appointmentBarn {
            throw VisitDetailLoadError.invalidVisit
        }

        var appointmentHorseIDs = Set<PersistentIdentifier>()
        for appointmentHorse in appointment?.appointmentHorses ?? [] {
            guard
                appointmentHorse.appointment === appointment,
                let horse = appointmentHorse.horse,
                horse.client != nil,
                horse.currentBarn != nil,
                appointmentHorseIDs.insert(horse.persistentModelID).inserted
            else {
                throw VisitDetailLoadError.invalidVisit
            }
        }

        var visitHorseIDs = Set<PersistentIdentifier>()
        var containsPendingOutcome = false
        for visitHorse in visit.visitHorses {
            guard
                visitHorse.visit === visit,
                let horse = visitHorse.horse,
                horse.client != nil,
                horse.currentBarn != nil,
                visitHorseIDs.insert(horse.persistentModelID).inserted,
                let outcome = VisitOutcome(rawValue: visitHorse.outcomeRawValue)
            else {
                throw VisitDetailLoadError.invalidVisit
            }
            guard visit.completedAt == nil || outcome != .notServiced || visitHorse.workItems.isEmpty else {
                throw VisitDetailLoadError.invalidVisit
            }
            guard visit.completedAt == nil
                || outcome != .serviced
                || !visitHorse.workItems.isEmpty
            else {
                throw VisitDetailLoadError.invalidVisit
            }
            containsPendingOutcome = containsPendingOutcome || outcome == .pending
        }

        if appointment != nil, visitHorseIDs != appointmentHorseIDs {
            throw VisitDetailLoadError.invalidVisit
        }

        if let completedAt = visit.completedAt {
            guard
                completedAt >= visit.startedAt,
                !containsPendingOutcome
            else {
                throw VisitDetailLoadError.invalidVisit
            }
        } else {
            // A completed Visit permits later relocation. An in-progress Visit
            // retains the original Appointment location invariant.
            guard let appointmentBarn,
                  visit.visitHorses.allSatisfy({ $0.horse?.currentBarn === appointmentBarn }) else {
                throw VisitDetailLoadError.invalidVisit
            }
        }
    }
}
