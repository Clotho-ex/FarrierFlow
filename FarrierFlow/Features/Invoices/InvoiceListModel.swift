import Foundation
import Observation
import OSLog
import SwiftData

nonisolated enum InvoiceListLoadState: Equatable {
    case loading
    case loaded
    case failed
}

nonisolated enum InvoiceListFilter {
    case all
    case unpaid
}

@MainActor
@Observable
final class InvoiceListModel {
    private static let logger = Logger(
        subsystem: "com.farrierflow.yusufcan.FarrierFlow",
        category: "InvoiceList"
    )

    struct ReadyClient: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let contact: String?
        let serviceLocationName: String
    }
    private(set) var readyClients: [ReadyClient] = []
    private(set) var summaries: [InvoiceSummary] = []
    private(set) var loadState: InvoiceListLoadState = .loading
    var alert: FeatureAlert?

    func load(in context: ModelContext, locale: Locale = .current, filter: InvoiceListFilter = .all) {
        loadState = .loading
        do {
            let invoices = try context.fetch(FetchDescriptor<Invoice>())
            summaries = try invoices.sorted { $0.number > $1.number }.map { invoice in
                try InvoiceProjection.summary(from: invoice, locale: locale)
            }.filter {
                filter == .all || $0.status == .unpaid
            }
            readyClients = []
            if filter == .all {
                do {
                    readyClients = try eligibleClients(in: ModelContext(context.container))
                } catch {
                    // Existing invoice history can still be read even when work eligibility cannot be checked.
                    if summaries.isEmpty { throw error }
                    Self.logger.error("Failed to load invoice creation choices: \(error, privacy: .public)")
                }
            }
            alert = nil
            loadState = .loaded
        } catch {
            Self.logger.error("Failed to load invoices: \(error, privacy: .public)")
            summaries = []
            readyClients = []
            loadState = .failed
            alert = FeatureAlert(
                title: "Invoices Unavailable",
                message: "FarrierFlow couldn’t load your invoices. Try again."
            )
        }
    }

    private func eligibleClients(in context: ModelContext) throws -> [ReadyClient] {
        let eligible = try InvoiceEligibilityRules.firstChoicesByClient(in: context)
        guard !eligible.isEmpty else { return [] }
        return try context.fetch(FetchDescriptor<Client>(sortBy: [SortDescriptor(\.name)])).compactMap { client in
            guard let first = eligible[client.persistentModelID] else { return nil }
            return ReadyClient(id: client.persistentModelID, name: client.name,
                contact: client.phone.flatMap(TextNormalization.optional) ?? client.email.flatMap(TextNormalization.optional),
                serviceLocationName: first.serviceLocationName)
        }
    }
}
