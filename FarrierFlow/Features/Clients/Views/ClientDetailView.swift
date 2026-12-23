import SwiftData
import SwiftUI

struct ClientDetailView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model = ClientDetailModel()
    @State private var sharing = ClientSharingModel()
    @State private var showsEditor = false
    @State private var showsHorseEditor = false
    @State private var showsDeleteConfirmation = false

    let clientID: PersistentIdentifier

    var body: some View {
        Group {
            if let client = model.client {
                List {
                    contactSection(for: client)

                    Section {
                        NavigationLink(value: ClientSharingRoute(clientID: clientID)) {
                            Label {
                                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                                    Text("Client Sharing")
                                    Text(sharing.statusTitle).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                                }
                            } icon: { Image(systemName: "person.crop.circle.badge.checkmark") }
                        }
                        .navigationLinkIndicatorVisibility(.visible)
                        .accessibilityIdentifier("client-sharing-open")
                    }.listRowBackground(ColorTokens.surface)

                    Section {
                        if client.horses.isEmpty {
                            Label(
                                "No horses yet",
                                systemImage: "figure.equestrian.sports"
                            )
                            .foregroundStyle(ColorTokens.textSecondary)
                        } else {
                            ForEach(
                                client.horses.sorted {
                                    $0.name.localizedStandardCompare($1.name) == .orderedAscending
                                },
                                id: \.id
                            ) { horse in
                                NavigationLink(value: ClientRoute.horse(horse.id)) {
                                    HorseRow(
                                        horse: horse,
                                        context: .clientDetail
                                    )
                                }
                                .navigationLinkIndicatorVisibility(.visible)
                            }
                        }
                    } header: {
                        horsesSectionHeader
                        .textCase(nil)
                    }
                    .listRowBackground(ColorTokens.surface)

                    if !model.invoices.isEmpty {
                        Section {
                            ForEach(model.invoices) { invoice in
                                NavigationLink(value: InvoiceRoute.detail(invoice.id)) {
                                    InvoiceRow(
                                        summary: invoice,
                                        showsClientName: false
                                    )
                                }
                                .navigationLinkIndicatorVisibility(.visible)
                                .accessibilityIdentifier("client-invoice-\(invoice.number)")
                            }
                        } header: {
                            Text("Invoices").recordSectionHeading()
                                .textCase(nil)
                        }
                        .listRowBackground(ColorTokens.surface)
                    }

                    if model.hasInvoiceableWork, subscription.allowsMutations {
                        RecordSection(Text("Ready to Invoice")) {
                            NavigationLink(value: InvoiceRoute.create(clientID)) {
                                Label("Create Invoice", systemImage: "doc.badge.plus")
                            }
                            .navigationLinkIndicatorVisibility(.visible)
                            .accessibilityIdentifier("client-create-invoice-action")
                        }
                        .listRowBackground(ColorTokens.surface)
                    }
                }
                .listSectionSpacing(.custom(SpacingTokens.standard))
                .farrierFlowScrollBackground()
                .navigationDestination(for: ClientSharingRoute.self) { route in ClientSharingView(clientID: route.clientID) }
                .navigationTitle(client.name)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    if subscription.allowsMutations {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button("Edit", systemImage: "pencil") { showsEditor = true }
                                .labelStyle(.iconOnly)
                                .farrierFlowToolbarAction()
                                .accessibilityIdentifier("client-edit-action")
                            Button("Delete Client", systemImage: "trash", role: .destructive) {
                                showsDeleteConfirmation = true
                            }
                            .labelStyle(.iconOnly)
                            .farrierFlowToolbarAction(tint: ColorTokens.destructive)
                            .accessibilityIdentifier("client-delete-action")
                        }
                    }
                }
                .sheet(isPresented: $showsEditor, onDismiss: reload) {
                    ClientEditorDestination(clientID: client.id)
                }
                .sheet(isPresented: $showsHorseEditor, onDismiss: reload) {
                    HorseEditorView(preselectedClientID: clientID)
                }
                .recordDeletionConfirmation(
                    .client(clientID), isPresented: $showsDeleteConfirmation,
                    title: "Delete Client?",
                    accessibilityPrefix: "client-delete", alert: $model.alert
                ) { dismiss() }
            } else {
                ContentUnavailableView("Client Unavailable", systemImage: "exclamationmark.circle")
            }
        }
        .onAppear(perform: reload)
        .task { await sharing.load(clientID, in: context.container, backup: backupSync) }
        .onChange(of: backupSync?.accountState) { _, _ in
            Task { await sharing.load(clientID, in: context.container, backup: backupSync) }
        }
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in
            Task { await sharing.load(clientID, in: context.container, backup: backupSync) }
        }
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
    }

    private func reload() {
        model.load(id: clientID, in: ModelContext(context.container))
    }

    @ViewBuilder
    private func contactSection(for client: ClientDetailSnapshot) -> some View {
        let phone = client.phone.flatMap(ClientContactURL.phone)
        let email = client.email.flatMap(ClientContactURL.email)
        let hasContactAction = phone != nil || email != nil
        if hasContactAction || client.notes != nil || subscription.allowsMutations {
            RecordSection(Text("Contact")) {
                if hasContactAction {
                    ViewThatFits(in: .horizontal) {
                        EqualWidthContactActions(spacing: SpacingTokens.compact) {
                            contactButtons(for: client.name, phone: phone, email: email, keepsSingleLine: true)
                        }
                        VStack(spacing: SpacingTokens.compact) {
                            contactButtons(for: client.name, phone: phone, email: email, keepsSingleLine: false)
                        }
                    }
                }
                if let notes = client.notes {
                    RecordDetailField("Notes") {
                        Text(verbatim: notes)
                            .lineSpacing(3)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("client-notes")
                } else if !hasContactAction, subscription.allowsMutations {
                    Button("Add Contact Details", systemImage: "person.crop.circle.badge.plus") {
                        showsEditor = true
                    }
                }
            }
            .listRowBackground(ColorTokens.surface)
        }
    }

    @ViewBuilder
    private func contactButtons(for name: String, phone: URL?, email: URL?, keepsSingleLine: Bool) -> some View {
        contactButton(
            "Call", url: phone, accessibilityTitle: "Call \(name)", keepsSingleLine: keepsSingleLine,
            foreground: ColorTokens.success, background: ColorTokens.successTint
        )
        .accessibilityIdentifier("client-phone-information")
        contactButton(
            "Email", url: email, accessibilityTitle: "Email \(name)", keepsSingleLine: keepsSingleLine,
            foreground: .black, background: colorScheme == .dark ? Color(white: 0.88) : .white
        )
        .accessibilityIdentifier("client-email-information")
    }

    private func contactButton(
        _ title: LocalizedStringKey, url: URL?, accessibilityTitle: LocalizedStringKey, keepsSingleLine: Bool,
        foreground: Color, background: Color
    ) -> some View {
        Button {
            if let url { openURL(url) }
        } label: {
            Text(title)
                .fixedSize(horizontal: keepsSingleLine, vertical: true)
                .farrierFlowStandardPrimaryActionLabel()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.regular)
        .tint(background)
        .foregroundStyle(url == nil ? ColorTokens.textSecondary : foreground)
        .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
        .contentShape(Rectangle())
        .disabled(url == nil)
        .accessibilityLabel(accessibilityTitle)
    }

    @ViewBuilder
    private var horsesSectionHeader: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text("Horses").recordSectionHeading()
                addHorseButton
            }
        } else {
            HStack(spacing: SpacingTokens.compact) {
                Text("Horses").recordSectionHeading()
                Spacer(minLength: SpacingTokens.compact)
                addHorseButton
            }
        }
    }

    @ViewBuilder
    private var addHorseButton: some View {
        if subscription.allowsMutations {
            Button("Add Horse", systemImage: "plus") {
                showsHorseEditor = true
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: SpacingTokens.minimumTouchTarget)
        }
    }
}

private nonisolated struct EqualWidthContactActions: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let idealButtonWidth = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        // Every button must fit at the wider button’s ideal width before choosing the horizontal layout.
        let idealWidth = idealButtonWidth * CGFloat(subviews.count) + totalSpacing(for: subviews)
        let availableWidth = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? idealWidth
        let width = max(idealWidth, availableWidth)
        let buttonProposal = ProposedViewSize(width: buttonWidth(in: width, for: subviews), height: nil)
        let height = subviews.map { $0.sizeThatFits(buttonProposal).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let width = buttonWidth(in: bounds.width, for: subviews)
        let buttonProposal = ProposedViewSize(width: width, height: nil)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(index) * (width + spacing) + width / 2, y: bounds.midY),
                anchor: .center,
                proposal: buttonProposal
            )
        }
    }

    private func totalSpacing(for subviews: Subviews) -> CGFloat {
        spacing * CGFloat(max(0, subviews.count - 1))
    }

    private func buttonWidth(in width: CGFloat, for subviews: Subviews) -> CGFloat {
        max(0, width - totalSpacing(for: subviews)) / CGFloat(subviews.count)
    }
}

private struct ClientEditorDestination: View {
    @Environment(\.modelContext) private var context

    let clientID: PersistentIdentifier

    var body: some View {
        if let record = try? context.existingModel(Client.self, for: clientID) {
            ClientEditorView(client: record)
        } else {
            ContentUnavailableView(
                "Client Unavailable",
                systemImage: "exclamationmark.circle"
            )
        }
    }
}
