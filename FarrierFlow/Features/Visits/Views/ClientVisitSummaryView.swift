import SwiftData
import SwiftUI

struct ClientVisitSummaryView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.appClock) private var appClock
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(PhotographLibrary.self) private var library
    @State private var model: ClientVisitSummaryModel
    @State private var photoRoute: VisitSummaryPhotoRoute?
    @State private var previewRequest: VisitSummaryRequest?
    @State private var showsDiscardConfirmation = false
    @State private var showsSaveFailure = false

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
                        recipientRow(source)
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
                    .listRowBackground(ColorTokens.recordSurface)
                    let selectedHorses = model.availableHorses.filter { model.selection.visitHorseIDs.contains($0.id) }
                    ForEach(selectedHorses) { horse in
                        horseSection(horse)
                    }
                    if let billing = model.availableBilling, !selectedHorses.isEmpty {
                        VisitSummaryBillingSection(billing: billing, isIncluded: Binding(
                            get: { model.includesBilling }, set: model.includeBilling
                        ))
                    }
                    if selectedHorses.contains(where: { $0.nextAppointment != nil }) {
                        Section {
                            Toggle("Include Next Appointment", isOn: $model.selection.includesNextAppointment)
                                .accessibilityIdentifier("visit-summary-next-appointment")
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }
                }
                .accessibilityIdentifier("visit-summary-form")
                .listRowSeparatorTint(ColorTokens.border)
                .farrierFlowScrollBackground()
            } else {
                Form {
                    ContentUnavailableView {
                        Label("Visit Unavailable", systemImage: "exclamationmark.circle")
                    } description: {
                        Text("A completed visit and its client details are needed to create a summary.")
                    } actions: {
                        Button("Retry", action: load)
                            .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
                    }
                    .listRowBackground(ColorTokens.recordSurface)
                }
                .farrierFlowScrollBackground()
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
        .alert("Discard Unsaved Changes?", isPresented: $showsDiscardConfirmation) {
            Button("Discard", role: .destructive) { dismiss() }
                .accessibilityIdentifier("visit-summary-discard")
            Button("Cancel", role: .cancel) {}
        }
        .alert("Summary Couldn’t Be Saved", isPresented: $showsSaveFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your choices are still here. Try saving again.")
        }
        .navigationDestination(item: $photoRoute) { [model = self.model] route in
            VisitSummaryPhotoGalleryView(model: model, horseID: route.horseID)
        }
        .navigationDestination(item: $previewRequest) { request in
            VisitSummaryPreviewView(request: request)
        }
        .onAppear(perform: load)
        .onChange(of: scenePhase) { _, phase in if phase == .active { load() } }
    }

    @ViewBuilder
    private func recipientRow(_ source: ClientVisitSummarySource) -> some View {
        let clients = source.clients
        if clients.count == 1, let client = clients.first {
            RecordDetailField("For", value: client.name)
                .accessibilityIdentifier("visit-summary-recipient-name")
        } else if clients.count > 1 {
            let selected = clients.first { model.selection.recipient == .client($0.id) }
            let selectedLabel = selected.map { source.recipientLabel(for: $0, locale: locale) }
            let ambiguousRecipients = Set(clients.filter {
                source.recipientIsAmbiguous(.client($0.id), locale: locale)
            }.map(\.id))
            Menu {
                ForEach(clients) { client in
                    let description = source.recipientLabel(for: client, locale: locale)
                    Button {
                        model.selectRecipient(.client(client.id))
                    } label: {
                        if client.id == selected?.id {
                            Label(description, systemImage: "checkmark")
                        } else {
                            Text(verbatim: description)
                        }
                    }
                    .accessibilityAddTraits(client.id == selected?.id ? .isSelected : [])
                    .disabled(ambiguousRecipients.contains(client.id))
                }
            } label: {
                LabeledContent {
                    HStack(spacing: SpacingTokens.tight) {
                        if let selectedLabel { Text(verbatim: selectedLabel) }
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
            .accessibilityValue(selectedLabel.map { Text(verbatim: $0) } ?? Text("Choose Recipient"))
            .accessibilityIdentifier("visit-summary-recipient")
            if !ambiguousRecipients.isEmpty {
                Text("Add a distinct phone number or email in Clients to tell matching recipients apart.")
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
                let includedCount = horse.photographs.filter { model.selection.photographIDs.contains($0.id) }.count
                let inclusion = Text("\(includedCount) of \(horse.photographs.count) included")
                Button {
                    photoRoute = VisitSummaryPhotoRoute(horseID: horse.id)
                } label: {
                    HStack(spacing: SpacingTokens.compact) {
                        VisitPhotoRowLabel(items: horse.photographs.map(\.item), library: library) {
                            inclusion
                        }
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("visit-summary-photo-stack-\(horse.name)")
                .accessibilityLabel("Review photos for \(horse.name)")
                .accessibilityValue(inclusion)
            }
            if model.selection.includesNextAppointment, let booking = horse.nextAppointment {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text("Next Appointment")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    let zone = booking.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone
                    let formatter = RecordDateFormatter(now: appClock.now(), calendar: calendar, locale: locale, timeZone: zone)
                    let zoneName = zone.abbreviation(for: booking.startDate) ?? zone.identifier
                    Text("\(formatter.dateTime(booking.startDate)) \(zoneName)")
                    Text(verbatim: booking.location)
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("visit-summary-booking-\(horse.name)")
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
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
        .listRowBackground(ColorTokens.recordSurface)
    }
}
