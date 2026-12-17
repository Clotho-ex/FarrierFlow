import SwiftData
import SwiftUI

struct WorkItemEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(SubscriptionAccessModel.self) private var subscription

    @Bindable var model: VisitEditorModel
    let visitHorseID: PersistentIdentifier
    let workItem: WorkItemDraft

    @State private var priceInput: String
    @State private var showsRemoveConfirmation = false
    @State private var showsUpdateError = false
    @FocusState private var isPriceFocused: Bool

    init(
        model: VisitEditorModel,
        visitHorseID: PersistentIdentifier,
        workItem: WorkItemDraft
    ) {
        self.model = model
        self.visitHorseID = visitHorseID
        self.workItem = workItem
        _priceInput = State(
            initialValue: MoneyInputParser.editableString(
                minorUnits: workItem.amountMinorUnits,
                locale: .current
            ) ?? ""
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                RecordSection(Text("Service")) {
                    Text(verbatim: workItem.serviceNameSnapshot)
                        .font(Typography.recordTitle)
                    if workItem.serviceIsArchived {
                        Text("Archived")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                    RecordNavigationLink {
                        AddServicePickerView(
                            model: model,
                            visitHorseID: visitHorseID,
                            replacingWorkItemID: workItem.id,
                            excludingServiceID: workItem.serviceID,
                            onSuccessfulReplacement: { dismiss() }
                        )
                    } label: {
                        Text("Replace Service")
                    }
                    .accessibilityIdentifier("visit-replace-service")
                }
                .listRowBackground(ColorTokens.surface)

                RecordSection(Text("Amount")) {
                    TextField("Price", text: $priceInput)
                        .keyboardType(.decimalPad)
                        .focused($isPriceFocused)
                        .accessibilityLabel("Price")
                        .accessibilityHint("Enter an amount in \(currencyLabel) with up to two decimal places.")
                        .accessibilityIdentifier("work-item-price-field")
                        .inputLimit($priceInput, maximum: InputLimits.price, rejectOverflow: true)
                        .focusedInputAnchor(true)
                    if !priceInput.isEmpty, !model.isValidPriceInput(
                        priceInput,
                        currencyCode: workItem.currencyCode,
                        locale: locale
                    ) {
                        Text("Enter a valid amount in \(currencyLabel).")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.destructive)
                    } else {
                        Text(currentFormattedAmount)
                            .rollingStateText(value: currentFormattedAmount)
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .monospacedDigit()
                    }
                }
                .listRowBackground(ColorTokens.surface)

                Section {
                    Button("Remove Service", role: .destructive) {
                        showsRemoveConfirmation = true
                    }
                    .foregroundStyle(ColorTokens.destructive)
                    .accessibilityIdentifier("visit-remove-service")
                }
                .listRowBackground(ColorTokens.surface)
            }
            .farrierFlowScrollBackground()
            .scrollDismissesKeyboard(.interactively)
            .disabled(!subscription.allowsMutations)
            .navigationTitle("Edit Visit Service")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneAccessory(isFocused: isPriceFocused, identifier: "work-item-keyboard-done") { isPriceFocused = false }
            .keepFocusedInputVisible(isPriceFocused ? true : nil)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(ColorTokens.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .farrierFlowToolbarAction()
                    .disabled(
                        !subscription.allowsMutations
                            || !model.isValidPriceInput(
                                priceInput,
                                currencyCode: workItem.currencyCode,
                                locale: locale
                            )
                    )
                }
            }
        }
        .alert("Remove Service?", isPresented: $showsRemoveConfirmation) {
            Button("Remove Service", role: .destructive) {
                guard subscription.allowsMutations else { return }
                if model.removeWorkItem(workItem.id, from: visitHorseID) {
                    dismiss()
                } else {
                    showsUpdateError = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This only removes the service from this visit.")
        }
        .tint(.primary)
        .alert("Couldn’t Update Work Item", isPresented: $showsUpdateError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Service is still in the visit. Try again.")
        }
    }

    private var currencyLabel: String {
        guard let currency = BusinessCurrency(rawValue: workItem.currencyCode) else {
            return workItem.currencyCode
        }
        return "\(currency.localizedName(in: locale)) (\(currency.rawValue))"
    }

    private var currentFormattedAmount: String {
        MoneyFormatter.currency(
            minorUnits: workItem.amountMinorUnits,
            currencyCode: workItem.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

    private func save() {
        guard subscription.allowsMutations else { return }
        guard model.updateWorkItem(
            workItem.id,
            serviceID: workItem.serviceID,
            priceInput: priceInput,
            for: visitHorseID,
            locale: locale
        ) else {
            showsUpdateError = true
            return
        }
        dismiss()
    }
}
