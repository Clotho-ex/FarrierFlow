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
            if summaries.isEmpty, filter == .all {
                let eligible = try InvoiceEligibilityRules.firstChoicesByClient(in: context)
                readyClients = try context.fetch(FetchDescriptor<Client>(sortBy: [SortDescriptor(\.name)]))
                    .filter { eligible[$0.persistentModelID] != nil }
                    .map { ReadyClient(id: $0.persistentModelID, name: $0.name) }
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
}
