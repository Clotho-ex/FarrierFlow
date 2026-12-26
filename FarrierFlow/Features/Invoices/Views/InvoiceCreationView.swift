import SwiftData
import SwiftUI

struct InvoiceCreationView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model: InvoiceCreationModel
    @State private var editingClient: Client?
    @FocusState private var isNoteFocused: Bool

    let clientID: PersistentIdentifier
    let showsCancelAction: Bool
    let onGenerated: (PersistentIdentifier) -> Void

    init(
        clientID: PersistentIdentifier,
        initiallySelectedVisitID: PersistentIdentifier? = nil,
        usesVisitRecipientContext: Bool = false,
        showsCancelAction: Bool = false,
        onGenerated: @escaping (PersistentIdentifier) -> Void
    ) {
        self.clientID = clientID
        self.onGenerated = onGenerated
        self.showsCancelAction = showsCancelAction
        _model = State(
            initialValue: InvoiceCreationModel(
                clientID: clientID,
                initiallySelectedVisitID: initiallySelectedVisitID,
                usesVisitRecipientContext: usesVisitRecipientContext
            )
        )
    }

    var body: some View {
        Group {
            switch model.loadState {
            case .loading:
                ProgressView("Loading Invoice…")
            case .failed:
                ScrollView {
                    VStack(spacing: SpacingTokens.related) {
                        StatusNotice(
                            title: Text("Invoice Unavailable"),
                            message: Text("FarrierFlow couldn’t load the completed work for this invoice."),
                            tone: .warning
                        )
                        Button { dismiss() } label: {
                            Text("Close")
                                .farrierFlowStandardPrimaryActionLabel()
                        }
                        .farrierFlowStandardPrimaryAction()
                        .accessibilityIdentifier("invoice-close-unavailable")
                    }
                    .padding(SpacingTokens.standard)
                }
            case .loaded:
                form
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Create Invoice")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneAccessory(isFocused: isNoteFocused, identifier: "invoice-keyboard-done") { isNoteFocused = false }
        .keepFocusedInputVisible(isNoteFocused ? true : nil)
        .toolbar {
            if showsCancelAction, model.loadState != .failed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            if subscription.allowsMutations, model.loadState == .loaded {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: generate) {
                        Label("Generate Invoice", systemImage: "checkmark")
                            .labelStyle(.iconOnly)
                    }
                    .farrierFlowToolbarAction(tint: ColorTokens.success)
                    .disabled(!model.canGenerate)
                    .accessibilityIdentifier("invoice-generate-action")
                }
            }
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .sheet(item: $editingClient, onDismiss: reload) { client in
            ClientEditorView(client: client)
        }
        .task(id: clientID, reload)
    }

    private var selectAllVisitsRow: some View {
        let allSelected = model.areAllVisitsSelected
        let hasSelection = model.draft?.selectedVisitIDs.isEmpty == false
        let symbol = allSelected ? "checkmark.circle.fill" : hasSelection ? "minus.circle.fill" : "circle"
        let status: LocalizedStringKey = allSelected ? "Selected" : hasSelection ? "Some selected" : "Not selected"

        return Toggle(isOn: Binding(
            get: { model.areAllVisitsSelected },
            set: { model.setAllVisitsSelected($0) }
        )) {
            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                Image(systemName: symbol)
                    .font(Typography.recordTitle)
                    .foregroundStyle(hasSelection ? ColorTokens.brandActionText : ColorTokens.textSecondary)
                    .accessibilityHidden(true)
                Text("Select All")
                    .foregroundStyle(ColorTokens.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .accessibilityValue(Text(status))
        .accessibilityIdentifier("invoice-select-all-action")
    }

    private var form: some View {
        Form {
            RecordSection(Text("Client")) {
                Text(model.clientName ?? "")
                    .fontWeight(model.recipient?.detail == nil ? .regular : .semibold)
                if let detail = model.recipient?.detail {
                    Text(verbatim: detail).foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityIdentifier("invoice-recipient-detail")
                }
                if model.recipient?.isAmbiguous == true {
                    StatusNotice(title: Text("Matching Client Names"),
                        message: Text("Add a distinct phone number or email to tell these clients apart before invoicing."),
                        tone: .warning)
                    Button("Edit Client") {
                        editingClient = try? context.existingModel(Client.self, for: clientID)
                    }
                }
            }
            .listRowBackground(ColorTokens.surface)
            Section {
                if model.visitChoices.count > 1 {
                    VStack(spacing: 0) {
                        selectAllVisitsRow
                        Divider()
                    }
                    .listRowSeparator(.hidden, edges: .bottom)
                }
                ForEach(Array(model.visitChoices.enumerated()), id: \.element.id) { index, choice in
                    InvoiceVisitSelectionRow(
                        choice: choice,
                        isSelected: model.draft?.selectedVisitIDs.contains(choice.id) == true
                    ) {
                        model.toggleVisit(choice.id)
                    }
                    .accessibilityIdentifier("invoice-visit-choice-\(index)")
                    .listRowSeparator(index == 0 && model.visitChoices.count > 1 ? .hidden : .automatic, edges: .top)
                }
                if model.visitChoices.isEmpty {
                    Text("No completed, uninvoiced work is available for this client.")
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            } header: {
                Text("Completed Visits").recordSectionHeading()
            } footer: {
                if !model.visitChoices.isEmpty {
                    Text("Each subtotal covers this client’s uninvoiced work on that visit.")
                }
            }
            .listRowBackground(ColorTokens.surface)
            RecordSection(Text("Selection Summary")) {
                VStack(alignment: .leading, spacing: SpacingTokens.related) {
                    LabeledContent("Visits") {
                        Text(model.selectionSummary?.visitCount ?? 0, format: .number)
                            .rollingStateText(value: model.selectionSummary?.visitCount ?? 0)
                            .monospacedDigit()
                    }
                    .accessibilityIdentifier("invoice-selection-visit-count")
                    LabeledContent("Recorded Services") {
                        Text(model.selectionSummary?.recordedServiceCount ?? 0, format: .number)
                            .rollingStateText(value: model.selectionSummary?.recordedServiceCount ?? 0)
                            .monospacedDigit()
                    }
                    .accessibilityIdentifier("invoice-selection-service-count")
                    Divider()
                    LabeledContent("Total") {
                        Text(selectionTotal)
                            .rollingStateText(value: selectionTotal)
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    .accessibilityIdentifier("invoice-selection-total")
                }
            }
            .listRowBackground(ColorTokens.surface)
            if !model.hasValidBusinessProfile {
                RecordSection(Text("Finish Business Setup")) {
                    RecordNavigationLink {
                        BusinessProfileEditorView(onSaved: reload)
                    } label: {
                        Label("Set Up My Business", systemImage: "person.text.rectangle")
                    }
                    Text("Add a business or farrier name before generating an invoice.")
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .listRowBackground(ColorTokens.surface)
            }
            if let draft = model.draft {
                RecordSection(Text("Invoice")) {
                    DatePicker(
                        "Invoice Date",
                        selection: Binding(
                            get: { model.draft?.invoiceDate ?? draft.invoiceDate },
                            set: { model.updateInvoiceDate($0) }
                        ),
                        displayedComponents: .date
                    )
                    .accessibilityIdentifier("invoice-date-picker")
                    Toggle("Add Due Date", isOn: dueDateEnabled)
                        .accessibilityIdentifier("invoice-add-due-date")
                    if model.draft?.dueDate != nil {
                        DatePicker("Due Date", selection: dueDateBinding, displayedComponents: .date)
                            .accessibilityIdentifier("invoice-due-date-picker")
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .listRowBackground(ColorTokens.surface)
                RecordSection(Text("Note")) {
                    TextField(
                        "Invoice Note",
                        text: draftBinding(\.note, fallback: draft.note),
                        axis: .vertical
                    )
                        .lineLimit(3...6)
                        .focused($isNoteFocused)
                        .inputLimit(draftBinding(\.note, fallback: draft.note), maximum: InputLimits.notes)
                        .focusedInputAnchor(true)
                }
                .listRowBackground(ColorTokens.surface)
            }
        }
        .farrierFlowScrollBackground()
        .disabled(!subscription.allowsMutations)
        .scrollDismissesKeyboard(.interactively)
    }

    private func draftBinding<Value>(
        _ keyPath: WritableKeyPath<InvoiceCreationDraft, Value>,
        fallback: Value
    ) -> Binding<Value> {
        return Binding(
            get: { model.draft?[keyPath: keyPath] ?? fallback },
            set: { value in
                guard var draft = model.draft else { return }
                draft[keyPath: keyPath] = value
                model.draft = draft
            }
        )
    }

    private var dueDateEnabled: Binding<Bool> {
        Binding(
            get: { model.draft?.dueDate != nil },
            set: { isEnabled in
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                    model.setDueDateEnabled(isEnabled)
                }
            }
        )
    }

    private var dueDateBinding: Binding<Date> {
        Binding(
            get: { model.draft?.dueDate ?? model.draft?.invoiceDate ?? .now },
            set: { model.updateDueDate($0) }
        )
    }

    private func generate() {
        guard subscription.allowsMutations else { return }
        guard let invoiceID = model.generate(
            in: context,
            locale: locale,
            analyticsClient: analyticsClient
        ) else { return }
        ActionCompletionFeedback.play()
        onGenerated(invoiceID)
    }

    private var selectionTotal: String {
        guard let summary = model.selectionSummary else {
            return String(localized: "No selection", locale: locale)
        }
        return MoneyFormatter.currency(
            minorUnits: summary.totalMinorUnits,
            currencyCode: summary.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

    private func reload() {
        model.load(in: context, locale: locale)
    }
}
