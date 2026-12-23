import SwiftData
import SwiftUI

private enum BusinessProfileLayout {
    static let subtitleGap: CGFloat = 4
    static let rowGap: CGFloat = 8
    static let contentGap: CGFloat = 12
    static let sectionGap = SpacingTokens.standard
    static let symbolSide: CGFloat = 24
    static let rowMinimumHeight = SpacingTokens.minimumTouchTarget
}

struct BusinessProfileEditorView: View {
    enum Mode: Equatable {
        case full
        case identity
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model = BusinessProfileEditorModel()
    @State private var identityContinueFeedbackTrigger = 0
    @State private var pendingSetupServiceRemoval: UUID?
    @FocusState private var focusedField: Field?
    @FocusState private var focusedServiceField: ServiceFormFields.Field?

    private let onSaved: (() -> Void)?
    private let mode: Mode

    init(mode: Mode = .full, onSaved: (() -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved
    }

    var body: some View {
        Group {
            switch model.loadState {
            case .loading:
                ProgressView("Loading Business Profile…")
            case .loaded:
                editor
            case .failed:
                ContentUnavailableView {
                    Label(
                        "Business Profile Unavailable",
                        systemImage: "exclamationmark.circle"
                    )
                } description: {
                    Text(
                        "FarrierFlow couldn’t load your business profile. Try again."
                    )
                } actions: {
                    Button("Retry") {
                        model.load(in: context)
                    }
                }
            }
        }
        .onChange(of: focusedField) { previous, _ in
            if previous == .phone { model.formatPhone() }
        }
        .navigationTitle(mode == .identity ? "Your Business" : "Business Profile")
        .toolbarTitleDisplayMode(.inline)
        .toolbarVisibility(mode == .full ? .hidden : .automatic, for: .tabBar)
        .keyboardDoneAccessory(isFocused: (mode == .full && focusedField != nil) || focusedServiceField != nil, identifier: "business-keyboard-done") {
            focusedField = nil
            focusedServiceField = nil
        }
        .keepFocusedInputVisible(focusedField)
        .keepFocusedInputVisible(focusedServiceField)
        .toolbar {
            if allowsEditing,
               model.loadState == .loaded,
               mode == .full {
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .identity ? "Continue" : "Save", action: save)
                        .farrierFlowToolbarAction()
                        .disabled(!model.canSave)
                        .accessibilityIdentifier("business-profile-save-action")
                }
            }
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .alert("Remove Service?", isPresented: Binding(
            get: { pendingSetupServiceRemoval != nil },
            set: { if !$0 { pendingSetupServiceRemoval = nil } }
        ), presenting: pendingSetupServiceRemoval) { id in
            Button("Remove", role: .destructive) {
                model.setupServices.removeAll { $0.id == id }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Unsaved service details will be lost.")
        }
        .task {
            if model.loadState != .loaded { model.load(in: context, locale: locale) }
            else { model.refreshCurrencyLock(in: context) }
            if mode == .identity {
                await Task.yield()
                focusedField = .name
            }
        }
    }

    private var setupServices: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.standard) {
            Text("What services do you offer?")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Add your services and prices now, or later in Business Profile.")
                .font(.footnote)
                .foregroundStyle(ColorTokens.textSecondary)
            ForEach($model.setupServices) { $entry in
                VStack(alignment: .leading, spacing: SpacingTokens.related) {
                    ServiceFormFields(draft: $entry.service, inputID: entry.id, focusedField: $focusedServiceField)
                        .textFieldStyle(.roundedBorder)
                    Button(role: .destructive) {
                        focusedServiceField = nil
                        pendingSetupServiceRemoval = entry.id
                    } label: {
                        Text("Remove Service")
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("business-setup-remove-service-\(entry.id)")
                }
                Divider()
            }
            Button {
                focusedField = nil
                model.addSetupService()
            } label: {
                Label("Add Service", systemImage: "plus")
                    .frame(minHeight: 32, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .frame(minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .accessibilityIdentifier("business-setup-add-service")
            if !model.setupServicesAreValid {
                Text("Enter a name and valid price for each service, or remove it to continue.")
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: model.draft.currencyCode) { model.synchronizeServiceCurrency() }
    }

    @ViewBuilder
    private var editor: some View {
        switch mode {
        case .full:
            fullForm
        case .identity:
            identityEditor
        }
    }

    private var identityEditor: some View {
        OnboardingPinnedTitleScrollView("Your Business") {
            VStack(spacing: SpacingTokens.generous) {
                OnboardingHeroTitle(title: "Your Business")
                identityGroup
                if model.draft.name.isEmpty, model.setupServices.isEmpty {
                    DemoDataButton {
                        focusedField = nil
                        onSaved?()
                    }
                }
                setupServices
            }
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .onboardingEntrance()
        }
        .accessibilityIdentifier("onboarding-business")
        .scrollDismissesKeyboard(.interactively)
        .defaultFocus($focusedField, .name)
        .safeAreaInset(edge: .bottom) {
            Button(action: continueFromIdentitySetup) {
                Text("Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .farrierFlowPrimaryAction()
            .controlSize(.large)
            .disabled(!canSaveCurrentMode)
            .accessibilityIdentifier("business-profile-save-action")
            .sensoryFeedback(
                .impact(weight: .medium),
                trigger: identityContinueFeedbackTrigger
            )
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .tint(ColorTokens.brandActionText)
    }

    private var identityGroup: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                labeledField("Business name") {
                    TextField(
                        "Business name",
                        text: $model.draft.name,
                        prompt: Text("Add business name").foregroundStyle(ColorTokens.textSecondary)
                    )
                    .textFieldStyle(.plain)
                    .frame(minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                    .textContentType(.organizationName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($focusedField, equals: .name)
                    .onSubmit(continueFromIdentitySetup)
                    .accessibilityLabel("Business name")
                    .accessibilityIdentifier("business-profile-name-field")
                    .inputLimit($model.draft.name, maximum: InputLimits.name)
                    .focusedInputAnchor(Field.name)
                    .accessibilityHint("Required. Use letters, numbers, and spaces only.")
                }

                if let identityNameErrorMessage {
                    Label(
                        identityNameErrorMessage,
                        systemImage: "exclamationmark.circle.fill"
                    )
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.destructive)
                    .accessibilityIdentifier("business-profile-name-error")
                }

                Text("Appears on invoices. You can change it later.")
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("onboarding-business-introduction")
            }

            Divider()

            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                labeledField("Business currency") { identityCurrencyControl }
                Text("Used for services, invoices, payments, PDFs, and exports. Confirm it before adding your first service.")
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SpacingTokens.standard)
        .background(ColorTokens.surface, in: .rect(cornerRadius: SpacingTokens.section))
    }

    private func continueFromIdentitySetup() {
        guard canSaveCurrentMode else { return }
        identityContinueFeedbackTrigger += 1
        save()
    }

    private var fullForm: some View {
        Form {
            if !allowsEditing {
                Section {
                    readOnlyNotice
                }
                .listRowBackground(ColorTokens.surface)
            }

            Section {
                VStack(alignment: .leading, spacing: BusinessProfileLayout.subtitleGap) {
                    labeledField("Business or farrier name") {
                        TextField(
                            "Business or farrier name",
                            text: $model.draft.name,
                            prompt: Text("Add business name")
                                .foregroundStyle(ColorTokens.textSecondary)
                        )
                        .foregroundStyle(ColorTokens.textPrimary)
                        .textContentType(.organizationName)

                        .textInputAutocapitalization(.words)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .name)
                        .onSubmit {
                            focusedField = .phone
                        }
                        .accessibilityLabel("Business or farrier name")
                        .accessibilityIdentifier("business-profile-name-field")
                        .inputLimit($model.draft.name, maximum: InputLimits.name)
                        .accessibilityHint("Required. Used on future invoices.")
                        .disabled(!allowsEditing)
                    }
                    .focusedInputAnchor(Field.name)

                    if allowsEditing,
                       !model.draft.name.isEmpty,
                       TextNormalization.required(model.draft.name) == nil {
                        Label(
                            "Enter a business or farrier name.",
                            systemImage: "exclamationmark.circle"
                        )
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.destructive)
                        .accessibilityIdentifier("business-profile-name-error")
                    }
                }

            } header: {
                Text("Business Details").recordSectionHeading()
            }
            .listRowBackground(ColorTokens.surface)

            Section {
                fullFormCurrencyControl
            } header: {
                Text("Currency").recordSectionHeading()
            }
            .listRowBackground(ColorTokens.surface)

            Section {
                labeledField("Phone") {
                    TextField(
                        "Phone",
                        text: $model.draft.phone,
                        prompt: Text("Add phone")
                            .foregroundStyle(ColorTokens.textSecondary)
                    )
                    .foregroundStyle(ColorTokens.textPrimary)
                    .textContentType(.telephoneNumber)
                    .keyboardType(.phonePad)
                    .focused($focusedField, equals: .phone)
                    .accessibilityLabel("Phone")
                    .accessibilityHint("Include + and country code for international numbers.")
                    .accessibilityIdentifier("business-profile-phone-field")
                    .disabled(!allowsEditing)
                    .inputLimit($model.draft.phone, maximum: InputLimits.phone, rejectOverflow: true)
                    if focusedField == .phone {
                        Text("Include + and country code for international numbers.")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                }
                .focusedInputAnchor(Field.phone)

                labeledField("Email") {
                    TextField(
                        "Email",
                        text: $model.draft.email,
                        prompt: Text("Add email")
                            .foregroundStyle(ColorTokens.textSecondary)
                    )
                    .foregroundStyle(ColorTokens.textPrimary)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focusedField, equals: .email)
                    .onSubmit {
                        focusedField = .address
                    }
                    .accessibilityLabel("Email")
                    .accessibilityIdentifier("business-profile-email-field")
                    .disabled(!allowsEditing)
                    .inputLimit($model.draft.email, maximum: InputLimits.email, rejectOverflow: true)
                    if focusedField != .email, !EmailAddress.isValidOptional(model.draft.email) {
                        Label("Enter a valid email address.", systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("business-profile-email-error")
                    }
                }
                .focusedInputAnchor(Field.email)

                labeledField("Address") {
                    TextField(
                        "Address",
                        text: $model.draft.address,
                        prompt: Text("Add address")
                            .foregroundStyle(ColorTokens.textSecondary),
                        axis: .vertical
                    )
                    .foregroundStyle(ColorTokens.textPrimary)
                    .textContentType(.fullStreetAddress)
                    .lineLimit(1...4)
                    .focused($focusedField, equals: .address)
                    .accessibilityLabel("Address")
                    .accessibilityIdentifier("business-profile-address-field")
                    .inputLimit($model.draft.address, maximum: InputLimits.address)
                    .disabled(!allowsEditing)
                }
                .focusedInputAnchor(Field.address)
            } header: {
                Text("Contact Information").recordSectionHeading()
            } footer: {
                Text("Optional business contact details.")
            }
            .listRowBackground(ColorTokens.surface)

            Section {
                NavigationLink(value: ServiceRoute.list) {
                    Text("Services")
                }
                .navigationLinkIndicatorVisibility(.visible)
                .disabled(!model.canOpenServiceCatalog)
                .accessibilityIdentifier("business-profile-services")
            } footer: {
                if model.canOpenServiceCatalog {
                    Text("Manage the services and prices you offer.")
                } else {
                    Text("Save your business currency before adding services.")
                }
            }
            .listRowBackground(ColorTokens.surface)

            Section {
                Picker(
                    "Due Date Suggestion",
                    selection: Binding(
                        get: { model.draft.defaultInvoiceDueDays ?? InvoiceDateRules.standardDueDays },
                        set: { model.draft.defaultInvoiceDueDays = $0 }
                    )
                ) {
                    ForEach([7, 14, 30], id: \.self) { days in
                        Text("\(days) days").tag(days)
                    }
                }
                .tint(ColorTokens.brandActionText)
                .disabled(!allowsEditing)

                Picker(
                    "Appointment Duration",
                    selection: $model.draft.defaultAppointmentDurationMinutes
                ) {
                    Text("No Default").tag(Int?.none)
                    ForEach([30, 45, 60, 90, 120], id: \.self) { minutes in
                        Text("\(minutes) minutes").tag(Int?.some(minutes))
                    }
                }
                .tint(ColorTokens.brandActionText)
                .disabled(!allowsEditing)

                labeledField("Default Invoice Note") {
                    TextField(
                        "Default Invoice Note",
                        text: $model.draft.defaultInvoiceNote,
                        prompt: Text("Add default note")
                            .foregroundStyle(ColorTokens.brandActionText),
                        axis: .vertical
                    )
                    .foregroundStyle(ColorTokens.textPrimary)
                    .lineLimit(2...6)
                    .focused($focusedField, equals: .defaultInvoiceNote)
                    .accessibilityLabel("Default Invoice Note")
                    .accessibilityHint("Used on future invoices.")
                    .accessibilityIdentifier(
                        "business-profile-default-invoice-note-field"
                    )
                    .inputLimit($model.draft.defaultInvoiceNote, maximum: InputLimits.notes)
                    .disabled(!allowsEditing)
                }
                .focusedInputAnchor(Field.defaultInvoiceNote)
            } header: {
                Text("Appointment & Invoice Defaults").recordSectionHeading()
            } footer: {
                Text("The due date suggestion is used when you turn on Add Due Date in an invoice.")
            }
            .listRowBackground(ColorTokens.surface)
        }
        .listSectionSpacing(.custom(BusinessProfileLayout.sectionGap))
        .environment(
            \.defaultMinListRowHeight,
            BusinessProfileLayout.rowMinimumHeight
        )
        .farrierFlowScrollBackground()
        .scrollDismissesKeyboard(.interactively)
    }

    private var readOnlyNotice: some View {
        HStack(alignment: .top, spacing: BusinessProfileLayout.contentGap) {
            Image(systemName: subscription.access == .unavailable ? "wifi.exclamationmark" : "lock")
                .font(.title3.weight(.semibold))
                .foregroundStyle(ColorTokens.textSecondary)
                .frame(
                    width: BusinessProfileLayout.symbolSide,
                    height: BusinessProfileLayout.symbolSide
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: BusinessProfileLayout.subtitleGap) {
                Text("Read Only")
                    .font(.headline)
                    .foregroundStyle(ColorTokens.textPrimary)
                Text(readOnlyMessage)
                    .font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("business-profile-read-only-notice")
    }

    private var readOnlyMessage: LocalizedStringKey {
        if subscription.access == .unavailable {
            return "Subscription status couldn’t be verified. Your saved business details remain available."
        }
        return "Your saved business details remain available. Subscribe to make changes."
    }

    private func labeledField<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: BusinessProfileLayout.subtitleGap) {
            Text(title)
                .font(.caption)
                .foregroundStyle(ColorTokens.textSecondary)
                .accessibilityHidden(true)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func save() {
        guard allowsEditing else { return }
        if mode == .identity {
            guard let name = try? OnboardingBusinessNameRules.validated(
                model.draft.name
            ) else {
                return
            }
            model.draft.name = name
        }
        guard model.save(in: context) else {
            return
        }

        focusedField = nil
        onSaved?()
        if mode == .full {
            dismiss()
        }
    }

    private var allowsEditing: Bool {
        mode == .identity || subscription.allowsMutations
    }

    @ViewBuilder
    private var fullFormCurrencyControl: some View {
        if model.isCurrencyLocked {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                Label {
                    Text(verbatim: currencyLabel(for: model.draft.currencyCode))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock.fill")
                        .accessibilityHidden(true)
                }
                Text("Locked because services or financial records use this currency.")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(ColorTokens.textSecondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("business-profile-currency-locked")
        } else {
            currencyPicker
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(ColorTokens.brandActionText)
                .disabled(!allowsEditing)
                .accessibilityLabel("Currency")
                .accessibilityIdentifier("business-profile-currency-picker")
                .accessibilityHint("Choose the currency used for business amounts.")
        }
    }

    @ViewBuilder
    private var identityCurrencyControl: some View {
        if model.isCurrencyLocked {
            RecordDetailField(
                "Business Currency",
                value: currencyLabel(for: model.draft.currencyCode)
            )
            .accessibilityIdentifier("business-profile-currency-locked")
        } else {
            Menu {
                currencyPicker
            } label: {
                HStack(spacing: SpacingTokens.related) {
                    Text(verbatim: currencyLabel(for: model.draft.currencyCode))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
            .menuStyle(.button)
            .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
            .accessibilityLabel("Business currency, \(currencyLabel(for: model.draft.currencyCode))")
            .accessibilityIdentifier("business-profile-currency-picker")
            .accessibilityHint("Choose the currency used for business amounts.")
        }
    }

    private var currencyPicker: some View {
        Picker("Business currency", selection: $model.draft.currencyCode) {
            ForEach(BusinessCurrency.allCases) { currency in
                Text(currencyLabel(for: currency.rawValue))
                    .tag(currency.rawValue)
            }
        }
    }

    private func currencyLabel(for currencyCode: String) -> String {
        guard let currency = BusinessCurrency(rawValue: currencyCode) else {
            return currencyCode
        }
        return "\(currency.localizedName(in: locale)) (\(currency.rawValue))"
    }

    private var canSaveCurrentMode: Bool {
        switch mode {
        case .full:
            model.canSave
        case .identity:
            model.loadState == .loaded && identityNameValidationError == nil && model.setupServicesAreValid
        }
    }

    private var identityNameValidationError: OnboardingBusinessNameValidationError? {
        do {
            _ = try OnboardingBusinessNameRules.validated(model.draft.name)
            return nil
        } catch let error as OnboardingBusinessNameValidationError {
            return error
        } catch {
            return .required
        }
    }

    private var identityNameErrorMessage: LocalizedStringKey? {
        guard !model.draft.name.isEmpty else { return nil }
        switch identityNameValidationError {
        case .required:
            return "Enter a business or farrier name."
        case .unsupportedCharacters:
            return "Use letters, numbers, and spaces only."
        case .vulgarity:
            return "Choose a professional business name."
        case nil:
            return nil
        }
    }

}

private extension BusinessProfileEditorView {
    enum Field: Hashable {
        case name
        case phone
        case email
        case address
        case defaultInvoiceNote
    }
}
