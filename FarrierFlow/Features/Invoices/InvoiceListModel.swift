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

    private(set) var readyClients: [InvoiceRecipient] = []
    private(set) var creationCheckFailed = false
    private(set) var summaries: [InvoiceSummary] = []
    private(set) var loadState: InvoiceListLoadState = .loading
    var alert: FeatureAlert?

    func load(in context: ModelContext, locale: Locale = .current, filter: InvoiceListFilter = .all) {
        loadHistory(in: context, locale: locale, filter: filter)
        if filter == .all {
            loadEligibleClients(in: context, locale: locale)
        } else {
            readyClients = []
            creationCheckFailed = false
        }
    }

    func loadHistory(in context: ModelContext, locale: Locale, filter: InvoiceListFilter) {
        loadState = .loading
        do {
            let invoices = try context.fetch(FetchDescriptor<Invoice>())
            summaries = try invoices.sorted { $0.number > $1.number }.map { invoice in
                try InvoiceProjection.summary(from: invoice, locale: locale)
            }.filter {
                filter == .all || $0.status == .unpaid
            }
            alert = nil
            loadState = .loaded
        } catch {
            Self.logger.error("Failed to load invoices: \(error, privacy: .public)")
            summaries = []
            loadState = .failed
            alert = FeatureAlert(
                title: "Invoices Unavailable",
                message: "FarrierFlow couldn’t load your invoices. Try again."
            )
        }
    }

    func loadEligibleClients(in context: ModelContext, locale: Locale) {
        do {
            let readContext = ModelContext(context.container)
            let eligible = try InvoiceEligibilityRules.pendingChoicesByClient(in: readContext)
            if eligible.isEmpty {
                readyClients = []
            } else {
                let clients = try readContext.fetch(FetchDescriptor<Client>(
                    sortBy: [SortDescriptor(\.name, comparator: .localizedStandard)]))
                let recipients = InvoiceRecipient.resolve(among: clients, choices: eligible, locale: locale)
                readyClients = clients.compactMap {
                    eligible[$0.persistentModelID] == nil ? nil : recipients[$0.persistentModelID]
                }
            }
            creationCheckFailed = false
        } catch {
            readyClients = []
            creationCheckFailed = true
            Self.logger.error("Failed to load invoice creation choices: \(error, privacy: .public)")
        }
    }
}
