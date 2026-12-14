import SwiftData
import SwiftUI

struct InvoiceListView: View {
    @Environment(\.selectedAppTab) private var selectedAppTab
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @State private var model = InvoiceListModel()
    @State private var hasLocalHistory = false
    @State private var showsHistory = false
    @State private var searchText = ""
    private let filter: InvoiceListFilter

    init(filter: InvoiceListFilter = .all) {
        self.filter = filter
    }

    var body: some View {
        Group {
            switch model.loadState {
            case .loading where model.summaries.isEmpty:
                ProgressView("Loading Invoices…")
            case .failed where model.summaries.isEmpty:
                unavailableContent
            default:
                content
            }
        }
        .farrierFlowScreenBackground()
        .toolbarTitleDisplayMode(.inline)
        .navigationTitle(filter == .unpaid ? Text("Unpaid Invoices") : Text("Invoices"))
        .modifier(InvoiceSearchModifier(searchText: $searchText, isVisible: !model.summaries.isEmpty))
        .sheet(isPresented: $showsHistory) {
            InvoiceHistorySheet(container: context.container).dynamicTypeSize(dynamicTypeSize)
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .onAppear(perform: reload)
        .onReceive(
            ModelSaveChanges.publisher(in: context.container, entities: [
                "Invoice", "InvoiceVisit", "InvoiceLineItem", "Payment",
                "Visit", "VisitHorse", "WorkItem", "Horse", "Client"
            ])
        ) {
            reload()
        }
    }

    @ViewBuilder
    private var content: some View {
        let matchingInvoices = model.summaries.filter {
            RecordSearch.matches(searchText, fields: [$0.clientName, $0.number])
        }
        if model.summaries.isEmpty && !hasLocalHistory {
            ContentUnavailableView {
                if filter == .unpaid {
                    Label("No Unpaid Invoices", systemImage: "doc.text")
                } else {
                    Label("No Invoices", systemImage: "doc.text")
                }
            } description: {
                if filter == .unpaid {
                    Text("You have no unpaid invoices.")
                } else {
                    if model.readyClients.isEmpty {
                        Text("Complete a visit to create your first invoice.")
                    } else {
                        Text("Your completed work is ready to invoice. Choose a client.")
                    }
                }
            } actions: {
                if filter == .all, subscription.allowsMutations {
                    if model.readyClients.isEmpty {
                        Button("Open Schedule", systemImage: "calendar") { selectedAppTab?.wrappedValue = .schedule }
                            .accessibilityIdentifier("invoice-empty-open-schedule")
                    } else {
                        ForEach(model.readyClients) { client in
                            NavigationLink(value: InvoiceRoute.create(client.id)) {
                                Text("Create Invoice for \(client.name)")
                            }
                            .accessibilityIdentifier("invoice-empty-create-\(client.name)")
                        }
                    }
                }
            }
        } else {
            List {
                if hasLocalHistory {
                    Section {
                        if #available(iOS 26, *) {
                            NavigationLink(value: InvoiceRoute.history) { Text(InvoiceHistoryCopy.title) }
                        } else {
                            Button { showsHistory = true } label: { Text(InvoiceHistoryCopy.title) }
                        }
                    } footer: { Text(InvoiceHistoryCopy.notProtected) }
                }
                if matchingInvoices.isEmpty, !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .listRowBackground(Color.clear)
                }
                ForEach(matchingInvoices) { summary in
                    NavigationLink(value: InvoiceRoute.detail(summary.id)) { InvoiceRow(summary: summary) }
                    .navigationLinkIndicatorVisibility(.visible)
                    .badge(
                        dynamicTypeSize.isAccessibilitySize ? nil : Text(summary.status.displayName)
                            .foregroundStyle(summary.status == .paid ? ColorTokens.success : ColorTokens.textSecondary)
                    )
                    .listRowBackground(ColorTokens.surface)
                }
            }
            .farrierFlowScrollBackground()
        }
    }

    private var unavailableContent: some View {
        ContentUnavailableView {
            Label("Invoices Unavailable", systemImage: "exclamationmark.circle")
        } description: {
            Text("FarrierFlow couldn’t load your invoices. Try again.")
        } actions: {
            Button("Retry", action: reload)
        }
    }

    private func reload() {
        model.load(in: context, locale: locale, filter: filter)
        guard filter == .all else { hasLocalHistory = false; return }
        do { hasLocalHistory = try !InvoiceHistoryArchiveReader(container: context.container).archives().isEmpty }
        catch {
            hasLocalHistory = true
            model.alert = FeatureAlert(title: InvoiceHistoryCopy.title, message: InvoiceHistoryCopy.failure)
        }
    }
}

private struct InvoiceSearchModifier: ViewModifier {
    @Binding var searchText: String
    let isVisible: Bool
    func body(content: Content) -> some View {
        if isVisible { content.searchable(text: $searchText, prompt: "Client or invoice number") }
        else { content }
    }
}
