import SwiftData
import SwiftUI

struct ServiceEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model: ServiceEditorModel
    @State private var dismissalBaseline: ServiceDraft?
    @State private var inputID = UUID()
    @FocusState private var focusedField: ServiceFormFields.Field?
    private let createdServiceID: Binding<PersistentIdentifier?>?

    init(
        service: Service? = nil,
        createdServiceID: Binding<PersistentIdentifier?>? = nil
    ) {
        _model = State(initialValue: ServiceEditorModel(service: service))
        self.createdServiceID = createdServiceID
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ServiceFormFields(draft: $model.draft, inputID: inputID, focusedField: $focusedField)
                }
                .listRowBackground(ColorTokens.surface)
            }
            .farrierFlowScrollBackground()
            .scrollDismissesKeyboard(.interactively)
            .disabled(!subscription.allowsMutations)
            .navigationTitle(model.serviceID == nil ? "New Service" : "Edit Service")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneAccessory(isFocused: focusedField != nil, identifier: "service-keyboard-done") { focusedField = nil }
            .keepFocusedInputVisible(focusedField)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(ColorTokens.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard subscription.allowsMutations else { return }
                        if let id = model.save(
                            in: context,
                            analyticsClient: analyticsClient
                        ) {
                            ActionCompletionFeedback.play()
                            createdServiceID?.wrappedValue = id
                            dismiss()
                        }
                    }
                    .farrierFlowToolbarAction()
                    .disabled(!subscription.allowsMutations || !model.canSave)
                }
            }
            .alert(item: $model.alert) {
                Alert(title: Text($0.title), message: Text($0.message))
            }
            .task {
                model.loadBusinessCurrency(in: context)
                if dismissalBaseline == nil { dismissalBaseline = model.draft }
            }
        }
        .interactiveDismissDisabled(dismissalBaseline.map { $0 != model.draft } ?? false)
    }
}

struct ServiceFormFields: View {
    enum Field: Hashable { case name(UUID), price(UUID) }
    @Environment(\.locale) private var locale
    @Binding var draft: ServiceDraft
    let inputID: UUID
    @FocusState.Binding var focusedField: Field?

    var body: some View {
        Group {
            field("Name") {
                TextField("Name", text: $draft.name)
                    .textInputAutocapitalization(.words)
                    .focused($focusedField, equals: .name(inputID))
                    .submitLabel(.next)
                    .onSubmit { focusedField = .price(inputID) }
                    .accessibilityIdentifier("service-name-field")
                    .inputLimit($draft.name, maximum: InputLimits.name)
            }
            .focusedInputAnchor(Field.name(inputID))

            field("Default Price") {
                HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                    TextField("Default Price", text: $draft.priceInput)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .price(inputID))
                        .accessibilityHint(priceHint)
                        .accessibilityIdentifier("service-price-field")
                        .inputLimit($draft.priceInput, maximum: InputLimits.price, rejectOverflow: true)
                    Text(verbatim: draft.currencyCode)
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityHidden(true)
                }
                priceFeedback
            }
            .focusedInputAnchor(Field.price(inputID))
        }
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            content()
        }
        .frame(minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
    }

    @ViewBuilder
    private var priceFeedback: some View {
        if !draft.priceInput.isEmpty,
           (try? MoneyInputParser.parse(draft.priceInput, currencyCode: draft.currencyCode, locale: locale)) == nil {
            Text("Enter a valid amount in \(currencyLabel).")
                .font(.footnote)
                .foregroundStyle(ColorTokens.destructive)
        } else if focusedField == .price(inputID) {
            priceHint
                .font(.footnote)
                .foregroundStyle(ColorTokens.textSecondary)
                .accessibilityHidden(true)
        }
    }

    private var priceHint: Text {
        Text("Enter an amount in \(currencyLabel) with up to two decimal places.")
    }

    private var currencyLabel: String {
        guard let currency = BusinessCurrency(rawValue: draft.currencyCode) else {
            return draft.currencyCode
        }
        return "\(currency.localizedName(in: locale)) (\(currency.rawValue))"
    }
}
