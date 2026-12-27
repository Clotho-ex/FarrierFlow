import SwiftData
import SwiftUI

struct AddServicePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(SubscriptionAccessModel.self) private var subscription

    @Bindable var model: VisitEditorModel
    let visitHorseID: PersistentIdentifier
    let replacingWorkItemID: UUID?
    let excludingServiceID: PersistentIdentifier?
    let onSuccessfulReplacement: (() -> Void)?
    let onServiceAdded: (() -> Void)?

    @State private var selectionError: FeatureAlert?
    @State private var showsServiceEditor = false
    @State private var createdServiceID: PersistentIdentifier?

    init(
        model: VisitEditorModel,
        visitHorseID: PersistentIdentifier,
        replacingWorkItemID: UUID? = nil,
        excludingServiceID: PersistentIdentifier? = nil,
        onSuccessfulReplacement: (() -> Void)? = nil,
        onServiceAdded: (() -> Void)? = nil
    ) {
        self.model = model
        self.visitHorseID = visitHorseID
        self.replacingWorkItemID = replacingWorkItemID
        self.excludingServiceID = excludingServiceID
        self.onSuccessfulReplacement = onSuccessfulReplacement
        self.onServiceAdded = onServiceAdded
    }

    var body: some View {
        let choices = services
        let identity = model.recordingIdentities[visitHorseID]
        List {
            Section {
                if choices.isEmpty {
                    Text("No Services Available")
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                ForEach(choices) { service in
                    Button {
                        select(service)
                    } label: {
                        serviceRowLayout {
                            Text(service.name)
                                .font(Typography.recordTitle)
                            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: SpacingTokens.rowContent) }
                            Text(formattedAmount(for: service))
                                .font(Typography.recordMetadata)
                                .foregroundStyle(ColorTokens.textSecondary)
                                .monospacedDigit()
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .disabled(!subscription.allowsMutations)
                    .accessibilityLabel(serviceAccessibilityLabel(service, identity: identity))
                    .accessibilityHint(replacingWorkItemID == nil ? "Add Service" : "Replace Service")
                    .accessibilityIdentifier("visit-service-option-\(service.name)")
                    .listRowBackground(ColorTokens.surface)
                }
            }
            .listRowBackground(ColorTokens.surface)
            if subscription.allowsMutations {
                Section {
                    Button(replacingWorkItemID == nil ? "Create and Add Service" : "Create Replacement Service",
                           systemImage: "plus") { showsServiceEditor = true }
                        .accessibilityIdentifier("visit-create-service-action")
                }
                .listRowBackground(ColorTokens.surface)
            }
        }
        .farrierFlowScrollBackground()
        .safeAreaInset(edge: .top, spacing: 0) {
            VisitServiceHorseIdentityHeading(identity: identity)
        }
        .navigationTitle(replacingWorkItemID == nil ? "Add Service" : "Replace Service")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if replacingWorkItemID == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(ColorTokens.textSecondary)
                }
            }
        }
        .sheet(isPresented: $showsServiceEditor, onDismiss: addCreatedServiceIfNeeded) {
            ServiceEditorView(createdServiceID: $createdServiceID)
        }
        .alert(item: $selectionError) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    private var serviceRowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.rowContent))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.rowContent))
    }

    private var services: [ServiceChoice] {
        model.eligibleServices(
            for: visitHorseID,
            replacing: replacingWorkItemID
        )
        .filter { $0.id != excludingServiceID }
    }

    private func formattedAmount(for service: ServiceChoice) -> String {
        MoneyFormatter.currency(
            minorUnits: service.defaultAmountMinorUnits,
            currencyCode: service.currencyCode,
            locale: locale
        ) ?? String(localized: "Unavailable", locale: locale)
    }

    private func serviceAccessibilityLabel(_ service: ServiceChoice, identity: VisitHorseRecordingIdentity?) -> Text {
        let amount = formattedAmount(for: service)
        guard let identity, !identity.stableDetails.isEmpty else { return Text("\(service.name), \(amount)") }
        let details = identity.stableDetails.map { $0.text(locale: locale) }.formatted(.list(type: .and).locale(locale))
        return Text("\(service.name), \(amount). \(identity.name), \(details)")
    }

    private func select(_ service: ServiceChoice) {
        guard subscription.allowsMutations else { return }
        let succeeded: Bool
        if let replacingWorkItemID {
            succeeded = model.replaceWorkItem(
                replacingWorkItemID,
                with: service.id,
                for: visitHorseID
            )
        } else {
            succeeded = model.addService(service.id, to: visitHorseID)
        }

        guard succeeded else {
            presentSelectionError()
            return
        }

        finishSelection()
    }

    private func addCreatedServiceIfNeeded() {
        guard subscription.allowsMutations else { return }
        guard let createdServiceID else { return }
        self.createdServiceID = nil

        let succeeded: Bool
        if let replacingWorkItemID {
            succeeded = model.replaceWorkItem(replacingWorkItemID, with: createdServiceID, for: visitHorseID)
        } else {
            succeeded = model.addService(createdServiceID, to: visitHorseID)
        }
        guard succeeded else {
            presentSelectionError()
            return
        }

        finishSelection()
    }

    private func finishSelection() {
        if let onSuccessfulReplacement {
            onSuccessfulReplacement()
        } else {
            onServiceAdded?()
            dismiss()
        }
    }

    private func presentSelectionError() {
        selectionError = model.alert ?? FeatureAlert(
            title: replacingWorkItemID == nil ? "Couldn’t Add Service" : "Couldn’t Replace Service",
            message: "Choose an available service and try again."
        )
        model.alert = nil
    }
}

struct VisitServiceHorseIdentityHeading: View {
    @Environment(\.locale) private var locale
    let identity: VisitHorseRecordingIdentity?

    var body: some View {
        if let identity, !identity.details.isEmpty {
            VisitPinnedHorseContext {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text(verbatim: identity.name)
                        .font(.subheadline.weight(.semibold))
                    ForEach(identity.details) { detail in
                        let description = detail.text(locale: locale)
                        Text(verbatim: detail.kind == .safetyNotes ? (detail.value ?? description) : description)
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityLabel(Text(verbatim: description))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SpacingTokens.standard)
                .padding(.vertical, SpacingTokens.compact)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("visit-service-horse-identity")
            }
        }
    }
}
