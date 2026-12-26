import SwiftData
import SwiftUI

private enum InvoiceActionConfirmation {
    case markUnpaid
}

struct InvoiceDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @Environment(OnboardingExperienceModel.self) private var onboarding
    @State private var model: InvoiceDetailModel
    @State private var actionConfirmation: InvoiceActionConfirmation?
    @State private var shareModel = InvoicePDFShareModel()
    @State private var pdfPreparationTask: Task<Void, Never>?
    @State private var paymentModel: PaymentRecordingModel?
    @State private var showsDeleteConfirmation = false

    let invoiceID: PersistentIdentifier

    init(invoiceID: PersistentIdentifier) {
        self.invoiceID = invoiceID
        _model = State(initialValue: InvoiceDetailModel(invoiceID: invoiceID))
    }

    var body: some View {
        Group {
            switch model.loadState {
            case .loading:
                ProgressView("Loading Invoice…")
            case .failed:
                ContentUnavailableView {
                    Label("Invoice Unavailable", systemImage: "exclamationmark.circle")
                } description: {
                    Text("FarrierFlow couldn’t load this invoice. Try again.")
                } actions: {
                    Button("Retry", action: reload)
                }
            case .loaded:
                if let detail = model.detail {
                    detailList(detail)
                }
            }
        }
        .navigationTitle(Text(navigationTitle))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if shareModel.isPreparing {
                HStack(spacing: SpacingTokens.rowContent) {
                    ProgressView()
                    Text("Preparing PDF…")
                        .font(.callout.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(.bar)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("invoice-pdf-preparing-status")
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if subscription.allowsMutations, model.canMarkPaid {
                    Button("Mark as Paid", systemImage: "checkmark.circle") {
                        beginPaymentRecording()
                    }
                    .farrierFlowToolbarAction()
                    .accessibilityIdentifier("invoice-mark-paid-action")
                }

                Button("Share Invoice", systemImage: "square.and.arrow.up") {
                    preparePDF()
                }
                .disabled(shareModel.isPreparing)
                .farrierFlowToolbarAction()
                .accessibilityIdentifier("invoice-share-pdf-action")

                if subscription.allowsMutations {
                    if model.canDelete {
                        FarrierFlowToolbarDeleteButton(title: "Delete Invoice") {
                            showsDeleteConfirmation = true
                        }
                        .accessibilityIdentifier("invoice-delete-action")
                    }
                    if model.detail?.status == .paid {
                        Menu("More", systemImage: "ellipsis.circle") {
                            Button(
                                "Mark as Unpaid",
                                systemImage: "arrow.uturn.backward"
                            ) {
                                actionConfirmation = .markUnpaid
                            }
                            .accessibilityIdentifier("invoice-mark-unpaid-action")
                        }
                        .farrierFlowToolbarAction()
                        .accessibilityIdentifier("invoice-more-actions")
                    }
                }
            }
        }
        .recordDeletionConfirmation(
            .invoice(invoiceID), isPresented: $showsDeleteConfirmation,
            title: "Delete Invoice?",
            accessibilityPrefix: "invoice-delete", alert: $model.alert
        ) { dismiss() }
        .alert(
            actionConfirmationTitle,
            isPresented: actionConfirmationPresented,
            presenting: actionConfirmation
        ) { confirmation in
            switch confirmation {
            case .markUnpaid:
                Button("Mark Unpaid", role: .destructive) {
                    guard subscription.allowsMutations else { return }
                    if model.markUnpaid(in: context) {
                        ActionCompletionFeedback.play()
                    }
                }
                .accessibilityIdentifier("invoice-mark-unpaid-confirmation")
                Button("Cancel", role: .cancel) { }

            }
        } message: { confirmation in
            switch confirmation {
            case .markUnpaid:
                Text("This clears the recorded payment.")

            }
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .alert(item: $shareModel.alert) {
            Alert(
                title: Text($0.title),
                message: Text($0.message),
                primaryButton: .default(Text("Retry")) {
                    preparePDF(isRetry: true)
                },
                secondaryButton: .cancel(Text("Cancel"))
            )
        }
        .sheet(isPresented: shareSheetPresented) {
            if let url = shareModel.shareURL {
                InvoiceShareSheet(url: url) { didComplete in
                    InvoiceShareCompletion.handle(
                        didComplete: didComplete,
                        analyticsClient: analyticsClient,
                        cleanup: shareModel.sharingCompleted
                    )
                }
            }
        }
        .sheet(item: $paymentModel, onDismiss: reload) { payment in
            PaymentRecordingView(model: payment) {
                paymentModel = nil
            }
        }
        .task(id: invoiceID, reload)
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
        .onDisappear(perform: cancelPDFPreparation)
    }

    private var navigationTitle: LocalizedStringResource {
        guard !dynamicTypeSize.isAccessibilitySize, let detail = model.detail else { return "Invoice" }
        return "Invoice \(detail.number)"
    }

    private func detailList(_ detail: InvoiceDetail) -> some View {
        let amount = formattedTotal(detail.total, currencyCode: detail.currencyCode)

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 36) {
                InvoiceDetailHeader(
                    number: dynamicTypeSize.isAccessibilitySize ? detail.number : nil,
                    businessName: detail.businessName,
                    status: detail.status,
                    amount: amount,
                    invoiceDate: detail.invoiceDate,
                    dueDate: detail.dueDate
                )
                if let payment = detail.payment {
                    InvoicePaymentSection(payment: payment)
                }
                InvoiceContactSection(
                    title: "Bill To",
                    name: detail.clientName,
                    phone: detail.clientPhone,
                    email: detail.clientEmail,
                    address: nil,
                    emailFirst: true
                )
                if !detail.visits.isEmpty {
                    LazyVStack(alignment: .leading, spacing: SpacingTokens.standard) {
                        Text("Services Provided")
                            .recordSectionHeading()
                        ForEach(detail.visits) { visit in
                            InvoiceVisitSection(visit: visit)
                        }
                    }
                }
                InvoiceDetailTotal(
                    status: detail.status,
                    amount: amount
                )
                if let note = detail.note {
                    InvoiceTextSection(title: "Note", text: note)
                }
                InvoiceContactSection(
                    title: "From",
                    name: detail.businessName,
                    phone: detail.businessPhone,
                    email: detail.businessEmail,
                    address: detail.businessAddress
                )
                if subscription.allowsMutations,
                   detail.status == .unpaid,
                   onboarding.showsPaymentRecordingHint {
                    paymentRecordingHint
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 28)
            .accessibilityIdentifier("invoice-native-detail-content")
        }
        .background(ColorTokens.surface.ignoresSafeArea())
        .farrierFlowNavigationBackground(ColorTokens.surface)
        .accessibilityIdentifier("invoice-detail-\(detail.number)")
    }

    private var paymentRecordingHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Received payment outside FarrierFlow?")
                .font(.headline)
            Text("Record it here to keep outstanding invoices accurate. FarrierFlow does not process the payment.")
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("invoice-first-payment-hint")
    }

    private func formattedTotal(
        _ total: MoneyAvailability,
        currencyCode: String
    ) -> String {
        switch total {
        case .available(let amount):
            MoneyFormatter.currency(
                minorUnits: amount,
                currencyCode: currencyCode,
                locale: locale
            )
                ?? String(localized: "Unavailable", locale: locale)
        case .unavailable:
            String(localized: "Unavailable", locale: locale)
        }
    }

    private var shareSheetPresented: Binding<Bool> {
        Binding(
            get: { shareModel.shareURL != nil },
            set: { isPresented in
                if !isPresented {
                    shareModel.sharingCompleted()
                }
            }
        )
    }

    private var actionConfirmationPresented: Binding<Bool> {
        Binding(
            get: { actionConfirmation != nil },
            set: { isPresented in
                if !isPresented {
                    actionConfirmation = nil
                }
            }
        )
    }

    private var actionConfirmationTitle: LocalizedStringKey {
        switch actionConfirmation {
        case .markUnpaid:
            "Mark Invoice Unpaid?"
        case nil:
            "Invoice Actions"
        }
    }

    private func reload() {
        model.load(in: context, locale: locale)
    }

    private func beginPaymentRecording() {
        guard subscription.allowsMutations,
              let detail = model.detail,
              case .available(let amount) = detail.total,
              detail.status == .unpaid else {
            return
        }
        onboarding.markPaymentRecordingHintSeen()
        paymentModel = PaymentRecordingModel(
            invoiceID: invoiceID,
            amountMinorUnits: amount,
            currencyCode: detail.currencyCode
        )
    }

    private func preparePDF(isRetry: Bool = false) {
        pdfPreparationTask?.cancel()
        pdfPreparationTask = Task {
            if isRetry {
                await shareModel.retry(invoiceID: invoiceID, in: context)
            } else {
                await shareModel.prepare(invoiceID: invoiceID, in: context)
            }
            pdfPreparationTask = nil
        }
    }

    private func cancelPDFPreparation() {
        pdfPreparationTask?.cancel()
        pdfPreparationTask = nil
        shareModel.sharingCompleted()
    }
}

private struct InvoiceDetailHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let number: String?
    let businessName: String
    let status: InvoiceStatus
    let amount: String
    let invoiceDate: Date
    let dueDate: Date?

    var body: some View {
        let usesStackedLayout = dynamicTypeSize.isAccessibilitySize
        let identityLayout = usesStackedLayout
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.compact))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.related))
        VStack(alignment: .leading, spacing: SpacingTokens.standard) {
            identityLayout {
                identity.frame(maxWidth: .infinity, alignment: .leading)
                statusBadge.fixedSize(horizontal: !usesStackedLayout, vertical: true)
            }
            if usesStackedLayout {
                stackedSummary
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: SpacingTokens.related) {
                        dates.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        amountSummary(alignment: .trailing)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    stackedSummary
                }
            }
        }
        .padding(.bottom, SpacingTokens.rowContent)
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            if let number {
                Text("Invoice \(number)")
                    .font(.headline)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("invoice-detail-number")
            }
            Text(businessName)
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("invoice-detail-business-name")
        }
    }

    private var statusBadge: some View {
        StatusBadge(
            title: statusText,
            tone: status == .paid ? .success : .warning
        )
        .accessibilityLabel("Status, \(statusText)")
    }

    private var dates: some View {
        InvoiceMetadataSection(invoiceDate: invoiceDate, dueDate: dueDate)
    }

    private var stackedSummary: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.standard) {
            amountSummary(alignment: .leading)
            dates
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func amountSummary(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: SpacingTokens.rowContent) {
            Text(amount)
                .rollingStateText(value: amount)
                .font(.largeTitle.weight(.bold))
                .monospacedDigit()
                .accessibilityIdentifier("invoice-detail-total")
            Text(amountLabel)
                .rollingStateText(value: status)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ColorTokens.textSecondary)
        }
        .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            status == .unpaid ? "invoice-detail-amount-due" : "invoice-detail-invoice-total"
        )
    }

    private var statusText: String {
        status == .paid ? String(localized: "Paid") : String(localized: "Unpaid")
    }

    private var amountLabel: LocalizedStringKey {
        status == .unpaid ? "Amount Due" : "Invoice Total"
    }
}

private struct InvoiceMetadataSection: View {
    @Environment(\.recordDates) private var recordDates
    let invoiceDate: Date
    let dueDate: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            dateRow("Invoice Date", date: invoiceDate)
                .accessibilityIdentifier("invoice-detail-issue-date")
            if let dueDate {
                dateRow("Due Date", date: dueDate)
                    .accessibilityIdentifier("invoice-detail-due-date")
            }
        }
    }

    private func dateRow(_ label: LocalizedStringKey, date: Date) -> some View {
        RecordDetailField(label) {
            Text(verbatim: recordDates.date(date))
        }
    }
}

private struct InvoicePaymentSection: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.locale) private var locale
    let payment: PaymentDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Payment")
                .recordSectionHeading()
            RecordDetailField("Paid Amount", value: formattedAmount)
            RecordDetailField("Payment Date") {
                Text(verbatim: recordDates.date(payment.receivedAt))
            }
            RecordDetailField("Method", value: methodDescription)
            if let reference = payment.reference {
                RecordDetailField("Reference", value: reference)
            }
            if let note = payment.note {
                RecordDetailField("Internal Note", value: note)
            }
        }
        .accessibilityIdentifier("invoice-payment-details")
    }

    private var formattedAmount: String {
        MoneyFormatter.currency(
            minorUnits: payment.amountMinorUnits,
            currencyCode: payment.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

    private var methodDescription: String {
        [payment.method.displayName, payment.otherDescription]
            .compactMap { $0 }
            .joined(separator: ": ")
    }
}

private struct PaymentRecordingView: View {
    private enum Field: Hashable { case methodDescription, reference, note }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Bindable var model: PaymentRecordingModel
    @FocusState private var focusedField: Field?
    let onRecorded: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                RecordSection(Text("Payment")) {
                    Picker("Payment Method", selection: $model.draft.method) {
                        Text("Choose Method").tag(PaymentMethod?.none)
                        ForEach(PaymentMethod.allCases, id: \.self) { method in
                            Text(method.displayName).tag(Optional(method))
                        }
                    }
                    .accessibilityIdentifier("payment-method-picker")
                    RecordDetailField("Amount", value: formattedAmount)
                        .accessibilityIdentifier("payment-amount")
                    DatePicker("Date", selection: $model.draft.receivedAt, displayedComponents: .date)
                        .accessibilityIdentifier("payment-date")
                    if model.draft.method == .other {
                        TextField("Describe Payment Method", text: $model.draft.otherDescription)
                            .focused($focusedField, equals: .methodDescription)
                            .accessibilityIdentifier("payment-other-description")
                            .inputLimit($model.draft.otherDescription, maximum: InputLimits.name)
                            .focusedInputAnchor(Field.methodDescription)
                    }
                }
                .listRowBackground(ColorTokens.surface)
                RecordSection(Text("Details")) {
                    VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                        Text("Reference")
                            .font(.caption)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityHidden(true)
                        TextField("Reference (Optional)", text: $model.draft.reference)
                            .focused($focusedField, equals: .reference)
                            .accessibilityIdentifier("payment-reference")
                            .inputLimit($model.draft.reference, maximum: InputLimits.reference, rejectOverflow: true)
                    }
                    .focusedInputAnchor(Field.reference)
                    VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                        Text("Internal Note")
                            .font(.caption)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityHidden(true)
                        TextField("Internal Note (Optional)", text: $model.draft.note, axis: .vertical)
                            .lineLimit(2...5)
                            .focused($focusedField, equals: .note)
                            .accessibilityIdentifier("payment-note")
                            .inputLimit($model.draft.note, maximum: InputLimits.notes)
                    }
                    .focusedInputAnchor(Field.note)
                }
                .listRowBackground(ColorTokens.surface)
            }
            .farrierFlowScrollBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Record Payment")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneAccessory(isFocused: focusedField != nil, identifier: "payment-keyboard-done") { focusedField = nil }
            .keepFocusedInputVisible(focusedField)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(ColorTokens.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Record") {
                        guard subscription.allowsMutations else { return }
                        model.confirm(
                            in: context,
                            analyticsClient: analyticsClient
                        )
                        if model.didRecord {
                            ActionCompletionFeedback.play()
                            onRecorded()
                        }
                    }
                    .farrierFlowToolbarAction()
                    .disabled(!subscription.allowsMutations || !model.canConfirm)
                    .accessibilityLabel("Record Payment")
                    .accessibilityIdentifier("payment-confirm")
                }
            }
            .alert(item: $model.alert) {
                Alert(title: Text($0.title), message: Text($0.message))
            }
        }
    }

    private var formattedAmount: String {
        MoneyFormatter.currency(
            minorUnits: model.draft.amountMinorUnits,
            currencyCode: model.draft.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }
}

private struct InvoiceContactSection: View {
    let title: LocalizedStringKey
    let name: String
    let phone: String?
    let email: String?
    let address: String?
    var emailFirst = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .recordSectionHeading()
            Text(name)
                .font(.title3.weight(.semibold))
            if emailFirst { emailRow }
            if let phone {
                Text(PhoneNumberFormatting.display(phone))
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            if !emailFirst { emailRow }
            if let address {
                Text(address)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var emailRow: some View {
        if let email {
            Text(email)
                .foregroundStyle(ColorTokens.textSecondary)
        }
    }
}

private struct InvoiceVisitSection: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let visit: InvoiceVisitDetail

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                if dynamicTypeSize.isAccessibilitySize {
                    stackedHeading
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                            location.fixedSize()
                            Spacer(minLength: 0)
                            date.fixedSize()
                        }
                        stackedHeading
                    }
                }
                if let address = visit.serviceLocationAddress {
                    Text(address)
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                Divider()
                ForEach(visit.lineItems) { lineItem in
                    InvoiceLineItemRow(lineItem: lineItem)
                        .padding(.vertical, SpacingTokens.related)
                    if lineItem.id != visit.lineItems.last?.id {
                        Divider()
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var stackedHeading: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            location
            date
        }
    }

    private var location: some View {
        Text(visit.serviceLocationName)
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var date: some View {
        Text(verbatim: recordDates.date(visit.visitDate))
            .font(.subheadline)
            .foregroundStyle(ColorTokens.textSecondary)
    }
}

private struct InvoiceDetailTotal: View {
    let status: InvoiceStatus
    let amount: String

    var body: some View {
        VStack(spacing: SpacingTokens.rowContent) {
            Divider()
            LabeledContent(totalLabel) {
                Text(amount)
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
            }
            .font(.headline)
        }
        .padding(.vertical, SpacingTokens.rowContent)
    }

    private var totalLabel: LocalizedStringKey {
        status == .unpaid ? "Amount Due" : "Total"
    }
}

private struct InvoiceTextSection: View {
    let title: LocalizedStringKey
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            Text(title)
                .recordSectionHeading()
            Text(text)
                .font(.body)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, SpacingTokens.rowContent)
    }
}
