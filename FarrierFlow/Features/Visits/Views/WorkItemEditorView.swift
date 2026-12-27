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
    @State private var updateError: FeatureAlert?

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
            .safeAreaInset(edge: .top, spacing: 0) {
                VisitServiceHorseIdentityHeading(identity: model.recordingIdentities[visitHorseID])
            }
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
        .actionConfirmation(
            "Remove Service?", isPresented: $showsRemoveConfirmation, actionTitle: "Remove", role: .destructive,
            message: removalMessage
        ) {
            guard subscription.allowsMutations else { return }
            if model.removeWorkItem(workItem.id, from: visitHorseID) {
                dismiss()
            } else {
                updateError = model.alert ?? FeatureAlert(
                    title: "Couldn’t Update Work Item", message: "The Service is still in the visit. Try again."
                )
                model.alert = nil
            }
        }
        .alert(item: $updateError) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    private var removalMessage: Text {
        guard let identity = model.recordingIdentities[visitHorseID], !identity.details.isEmpty else {
            return Text("This only removes the service from this visit.")
        }
        let context = identity.details.map { $0.text(locale: locale) }.joined(separator: "\n")
        return Text("\(identity.name)\n\(context)\n\nThis only removes the service from this visit.")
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
