import SwiftData
import SwiftUI

enum InvoiceHistoryRoute: Hashable { case list, detail(InvoiceHistoryIdentity) }

// A standalone native stack avoids iOS 18's deep-stack collection layout loop.
struct InvoiceHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let container: ModelContainer
    var body: some View {
        NavigationStack {
            InvoiceHistoryView(container: container)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .farrierFlowToolbarAction()
                    }
                }
                .navigationDestination(for: InvoiceHistoryRoute.self) { route in
                    switch route {
                    case .list: InvoiceHistoryView(container: container)
                    case .detail(let identity): InvoiceHistoryDetailView(identity: identity, container: container)
                    }
                }
        }
    }
}

struct InvoiceHistoryView: View {
    @State private var model: InvoiceHistoryModel
    @State private var failed = false

    init(container: ModelContainer) {
        _model = State(initialValue: InvoiceHistoryModel(container: container))
    }

    var body: some View {
        List {
            Section { explanation }
                .listRowBackground(ColorTokens.recordSurface)
            historyRecords
                .listRowBackground(ColorTokens.recordSurface)
        }
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
        .navigationTitle(InvoiceHistoryCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { reload() }
    }

    private var explanation: some View {
        Text(InvoiceHistoryCopy.explanation).accessibilityIdentifier("invoice-history-explanation")
    }

    @ViewBuilder
    private var historyRecords: some View {
        if failed {
            Text(InvoiceHistoryCopy.failure)
            Button("Retry", action: reload)
        } else if model.summaries.isEmpty {
            Text(InvoiceHistoryCopy.empty)
        } else {
            ForEach(model.summaries) { summary in
                NavigationLink(value: InvoiceHistoryRoute.detail(summary.id)) {
                    InvoiceHistoryRow(content: summary.content)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("invoice-history-row-" + summary.id.invoiceID.uuidString)
            }
        }
    }

    private func reload() {
        do { try model.load(); failed = false }
        catch { failed = true }
    }
}

struct InvoiceHistoryRow: View {
    let content: InvoicePDFContent

    var body: some View {
        InvoiceRow(number: content.number, clientName: content.clientName, invoiceDate: content.invoiceDate,
                   total: .available(content.totalMinorUnits), currencyCode: content.currencyCode, status: content.status)
    }
}

private struct HistoryVisitSection: Identifiable {
    let id: String
    let content: InvoicePDFContent.VisitGroup
}

private struct HistoryLineRow: Identifiable {
    let id: String
    let content: InvoicePDFContent.LineItem
}

private struct InvoiceHistoryShare: Identifiable {
    let url: URL
    var id: URL { url }
}

struct InvoiceHistoryDetailView: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.locale) private var locale
    @State private var model: InvoiceHistoryModel
    @State private var content: InvoicePDFContent?
    @State private var failed = false
    @State private var exportTask: Task<Void, Never>?
    let identity: InvoiceHistoryIdentity

    init(identity: InvoiceHistoryIdentity, container: ModelContainer) {
        self.identity = identity
        _model = State(initialValue: InvoiceHistoryModel(container: container))
    }

    var body: some View {
        Form {
            Section {
                Text(InvoiceHistoryCopy.notProtected)
                Text(InvoiceHistoryCopy.explanation)
            }
            .listRowBackground(ColorTokens.recordSurface)
            if let content {
                Section {
                    InvoiceHistoryRow(content: content)
                    RecordDetailField("Business", value: content.businessName)
                    if let value = content.businessPhone { RecordDetailField("Phone", value: value) }
                    if let value = content.businessEmail { RecordDetailField("Email", value: value) }
                    if let value = content.businessAddress { RecordDetailField("Address", value: value) }
                    if let value = content.clientPhone { RecordDetailField("Client Phone", value: value) }
                    if let value = content.clientEmail { RecordDetailField("Client Email", value: value) }
                    if let value = content.dueDate { RecordDetailField("Due Date") { Text(verbatim: recordDates.date(value)) } }
                }
                .listRowBackground(ColorTokens.recordSurface)
                ForEach(visitSections(content)) { section in
                    Section {
                        visitContext(section.content)
                        ForEach(lineRows(section)) { row in
                            let line = row.content
                            VStack(alignment: .leading) {
                                Text(line.horseName).font(.headline)
                                Text(line.serviceName)
                                Text(amount(line.amountMinorUnits, currency: content.currencyCode))
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .listRowBackground(ColorTokens.recordSurface)
                }
                if let payment = content.payment {
                    RecordSection(Text("Payment")) {
                        Text(amount(payment.amountMinorUnits, currency: content.currencyCode))
                        Text(verbatim: recordDates.date(payment.receivedAt))
                        Text(payment.method.displayName)
                        if let value = payment.otherDescription { Text(value) }
                        if let value = payment.reference { Text(value) }
                    }
                    .listRowBackground(ColorTokens.recordSurface)
                }
                if let note = content.note {
                    RecordSection(Text("Note")) { Text(note) }
                        .listRowBackground(ColorTokens.recordSurface)
                }
                Section {
                    Button("Share Invoice", systemImage: "square.and.arrow.up") {
                        exportTask = Task { await model.preparePDF(archiveID: identity.archiveID, invoiceID: identity.invoiceID) }
                    }
                    .disabled(model.isPreparing)
                    .accessibilityIdentifier("invoice-history-share")
                    if model.isPreparing { ProgressView("Preparing PDF…") }
                }
                .listRowBackground(ColorTokens.recordSurface)
            } else if failed {
                Text(InvoiceHistoryCopy.failure)
                Button("Retry", action: reload)
            } else { ProgressView("Loading Invoice…") }
        }
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
        .navigationTitle(content.map { String(localized: "Invoice \($0.number)", locale: locale) } ?? String(localized: InvoiceHistoryCopy.title))
        .navigationBarTitleDisplayMode(.inline)
        .task { reload() }
        .sheet(item: Binding(get: { model.shareURL.map { InvoiceHistoryShare(url: $0) } },
            set: { if $0 == nil { model.sharingCompleted() } }), onDismiss: model.sharingCompleted) { share in
                InvoiceShareSheet(url: share.url) { _ in model.sharingCompleted() }
            }
        .alert(item: $model.alert) { Alert(title: Text($0.title), message: Text($0.message)) }
        .onDisappear { exportTask?.cancel(); model.sharingCompleted() }
    }

    private func visitContext(_ visit: InvoicePDFContent.VisitGroup) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            Text(verbatim: visit.location)
                .font(.headline)
            Group {
                Text(verbatim: recordDates.date(visit.date))
                if let address = visit.address {
                    Text(verbatim: address)
                }
            }
            .font(.subheadline)
            .foregroundStyle(ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("invoice-history-visit-context")
    }

    private func reload() {
        do {
            content = try model.content(for: identity)
            failed = false
        } catch { failed = true }
    }

    // Snapshot positions are immutable within an archive. Prefixing by invoice
    // identity keeps their row identity stable without inventing financial UUIDs.
    private func visitSections(_ content: InvoicePDFContent) -> [HistoryVisitSection] {
        content.visits.enumerated().map { index, visit in
            .init(id: "\(identity.archiveID)/\(identity.invoiceID)/visit/\(index)", content: visit)
        }
    }

    private func lineRows(_ section: HistoryVisitSection) -> [HistoryLineRow] {
        section.content.lineItems.enumerated().map { index, line in
            .init(id: "\(section.id)/line/\(index)", content: line)
        }
    }

    private func amount(_ value: Int64, currency: String) -> String {
        MoneyFormatter.currency(minorUnits: value, currencyCode: currency, locale: locale) ?? "—"
    }
}
