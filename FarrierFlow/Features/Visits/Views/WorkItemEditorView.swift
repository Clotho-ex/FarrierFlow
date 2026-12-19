import SwiftData
import SwiftUI

struct WorkItemEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(SubscriptionAccessModel.self) private var subscription

    @Bindable var model: VisitEditorModel
    let visitHorseID: PersistentIdentifier
    let workItem: WorkItemDraft

    @State private var showsRemoveConfirmation = false
    @State private var showsUpdateError = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text(verbatim: workItem.serviceNameSnapshot)
                            .font(Typography.recordTitle)
                        if workItem.serviceIsArchived {
                            Text("Archived")
                                .font(.footnote)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                    }
                    RecordDetailField("Recorded Amount", value: currentFormattedAmount)
                        .accessibilityIdentifier("visit-service-recorded-amount")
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
            .disabled(!subscription.allowsMutations)
            .navigationTitle("Edit Visit Service")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .farrierFlowToolbarAction()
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

    private var currentFormattedAmount: String {
        MoneyFormatter.currency(
            minorUnits: workItem.amountMinorUnits,
            currencyCode: workItem.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

}
