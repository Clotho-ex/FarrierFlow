import SwiftData
import SwiftUI

struct ClientVisitSummaryView: View {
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
    @State private var pendingRecipient: VisitSummaryRecipient?
    @State private var showsDiscard = false
    @State private var showsRecipientChange = false
    @FocusState private var editsNote: Bool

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
                        Picker("For", selection: Binding(get: { model.selection.recipient }, set: chooseRecipient)) {
                            Text("Choose Recipient").tag(VisitSummaryRecipient.unselected)
                            ForEach(source.clients) { client in
                                Text(verbatim: client.displayName).tag(VisitSummaryRecipient.client(client.id))
                            }
                            Text("Someone Else").tag(VisitSummaryRecipient.other)
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("visit-summary-recipient")
                        if model.selection.recipient != .unselected {
                            DisclosureGroup {
                                ForEach(model.availableHorses) { horse in
                                    Toggle(isOn: Binding(get: { model.selection.visitHorseIDs.contains(horse.id) },
                                                         set: { model.selectHorse(horse, selected: $0) })) {
                                        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                                            Text(verbatim: horse.name)
                                            if model.selection.recipient == .other,
                                               let client = source.clients.first(where: { $0.id == horse.clientID }) {
                                                Text(verbatim: client.name).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                                            }
                                        }
                                    }
                                    .accessibilityIdentifier("visit-summary-horse-\(horse.name)")
                                }
                            } label: {
                                selectionLabel("Horses", value: "\(model.selection.visitHorseIDs.count) selected")
                            }
                        }
                    }
                    if let billing = model.availableBilling, !model.selection.visitHorseIDs.isEmpty {
                        VisitSummaryBillingSection(billing: billing, isIncluded: Binding(
                            get: { model.includesBilling }, set: model.includeBilling
                        ))
                    } else if subscription.allowsMutations, let clientID = model.invoiceCreationClientID {
                        Section {
                            Button("Create Invoice", systemImage: "doc.badge.plus") {
                                editsNote = false
                                invoiceDraft = InvoiceDraftPresentation(clientID: clientID)
                            }
                            .accessibilityIdentifier("visit-summary-create-invoice")
                        } header: {
                            Text("Billing")
                        } footer: {
                            Text("Save an invoice to make billing available in this PDF.")
                        }
                    }
                    ForEach(model.availableHorses.filter { model.selection.visitHorseIDs.contains($0.id) }) { horse in
                        horseSection(horse)
                    }
                    if !model.selection.visitHorseIDs.isEmpty {
                        Section {
                            Toggle("Include Next Appointment", isOn: $model.selection.includesNextAppointment)
                                .accessibilityIdentifier("visit-summary-next-appointment")
                        } footer: {
                            Text("Safety notes stay private.")
                        }
                    }
                    retainedEdits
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
                    retainedEdits
                }.farrierFlowScrollBackground()
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Visit Summary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink("Preview", value: model.request)
                    .farrierFlowToolbarAction()
                    .disabled(model.request == nil)
                    .accessibilityIdentifier("visit-summary-preview")
            }
        }
        .keyboardDoneAccessory(isFocused: editsNote, identifier: "visit-summary-keyboard-done") { editsNote = false }
        .interactiveDismissDisabled(model.hasManualNoteEdits)
        .background {
            UnsavedChangesNavigationGuard(protectsEdits: model.hasManualNoteEdits) {
                editsNote = false
                showsDiscard = true
            }.frame(width: 0, height: 0)
        }
        .confirmationDialog("Discard Summary Edits?", isPresented: $showsDiscard, titleVisibility: .visible) {
            Button("Discard Edits", role: .destructive) { dismiss() }
                .accessibilityIdentifier("visit-summary-discard")
            Button("Keep Editing") { showsDiscard = false }
        }
        .confirmationDialog("Change Recipient?", isPresented: $showsRecipientChange, titleVisibility: .visible) {
            Button("Discard Edits and Change", role: .destructive) {
                if let pendingRecipient { model.selectRecipient(pendingRecipient) }
                pendingRecipient = nil
            }
            Button("Keep Editing") { pendingRecipient = nil }
        } message: { Text("Changing the recipient clears your summary edits and content choices.") }
        // Capturing this view's dismiss environment can cycle navigation on iOS 18.
        .navigationDestination(for: VisitSummaryPhotoRoute.self) { [model = self.model] route in
            VisitSummaryPhotoGalleryView(model: model, horseID: route.horseID)
        }
        .navigationDestination(for: VisitSummaryRequest.self) { request in
            VisitSummaryPreviewView(request: request)
        }
        .sheet(item: $invoiceDraft, onDismiss: load) { [visitID = model.visitID, presentation = $invoiceDraft] draft in
            NavigationStack {
                InvoiceCreationView(clientID: draft.clientID, initiallySelectedVisitID: visitID) { _ in
                    presentation.wrappedValue = nil
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { presentation.wrappedValue = nil }
                    }
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: scenePhase) { _, phase in if phase == .active { load() } }
    }

    private func horseSection(_ horse: ClientVisitSummarySource.Horse) -> some View {
        return Section {
            if horse.wasServiced {
                if horse.services.isEmpty { Text("No services recorded") }
                ForEach(Array(horse.services.enumerated()), id: \.offset) { _, service in
                    Text(verbatim: service)
                        .accessibilityIdentifier("visit-summary-service-\(horse.name)")
                }
            } else { Text("Not Serviced") }
            DisclosureGroup {
                TextEditor(text: Binding(get: { model.noteText(for: horse) }, set: { model.editNote($0, for: horse.id) }))
                    .frame(minHeight: 120)
                    .inputLimit(Binding(get: { model.noteText(for: horse) }, set: { model.editNote($0, for: horse.id) }), maximum: InputLimits.notes)
                    .focused($editsNote)
                    .accessibilityLabel("Client Notes for \(horse.name)")
                    .accessibilityIdentifier("visit-summary-note-editor-\(horse.name)")
                Toggle("Include Notes", isOn: Binding(get: { model.selection.noteIDs.contains(horse.id) }, set: {
                    if $0 { model.selection.noteIDs.insert(horse.id) } else { model.selection.noteIDs.remove(horse.id) }
                }))
                .accessibilityIdentifier("visit-summary-notes-\(horse.name)")
                if model.selection.noteIDs.contains(horse.id), TextNormalization.optional(model.noteText(for: horse)) == nil {
                    Text("Add client notes or turn off Include Notes.").font(.footnote)
                }
                Text("Edits apply to this summary only.").font(.footnote).foregroundStyle(ColorTokens.textSecondary)
            } label: {
                selectionLabel("Notes", value: model.selection.noteIDs.contains(horse.id) ? "Included" : "Not Included")
                    .accessibilityIdentifier("visit-summary-note-review-\(horse.name)")
            }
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
            if model.selection.includesNextAppointment {
                DisclosureGroup("Next Appointment") {
                    if let booking = horse.nextAppointment {
                        Text(booking.startDate, format: Date.FormatStyle(date: .abbreviated, time: .shortened,
                            timeZone: booking.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current).timeZone(.specificName(.short)))
                        Text(verbatim: booking.location)
                    } else { Text("No upcoming appointment") }
                }
            }
        } header: { Text(verbatim: horse.name) }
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

    @ViewBuilder private var retainedEdits: some View {
        if !model.retainedEdits.isEmpty {
            DisclosureGroup("Unshared Edits") {
                ForEach(model.retainedEdits) { edit in
                    VStack(alignment: .leading) {
                        Text(verbatim: edit.horseName).font(.headline)
                        Text(verbatim: edit.text).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func chooseRecipient(_ recipient: VisitSummaryRecipient) {
        guard recipient != model.selection.recipient else { return }
        editsNote = false
        if model.hasManualNoteEdits {
            pendingRecipient = recipient
            showsRecipientChange = true
        } else { model.selectRecipient(recipient) }
    }

    private func load() { model.load(in: context.container, library: library, now: appClock.now(), locale: locale) }
}

private struct VisitSummaryBillingSection: View {
    @Environment(\.locale) private var locale
    let billing: ClientVisitSummarySource.Billing
    @Binding var isIncluded: Bool

    var body: some View {
        Section {
            Toggle("Include Billing in PDF", isOn: $isIncluded)
                .accessibilityIdentifier("visit-summary-billing")
            LabeledContent("Invoice Number", value: billing.invoiceNumber)
            switch billing.payment {
            case .paid:
                LabeledContent("Payment Status") { Text("Paid") }
            case .due:
                if let amount = billing.formattedAmountDue(locale: locale) {
                    LabeledContent {
                        Text(verbatim: amount)
                    } label: {
                        Text(billing.coversMultipleVisits ? "Invoice Balance" : "Amount Due")
                    }
                }
            }
        } header: {
            Text("Billing")
        } footer: {
            if billing.coversMultipleVisits { Text("This invoice also covers other visits.") }
        }
    }
}
