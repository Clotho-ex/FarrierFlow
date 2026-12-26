import SwiftData
import SwiftUI

struct ClientEditorView: View {
    private enum ClientField: Hashable {
        case name
        case phone
        case email
        case notes
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model: ClientEditorModel
    @State private var dismissalBaseline: ClientDraft?
    @State private var showsDiscardConfirmation = false
    @FocusState private var focusedField: ClientField?
    private let createdClientID: Binding<PersistentIdentifier?>?

    init(
        client: Client? = nil,
        createdClientID: Binding<PersistentIdentifier?>? = nil
    ) {
        _model = State(initialValue: ClientEditorModel(client: client))
        self.createdClientID = createdClientID
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    labeledField("Client Name") {
                        TextField(
                            "Client Name",
                            text: $model.draft.name,
                            prompt: Text("Add client name")
                                .foregroundStyle(ColorTokens.textSecondary)
                        )
                        .foregroundStyle(focusedField == .name ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                        .textContentType(.name)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .name)
                        .onSubmit { focusedField = .phone }
                        .accessibilityLabel("Client Name")
                        .accessibilityIdentifier("client-name-field")
                        .inputLimit($model.draft.name, maximum: InputLimits.name)
                    }
                    .focusedInputAnchor(ClientField.name)

                    labeledField("Phone") {
                        TextField(
                            "Phone",
                            text: $model.draft.phone,
                            prompt: Text("Add phone")
                                .foregroundStyle(ColorTokens.textSecondary)
                        )
                        .foregroundStyle(focusedField == .phone ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                        .textContentType(.telephoneNumber)
                        .keyboardType(.phonePad)
                        .focused($focusedField, equals: .phone)
                        .accessibilityLabel("Phone")
                        .accessibilityHint("Include + and country code for international numbers.")
                        .accessibilityIdentifier("client-phone-field")
                        .inputLimit($model.draft.phone, maximum: InputLimits.phone, rejectOverflow: true)
                        if focusedField == .phone, dismissalBaseline?.phone.isEmpty != false {
                            Text("Include + and country code for international numbers.")
                                .font(.footnote)
                                .foregroundStyle(ColorTokens.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                        }
                    }
                    .focusedInputAnchor(ClientField.phone)

                    labeledField("Email") {
                        TextField(
                            "Email",
                            text: $model.draft.email,
                            prompt: Text("Add email")
                                .foregroundStyle(ColorTokens.textSecondary)
                        )
                        .foregroundStyle(focusedField == .email ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: .email)
                        .onSubmit { focusedField = .notes }
                        .accessibilityLabel("Email")
                        .accessibilityIdentifier("client-email-field")
                        .inputLimit($model.draft.email, maximum: InputLimits.email, rejectOverflow: true)
                        if focusedField != .email, !EmailAddress.isValidOptional(model.draft.email) {
                            Label("Enter a valid email address.", systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(ColorTokens.destructive)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("client-email-error")
                        }
                    }
                    .focusedInputAnchor(ClientField.email)

                    labeledField("Notes") {
                        TextField(
                            "Client Notes",
                            text: $model.draft.notes,
                            prompt: Text("Add notes")
                                .foregroundStyle(ColorTokens.textSecondary),
                            axis: .vertical
                        )
                        .foregroundStyle(focusedField == .notes ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                        .lineLimit(2...5)
                        .submitLabel(.done)
                        .focused($focusedField, equals: .notes)
                        .onSubmit { focusedField = nil }
                        .accessibilityLabel("Client Notes")
                        .accessibilityIdentifier("client-notes-field")
                        .inputLimit($model.draft.notes, maximum: InputLimits.notes)
                    }
                    .focusedInputAnchor(ClientField.notes)
                }
                .listRowBackground(ColorTokens.surface)
            }
            .environment(
                \.defaultMinListRowHeight,
                52
            )
            .farrierFlowScrollBackground()
            .disabled(!subscription.allowsMutations)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(model.clientID == nil ? "New Client" : "Edit Client")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneAccessory(isFocused: focusedField != nil, identifier: "client-keyboard-done") { focusedField = nil }
            .keepFocusedInputVisible(focusedField)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasUnsavedChanges {
                            showsDiscardConfirmation = true
                        } else {
                            dismiss()
                        }
                    }
                        .tint(ColorTokens.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .farrierFlowToolbarAction()
                        .disabled(
                            !subscription.allowsMutations || !model.canSave
                        )
                }
            }
            .onChange(of: focusedField) { previous, _ in
                if previous == .phone { model.formatPhone() }
            }
            .onAppear { if dismissalBaseline == nil { dismissalBaseline = model.draft } }
            .alert(item: $model.alert) {
                Alert(title: Text($0.title), message: Text($0.message))
            }
            .actionConfirmation(
                "Discard Unsaved Changes?", isPresented: $showsDiscardConfirmation,
                actionTitle: "Discard", role: .destructive
            ) {
                dismiss()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(hasUnsavedChanges)
    }

    private var hasUnsavedChanges: Bool {
        dismissalBaseline.map { $0 != model.draft } ?? false
    }

    private func labeledField<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(ColorTokens.textPrimary)
                .accessibilityHidden(true)
            content()
                .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        guard subscription.allowsMutations else { return }
        if let id = model.save(
            in: context,
            analyticsClient: analyticsClient
        ) {
            ActionCompletionFeedback.play()
            createdClientID?.wrappedValue = id
            dismiss()
        }
    }
}
