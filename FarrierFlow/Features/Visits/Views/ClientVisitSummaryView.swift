import SwiftData
import SwiftUI

struct ClientVisitSummaryView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.appClock) private var appClock
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(PhotographLibrary.self) private var library
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model: ClientVisitSummaryModel
    @State private var invoiceDraft: InvoiceDraftPresentation?
    @State private var previewRequest: VisitSummaryRequest?
    @State private var showsDiscardConfirmation = false
    @State private var showsSaveFailure = false

    private struct InvoiceDraftPresentation: Identifiable {
        let clientID: PersistentIdentifier
        var id: PersistentIdentifier { clientID }
    }

    init(visitID: PersistentIdentifier) {
        _model = State(initialValue: ClientVisitSummaryModel(visitID: visitID))
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.isLoading { ProgressView("Loading Visit…") }
            else if let source = model.source {
                Form {
                    Section {
                        recipientRow(source.clients)
                        if model.selection.recipient != .unselected {
                            DisclosureGroup {
                                ForEach(model.availableHorses) { horse in
                                    Toggle(isOn: Binding(get: { model.selection.visitHorseIDs.contains(horse.id) },
                                                         set: { model.selectHorse(horse, selected: $0) })) {
                                        Text(verbatim: horse.name)
                                    }
                                    .accessibilityIdentifier("visit-summary-horse-\(horse.name)")
                                }
                            } label: {
                                selectionLabel("Horses", value: "\(model.selection.visitHorseIDs.count) selected")
                            }
                        }
                    }
                    let selectedHorses = model.availableHorses.filter { model.selection.visitHorseIDs.contains($0.id) }
                    ForEach(selectedHorses) { horse in
                        horseSection(horse)
                    }
                    if let billing = model.availableBilling, !selectedHorses.isEmpty {
                        VisitSummaryBillingSection(billing: billing, isIncluded: Binding(
                            get: { model.includesBilling }, set: model.includeBilling
                        ))
                    } else if subscription.allowsMutations, let clientID = model.invoiceCreationClientID {
                        Section {
                            Button {
                                invoiceDraft = InvoiceDraftPresentation(clientID: clientID)
                            } label: {
                                Label("Create Invoice", systemImage: "doc.badge.plus")
                                    .farrierFlowStandardPrimaryActionLabel()
                            }
                            .farrierFlowStandardPrimaryAction()
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .accessibilityIdentifier("visit-summary-create-invoice")
                        } header: {
                            Text("Billing")
                        } footer: {
                            Text("Save an invoice to make billing available in this PDF.")
                        }
                    }
                    if selectedHorses.contains(where: { $0.nextAppointment != nil }) {
                        Section {
                            Toggle("Include Next Appointment", isOn: $model.selection.includesNextAppointment)
                                .accessibilityIdentifier("visit-summary-next-appointment")
                        }
                    }
                }
                .accessibilityIdentifier("visit-summary-form")
                .farrierFlowScrollBackground()
            } else {
                Form {
                    ContentUnavailableView {
                        Label("Visit Unavailable", systemImage: "exclamationmark.circle")
                    } description: {
                        Text("A completed visit and its client details are needed to create a summary.")
                    } actions: { Button("Retry", action: load) }
                }.farrierFlowScrollBackground()
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Visit Summary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    if model.hasUnsavedChanges { _ = saveChoices() }
                    else { previewRequest = model.request }
                } label: {
                    ZStack {
                        Text("Preview").opacity(model.hasUnsavedChanges ? 0 : 1)
                        Text("Save").opacity(model.hasUnsavedChanges ? 1 : 0)
                    }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: model.hasUnsavedChanges)
                }
                .farrierFlowToolbarAction()
                .disabled(!model.hasUnsavedChanges && model.request == nil)
                .accessibilityLabel(model.hasUnsavedChanges ? "Save" : "Preview")
                .accessibilityIdentifier(model.hasUnsavedChanges ? "visit-summary-save" : "visit-summary-preview")
            }
        }
        .background {
            UnsavedChangesNavigationGuard(protectsEdits: model.hasUnsavedChanges) {
                showsDiscardConfirmation = true
            }
            .frame(width: 0, height: 0)
        }
        .confirmationDialog("Save Summary Changes?", isPresented: $showsDiscardConfirmation, titleVisibility: .visible) {
            Button("Save") {
                if saveChoices() { dismiss() }
            }
            Button("Discard Unsaved Changes", role: .destructive) { dismiss() }
                .accessibilityIdentifier("visit-summary-discard")
            Button("Keep Editing") { showsDiscardConfirmation = false }
        }
        .alert("Summary Couldn’t Be Saved", isPresented: $showsSaveFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your choices are still here. Try saving again.")
        }
        .navigationDestination(for: VisitSummaryPhotoRoute.self) { [model = self.model] route in
            VisitSummaryPhotoGalleryView(model: model, horseID: route.horseID)
        }
        .navigationDestination(item: $previewRequest) { request in
            VisitSummaryPreviewView(request: request)
        }
        .sheet(item: $invoiceDraft, onDismiss: load) { [visitID = model.visitID, presentation = $invoiceDraft] draft in
            NavigationStack {
                InvoiceCreationView(clientID: draft.clientID, initiallySelectedVisitID: visitID, showsCancelAction: true) { _ in
                    presentation.wrappedValue = nil
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: scenePhase) { _, phase in if phase == .active { load() } }
    }

    @ViewBuilder
    private func recipientRow(_ clients: [ClientVisitSummarySource.Client]) -> some View {
        if clients.count == 1, let client = clients.first {
            RecordDetailField("For", value: client.name)
                .accessibilityIdentifier("visit-summary-recipient-name")
        } else if clients.count > 1 {
            let selected = clients.first { model.selection.recipient == .client($0.id) }
            Menu {
                ForEach(clients) { client in
                    Button {
                        model.selectRecipient(.client(client.id))
                    } label: {
                        if client.id == selected?.id {
                            Label(client.displayName, systemImage: "checkmark")
                        } else {
                            Text(verbatim: client.displayName)
                        }
                    }
                    .accessibilityAddTraits(client.id == selected?.id ? .isSelected : [])
                }
            } label: {
                LabeledContent {
                    HStack(spacing: SpacingTokens.tight) {
                        if let selected { Text(verbatim: selected.displayName) }
                        else { Text("Choose Recipient") }
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                    .foregroundStyle(ColorTokens.brandActionText)
                } label: {
                    Text("For")
                        .foregroundStyle(ColorTokens.textPrimary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("For")
            .accessibilityValue(selected.map { Text(verbatim: $0.displayName) } ?? Text("Choose Recipient"))
            .accessibilityIdentifier("visit-summary-recipient")
        }
    }

    private func horseSection(_ horse: ClientVisitSummarySource.Horse) -> some View {
        Section {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text(verbatim: horse.name)
                    .font(Typography.recordTitle)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("visit-summary-horse-heading-\(horse.name)")
                if !horse.wasServiced {
                    Text("Not Serviced")
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                } else if horse.services.isEmpty {
                    Text("No services recorded")
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                } else {
                    ForEach(Array(horse.services.enumerated()), id: \.offset) { _, service in
                        Text(verbatim: service)
                            .font(Typography.recordMetadata)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityIdentifier("visit-summary-service-\(horse.name)")
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            notes(for: horse)
            if !horse.photographs.isEmpty {
                NavigationLink(value: VisitSummaryPhotoRoute(horseID: horse.id)) {
                    HStack(spacing: SpacingTokens.related) {
                        VisitSummaryPhotoStack(photos: horse.photographs, library: library)
                            .frame(width: 76, height: 80).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                            Text("Photos")
                            Text("\(horse.photographs.filter { model.selection.photographIDs.contains($0.id) }.count) of \(horse.photographs.count) included")
                                .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                        }
                    }
                }
                .accessibilityIdentifier("visit-summary-photo-stack-\(horse.name)")
                .accessibilityLabel("Review photos for \(horse.name)")
                .accessibilityValue("\(horse.photographs.filter { model.selection.photographIDs.contains($0.id) }.count) of \(horse.photographs.count) included")
            }
            if model.selection.includesNextAppointment, let booking = horse.nextAppointment {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text("Next Appointment")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(booking.startDate, format: Date.FormatStyle(date: .abbreviated, time: .shortened,
                        timeZone: booking.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current).timeZone(.specificName(.short)))
                    Text(verbatim: booking.location)
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("visit-summary-booking-\(horse.name)")
            }
        }
    }

    @ViewBuilder
    private func notes(for horse: ClientVisitSummarySource.Horse) -> some View {
        if let note = horse.workNotes.flatMap(TextNormalization.optional) {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                Text(verbatim: note)
                    .font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("visit-summary-note-preview-\(horse.name)")
                Toggle("Include Notes", isOn: Binding(get: { model.selection.noteIDs.contains(horse.id) }, set: {
                    if $0 { model.selection.noteIDs.insert(horse.id) } else { model.selection.noteIDs.remove(horse.id) }
                }))
                .accessibilityIdentifier("visit-summary-notes-\(horse.name)")
            }
        } else {
            Text("No saved work notes")
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
                .accessibilityIdentifier("visit-summary-no-notes-\(horse.name)")
        }
    }

    @ViewBuilder
    private func selectionLabel(_ title: LocalizedStringResource, value: LocalizedStringResource) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text(title)
                Text(value).foregroundStyle(ColorTokens.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent { Text(value) } label: { Text(title) }
        }
    }

    private func load() {
        model.load(in: context.container, library: library, now: appClock.now(), locale: locale, preferences: .standard)
    }

    private func saveChoices() -> Bool {
        let saved = model.save(in: .standard)
        showsSaveFailure = !saved
        return saved
    }
}

private struct VisitSummaryBillingSection: View {
    @Environment(\.locale) private var locale
    let billing: ClientVisitSummarySource.Billing
    @Binding var isIncluded: Bool

    var body: some View {
        Section {
            Toggle("Include Billing in PDF", isOn: $isIncluded)
                .accessibilityIdentifier("visit-summary-billing")
            RecordDetailField("Invoice Number", value: billing.invoiceNumber)
            switch billing.payment {
            case .paid:
                RecordDetailField("Payment Status") { Text("Paid") }
            case .due:
                if let amount = billing.formattedAmountDue(locale: locale) {
                    RecordDetailField(billing.coversMultipleVisits ? "Invoice Balance" : "Amount Due", value: amount)
                }
            }
        } header: {
            Text("Billing")
        } footer: {
            if billing.coversMultipleVisits { Text("This invoice also covers other visits.") }
        }
    }
}
