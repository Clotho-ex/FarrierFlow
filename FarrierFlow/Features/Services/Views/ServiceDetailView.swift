import SwiftData
import SwiftUI

struct ServiceDetailView: View {
    private enum History: Hashable { case appointments, recordedWork }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @Environment(PhotographLibrary.self) private var photographLibrary
    @State private var deletion = RecordDeletionController()
    @State private var model = ServiceDetailModel()
    @State private var showsEditor = false
    @State private var dismissesAfterArchive = false
    @State private var history = History.appointments
    @State private var showsDeleteConfirmation = false

    let serviceID: PersistentIdentifier
    var isCatalogPresentation = true

    var body: some View {
        Group {
            if let service = model.service {
                List {
                    Section {
                        RecordDetailField("Default Price", value: formattedAmount(for: service))
                    }
                    .listRowBackground(ColorTokens.surface)
                    if !service.horsesUsingAsDefault.isEmpty {
                        RecordSection(Text("Horses that default to \(service.name)")) {
                            ForEach(
                                service.horsesUsingAsDefault.sorted {
                                    $0.name.localizedStandardCompare($1.name) == .orderedAscending
                                },
                                id: \.id
                            ) { horse in
                                if isCatalogPresentation {
                                    NavigationLink(value: ClientRoute.horse(horse.id)) {
                                        HorseRow(horse: horse)
                                    }
                                    .navigationLinkIndicatorVisibility(.visible)
                                } else {
                                    HorseRow(horse: horse)
                                }
                            }
                        }
                        .listRowBackground(ColorTokens.surface)
                    }
                    Section {
                        Picker("Service History", selection: $history) {
                            Text("Appointments").tag(History.appointments)
                            Text("Recorded Work").tag(History.recordedWork)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("service-history-tabs")
                    }
                    .listRowBackground(ColorTokens.background)
                    .listRowInsets(.init())

                    if history == .appointments {
                        Section {
                            if model.usage.appointments.isEmpty {
                                Text("No appointments use this service.")
                                    .foregroundStyle(ColorTokens.textSecondary)
                            }
                            ForEach(model.usage.appointments) { appointment in
                                LinkedAppointmentRow(appointment: appointment, allowsNavigation: isCatalogPresentation)
                            }
                        }
                        .listRowBackground(ColorTokens.surface)
                    } else {
                        Section {
                            if model.usage.visits.isEmpty {
                                Text("No recorded work uses this service.")
                                    .foregroundStyle(ColorTokens.textSecondary)
                            }
                            ForEach(model.usage.visits) { visit in
                                LinkedVisitRow(visit: visit, allowsNavigation: isCatalogPresentation)
                            }
                        }
                        .listRowBackground(ColorTokens.surface)
                    }
                }
                .farrierFlowScrollBackground()
                .navigationTitle(service.name)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    if isCatalogPresentation, subscription.allowsMutations {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button("Edit Service", systemImage: "pencil") { showsEditor = true }
                                .labelStyle(.iconOnly)
                                .farrierFlowToolbarAction()
                                .accessibilityIdentifier("service-edit-action")
                            if service.isArchived {
                                Button("Reactivate Service", systemImage: "arrow.counterclockwise") {
                                    guard subscription.allowsMutations else { return }
                                    if model.reactivate(in: ModelContext(context.container)) {
                                        ActionCompletionFeedback.play()
                                    }
                                }
                                .labelStyle(.iconOnly)
                                .farrierFlowToolbarAction(tint: ColorTokens.textSecondary)
                                .accessibilityIdentifier("service-reactivate-action")
                            } else {
                                Button("Archive Service", systemImage: "archivebox") {
                                    guard subscription.allowsMutations else { return }
                                    if model.archive(in: ModelContext(context.container), locale: locale) {
                                        ActionCompletionFeedback.play()
                                        dismiss()
                                    }
                                }
                                .labelStyle(.iconOnly)
                                .farrierFlowToolbarAction(tint: ColorTokens.textSecondary)
                                .accessibilityIdentifier("service-archive-action")
                            }
                            FarrierFlowToolbarDeleteButton(title: "Delete Service") {
                                deletion.prepare(.service(serviceID), in: context.container)
                                if deletion.impact != nil { showsDeleteConfirmation = true }
                                else { model.alert = deletion.alert }
                            }
                            .accessibilityIdentifier("service-delete-action")
                        }
                    }
                }
                .sheet(isPresented: $showsEditor, onDismiss: reload) {
                    ServiceEditorDestination(serviceID: service.id)
                }
                .disabled(deletion.isDeleting)
                .alert("Delete Service?", isPresented: $showsDeleteConfirmation,
                       presenting: deletion.impact) { impact in
                    Button("Delete", role: .destructive) {
                        guard subscription.allowsMutations else { return }
                        Task {
                            if await deletion.delete(impact, using: photographLibrary) {
                                ActionCompletionFeedback.play()
                                dismiss()
                            } else {
                                model.alert = deletion.alert
                            }
                        }
                    }
                    .accessibilityIdentifier("service-delete-confirmation")
                    Button("Cancel", role: .cancel) {}
                } message: { impact in
                    if let warning = impact.warning { Text(warning) }
                }
                .tint(.primary)
            } else {
                ContentUnavailableView("Service Unavailable", systemImage: "exclamationmark.circle")
            }
        }
        .sheet(isPresented: Binding(
            get: { model.archiveReview != nil },
            set: { if !$0 { model.cancelArchiveReview() } }
        ), onDismiss: {
            if dismissesAfterArchive { dismiss() }
        }) {
            ServiceArchiveReviewSheet(model: model) {
                guard subscription.allowsMutations else { return }
                dismissesAfterArchive = model.confirmArchive(in: ModelContext(context.container), locale: locale)
                if dismissesAfterArchive { ActionCompletionFeedback.play() }
            }
            .dynamicTypeSize(dynamicTypeSize)
        }
        .onAppear(perform: reload)
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
    }

    private func reload() {
        model.load(id: serviceID, in: ModelContext(context.container))
    }



    private func formattedAmount(for service: ServiceDetailSnapshot) -> String {
        MoneyFormatter.currency(
            minorUnits: service.defaultAmountMinorUnits,
            currencyCode: service.currencyCode,
            locale: locale
        ) ?? String(localized: "Unavailable", locale: locale)
    }
}

private struct ServiceArchiveReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Bindable var model: ServiceDetailModel
    let archive: () -> Void

    var body: some View {
        NavigationStack {
            if let review = model.archiveReview {
                Form {
                    Section {
                        Group {
                            if review.horses.isEmpty {
                                Text("This service is no longer a default for any horse.")
                            } else {
                                Text("Choose a new default or None for each horse to archive \(review.name).")
                            }
                        }
                        .foregroundStyle(ColorTokens.textSecondary)
                    }
                    .listRowBackground(ColorTokens.surface)
                    if !review.horses.isEmpty {
                        Section("Horses") {
                            if review.horses.count > 1 {
                                Menu("Set All Defaults") {
                                    Button("None") { model.selectArchiveResolutionForAll(.clear) }
                                    ForEach(review.replacementChoices) { choice in
                                        Button {
                                            model.selectArchiveResolutionForAll(.replace(choice.id))
                                        } label: {
                                            serviceLabel(choice)
                                        }
                                    }
                                }
                                .farrierFlowBorderedAction()
                            }
                            ForEach(review.horses) { horse in
                                horseDefaultsMenu(horse, review: review)
                            }
                        }
                        .listRowBackground(ColorTokens.surface)
                    }
                }
                .farrierFlowScrollBackground()
                .safeAreaInset(edge: .bottom) {
                    Button(action: archive) {
                        Text("Archive Service").farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowStandardPrimaryAction()
                    .disabled(!review.isReady)
                    .accessibilityIdentifier("service-archive-confirm")
                    .padding(.horizontal, SpacingTokens.standard)
                    .padding(.vertical, SpacingTokens.compact)
                    .background(ColorTokens.background)
                }
                .navigationTitle("Archive Service")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                }
                .alert(item: $model.archiveAlert) {
                    Alert(title: Text($0.title), message: Text($0.message))
                }
            }
        }
        .tint(.primary)
    }

    private func horseDefaultsMenu(_ horse: HorseDetailSnapshot, review: ServiceArchiveReview) -> some View {
        let resolution = review.resolutions[horse.id]
        let context = [horse.client?.name, horse.currentBarn?.name].compactMap { $0 }.joined(separator: " · ")
        let selection = selectionLabel(for: resolution, choices: review.replacementChoices)

        return Menu {
            defaultOption(.clear, title: Text("None"), current: resolution, horseID: horse.id)
            ForEach(review.replacementChoices) { choice in
                defaultOption(.replace(choice.id), title: serviceLabel(choice), current: resolution, horseID: horse.id)
            }
        } label: {
            let identity = VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text(horse.name)
                    .font(Typography.recordTitle)
                    .foregroundStyle(ColorTokens.textPrimary)
                if !context.isEmpty {
                    Text(context)
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            }
            let selected = HStack(spacing: SpacingTokens.compact) {
                selection.foregroundStyle(ColorTokens.textSecondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityHidden(true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: SpacingTokens.related) {
                    identity.fixedSize()
                    Spacer(minLength: 0)
                    selected.fixedSize()
                }
                VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                    identity
                    selected
                }
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: [horse.name, context].filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityValue(selection)
        .accessibilityIdentifier("service-archive-horse-\(horse.name)")
    }

    private func selectionLabel(for resolution: ServiceDefaultResolution?, choices: [ServiceChoice]) -> Text {
        switch resolution {
        case .clear:
            return Text("None")
        case .replace(let id):
            if let choice = choices.first(where: { $0.id == id }) { return serviceLabel(choice) }
            return Text("Choose")
        case nil:
            return Text("Choose")
        }
    }

    private func defaultOption(
        _ resolution: ServiceDefaultResolution, title: Text, current: ServiceDefaultResolution?,
        horseID: PersistentIdentifier
    ) -> some View {
        Button {
            model.selectArchiveResolution(resolution, for: horseID)
        } label: {
            if current == resolution {
                Label { title } icon: { Image(systemName: "checkmark") }
            } else {
                title
            }
        }
    }

    private func serviceLabel(_ choice: ServiceChoice) -> Text {
        guard let price = MoneyFormatter.currency(
            minorUnits: choice.defaultAmountMinorUnits, currencyCode: choice.currencyCode, locale: locale
        ) else { return Text(verbatim: choice.name) }
        return Text("\(choice.name) · \(price)")
    }
}

private struct ServiceEditorDestination: View {
    @Environment(\.modelContext) private var context

    let serviceID: PersistentIdentifier

    var body: some View {
        if let record = try? context.existingModel(Service.self, for: serviceID) {
            ServiceEditorView(service: record)
        } else {
            ContentUnavailableView(
                "Service Unavailable",
                systemImage: "exclamationmark.circle"
            )
        }
    }
}
