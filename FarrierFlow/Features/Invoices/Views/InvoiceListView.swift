import SwiftData
import SwiftUI

struct InvoiceListView: View {
    @Environment(\.selectedAppTab) private var selectedAppTab
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Binding private var path: NavigationPath
    @State private var model = InvoiceListModel()
    @State private var hasLocalHistory = false
    @State private var showsHistory = false
    @State private var showsMatchingClients = false
    @State private var searchText = ""
    private let filter: InvoiceListFilter

    init(path: Binding<NavigationPath>, filter: InvoiceListFilter = .all) {
        _path = path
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
        .toolbar {
            if filter == .all, !model.summaries.isEmpty, showsCreationOptions {
                ToolbarItem(placement: .topBarTrailing) {
                    createInvoiceAction
                }
            }
        }
        .modifier(InvoiceSearchModifier(searchText: $searchText, isVisible: !model.summaries.isEmpty))
        .sheet(isPresented: $showsHistory) {
            InvoiceHistorySheet(container: context.container).dynamicTypeSize(dynamicTypeSize)
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .alert("Matching Client Names", isPresented: $showsMatchingClients) {
            if let selectedAppTab {
                Button("Open Clients") { selectedAppTab.wrappedValue = .clients }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add a distinct phone number or email to tell these clients apart before invoicing.")
        }
        .onAppear {
            if model.loadState == .loading { reload() }
        }
        .onReceive(
            ModelSaveChanges.publisher(in: context.container, entities: [
                "Invoice", "InvoiceVisit", "InvoiceLineItem", "Payment"
            ])
        ) {
            reloadHistory()
        }
        .onReceive(
            ModelSaveChanges.publisher(in: context.container, entities: [
                "InvoiceLineItem", "Visit", "VisitHorse", "WorkItem", "Horse", "Client"
            ])
        ) {
            reloadEligibility()
        }
    }

    @ViewBuilder
    private var content: some View {
        let matchingInvoices = model.summaries.filter {
            RecordSearch.matches(searchText, fields: [$0.clientName, $0.number])
        }
        if model.summaries.isEmpty && filter == .unpaid {
            ContentUnavailableView("No Unpaid Invoices", systemImage: "doc.text")
        } else {
            List {
                if model.summaries.isEmpty && (!hasLocalHistory || showsCreationOptions) {
                    firstInvoiceSections
                }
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
                    .listRowBackground(ColorTokens.surface)
                }
            }
            .farrierFlowScrollBackground()
            .farrierFlowRefreshable { reload() }
        }
    }

    private var showsCreationOptions: Bool {
        subscription.allowsMutations && (!model.readyClients.isEmpty || model.creationCheckFailed)
    }

    private var selectableClients: [InvoiceRecipient] {
        model.readyClients.filter { !$0.isAmbiguous }
    }

    private var hasMatchingClients: Bool {
        model.readyClients.contains(where: \.isAmbiguous)
    }

    @ViewBuilder
    private var createInvoiceAction: some View {
        if model.creationCheckFailed {
            Button("Retry Completed Work Check", systemImage: "arrow.clockwise", action: reloadEligibility)
                .farrierFlowToolbarAction()
                .accessibilityIdentifier("invoice-list-retry-eligibility")
        } else if selectableClients.isEmpty {
            Button { showsMatchingClients = true } label: { createInvoiceLabel }
                .farrierFlowToolbarAction()
                .accessibilityIdentifier("invoice-list-create")
        } else if model.readyClients.count == 1, let client = selectableClients.first {
            Button { createInvoice(for: client.id) } label: { createInvoiceLabel }
                .farrierFlowToolbarAction()
                .accessibilityIdentifier("invoice-list-create")
        } else {
            Menu {
                ForEach(selectableClients) { client in
                    Button { createInvoice(for: client.id) } label: {
                        Text(verbatim: client.label(locale: locale))
                    }
                    .accessibilityIdentifier("invoice-list-create-client-\(client.name)")
                }
                if hasMatchingClients {
                    Button("Resolve Matching Clients") { showsMatchingClients = true }
                }
            } label: {
                createInvoiceLabel
            }
            .farrierFlowToolbarAction()
            .accessibilityIdentifier("invoice-list-create")
        }
    }

    private var createInvoiceLabel: some View {
        Label("Create Invoice", systemImage: "plus")
            .labelStyle(.iconOnly)
    }

    private func createInvoice(for clientID: PersistentIdentifier) {
        guard subscription.allowsMutations, selectableClients.contains(where: { $0.id == clientID }) else { return }
        path.append(InvoiceRoute.create(clientID))
    }

    @ViewBuilder
    private var firstInvoiceSections: some View {
        let readyClients = subscription.allowsMutations ? model.readyClients : []
        let onlyClient = readyClients.count == 1 ? selectableClients.first : nil

        Section {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                Text(readyClients.isEmpty ? LocalizedStringKey("No Invoices") : LocalizedStringKey("Ready to Invoice"))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                if let onlyClient {
                    Text("Completed work for \(onlyClient.label(locale: locale))")
                        .foregroundStyle(ColorTokens.textSecondary)
                } else if !readyClients.isEmpty && !selectableClients.isEmpty {
                    Text("Choose a client to create an invoice.")
                        .foregroundStyle(ColorTokens.textSecondary)
                } else if subscription.allowsMutations && readyClients.isEmpty && !model.creationCheckFailed {
                    Text("Complete a visit to create your first invoice.")
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            }
            .listRowInsets(EdgeInsets(top: SpacingTokens.related, leading: 0, bottom: SpacingTokens.related, trailing: 0))

            if let onlyClient {
                Button {
                    createInvoice(for: onlyClient.id)
                } label: {
                    Label("Create Invoice", systemImage: "doc.text")
                        .farrierFlowStandardPrimaryActionLabel()
                }
                .farrierFlowStandardPrimaryAction()
                .listRowInsets(EdgeInsets())
                .accessibilityLabel("Create Invoice for \(onlyClient.label(locale: locale))")
                .accessibilityIdentifier("invoice-empty-create-\(onlyClient.name)")
            } else if readyClients.isEmpty, subscription.allowsMutations,
                      !model.creationCheckFailed, let selectedAppTab {
                Button {
                    selectedAppTab.wrappedValue = .schedule
                } label: {
                    Label("Open Schedule", systemImage: "calendar")
                        .farrierFlowStandardPrimaryActionLabel()
                }
                .farrierFlowStandardPrimaryAction()
                .listRowInsets(EdgeInsets())
                .accessibilityIdentifier("invoice-empty-open-schedule")
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)

        if subscription.allowsMutations, onlyClient == nil, !selectableClients.isEmpty {
            Section {
                ForEach(selectableClients) { client in
                    NavigationLink(value: InvoiceRoute.create(client.id)) {
                        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                            Text(client.name)
                            if let detail = client.detail {
                                Text(verbatim: detail)
                                    .font(.subheadline)
                                    .foregroundStyle(ColorTokens.textSecondary)
                            }
                        }
                        .frame(minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                    }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityLabel("Create Invoice for \(client.label(locale: locale))")
                    .accessibilityIdentifier("invoice-empty-create-\(client.name)")
                }
            }
            .listSectionSpacing(.custom(SpacingTokens.related))
            .listRowBackground(ColorTokens.surface)
        }

        if subscription.allowsMutations, model.creationCheckFailed || hasMatchingClients {
            Section {
                if model.creationCheckFailed {
                    Button("Retry Completed Work Check", action: reloadEligibility)
                } else {
                    StatusNotice(title: Text("Matching Client Names"),
                        message: Text("Add a distinct phone number or email to tell these clients apart before invoicing."),
                        tone: .warning)
                    if let selectedAppTab {
                        Button("Open Clients") { selectedAppTab.wrappedValue = .clients }
                    }
                }
            }
            .listRowBackground(ColorTokens.surface)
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
        reloadArchiveStatus()
    }

    private func reloadHistory() {
        model.loadHistory(in: context, locale: locale, filter: filter)
        reloadArchiveStatus()
    }

    private func reloadEligibility() {
        guard filter == .all else { return }
        model.loadEligibleClients(in: context, locale: locale)
    }

    private func reloadArchiveStatus() {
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
