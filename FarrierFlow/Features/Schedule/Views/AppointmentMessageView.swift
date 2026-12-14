import MessageUI
import SwiftData
import SwiftUI

struct AppointmentMessageView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var model: AppointmentMessageModel
    @State private var didLoad = false
    @State private var showsReplacement = false
    @State private var showsDiscard = false
    @State private var delivery: Delivery?
    @State private var deliveryFailure: FeatureAlert?
    @State private var previewRevision = 0
    @State private var showsHorses = false
    @State private var showsOptions = false
    @FocusState private var editsBody: Bool

    private struct Delivery: Identifiable {
        let id = UUID()
        let payload: AppointmentMessagePayload
        let method: Method
    }

    private enum Method { case text, email, share }

    init(appointmentID: PersistentIdentifier) {
        _model = State(initialValue: AppointmentMessageModel(appointmentID: appointmentID))
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.isLoading {
                ProgressView("Loading Appointment…")
            } else if let source = model.source {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    messageForm(source: source, now: appClock.now())
                }
            } else {
                VStack {
                    ContentUnavailableView {
                        Label("Appointment Unavailable", systemImage: "calendar.badge.exclamationmark")
                    } description: {
                        Text("The appointment and its client details couldn’t be loaded.")
                    } actions: { Button("Retry", action: load) }
                    if model.hasDraft {
                        Form {
                            Section {
                                TextEditor(text: $model.body)
                                    .frame(minHeight: 200)
                                    .focused($editsBody)
                                    .accessibilityLabel("Message Draft")
                                    .accessibilityIdentifier("appointment-message-body")
                            } header: { Text("Draft Text") } footer: {
                                Text("Your text is retained. Reload the appointment before sharing.")
                            }
                        }
                        .farrierFlowScrollBackground()
                    }
                }
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Message Client")
        .toolbarTitleDisplayMode(.inline)
        .keyboardDoneAccessory(isFocused: editsBody, identifier: "appointment-message-keyboard-done") { editsBody = false }
        .toolbar(.hidden, for: .tabBar)
        .background {
            UnsavedChangesNavigationGuard(protectsEdits: model.hasManualEdits) {
                editsBody = false
                showsDiscard = true
            }
            .frame(width: 0, height: 0)
        }
        .confirmationDialog("Replace Edited Draft?", isPresented: $showsReplacement, titleVisibility: .visible) {
            Button("Replace Draft", role: .destructive) { generate(replacingEdits: true) }
                .accessibilityIdentifier("appointment-message-replace")
            // Popovers omit cancel-role actions; keep this choice visible.
            Button("Keep Editing") { showsReplacement = false }
        } message: { Text("Replacing the draft removes your text edits and uses the current choices.") }
        .confirmationDialog("Discard Message Draft?", isPresented: $showsDiscard, titleVisibility: .visible) {
            Button("Discard Draft", role: .destructive) { dismiss() }
                .accessibilityIdentifier("appointment-message-discard")
            Button("Keep Editing") { showsDiscard = false }
        }
        .sheet(item: $delivery, onDismiss: {
            if let deliveryFailure {
                self.deliveryFailure = nil
                model.alert = deliveryFailure
            }
        }) { item in
            switch item.method {
            case .text:
                AppointmentSMSComposer(payload: item.payload) { result in
                    deliveryFailure = result == .failed
                        ? FeatureAlert(title: "Message Not Sent", message: "Your draft is still here. You can edit it and try again.") : nil
                    delivery = nil
                }
            case .email:
                AppointmentEmailComposer(payload: item.payload) { didFail in
                    deliveryFailure = didFail
                        ? FeatureAlert(title: "Email Not Sent", message: "Your draft is still here. You can edit it and try again.") : nil
                    delivery = nil
                }
            case .share:
                AppointmentMessageShareSheet(bodyText: item.payload.body) { didFail in
                    deliveryFailure = didFail
                        ? FeatureAlert(title: "Couldn’t Share Draft", message: "Your draft is still here. You can edit it and try again.") : nil
                    delivery = nil
                }
            }
        }
        .onAppear {
            if !didLoad { didLoad = true; load() }
            else { model.checkForChanges(in: context) }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.checkForChanges(in: context) } }
        .onReceive(ModelSaveChanges.publisher(in: context.container, entities: [
            "Appointment", "AppointmentHorse", "Barn", "Horse", "Client", "Visit", "BusinessProfile"
        ])) { model.checkForChanges(in: context) }
        .alert(item: $model.alert) { Alert(title: Text($0.title), message: Text($0.message)) }
    }

    private func messageForm(source: AppointmentMessageSource, now: Date) -> some View {
        @Bindable var model = model
        return ScrollViewReader { proxy in
            Form {
                if model.needsReload {
                    Section {
                        Text("Appointment changed.")
                        Button("Reload Appointment", action: load)
                            .accessibilityIdentifier("appointment-message-reload")
                    }
                }
                Section {
                    Picker("To", selection: Binding(get: { model.options.recipient }, set: {
                        model.selectRecipient($0)
                        showsHorses = $0 == .other
                    })) {
                        Text("Choose Recipient").tag(AppointmentMessageRecipient.unselected)
                        ForEach(source.clients) { client in
                            Text(verbatim: client.name).tag(AppointmentMessageRecipient.client(client.id))
                        }
                        Text("Someone Else").tag(AppointmentMessageRecipient.other)
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("appointment-message-recipient")
                    DisclosureGroup(isExpanded: $showsHorses) {
                        ForEach(model.availableHorses) { horse in
                            Toggle(isOn: Binding(get: { model.options.horseIDs.contains(horse.id) },
                                set: { model.selectHorse(horse.id, selected: $0) })) {
                                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                                    Text(verbatim: horse.name)
                                    if model.options.recipient == .other,
                                       let owner = source.clients.first(where: { $0.id == horse.clientID }) {
                                        Text(verbatim: owner.name).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                                    }
                                }
                            }
                            .accessibilityIdentifier("appointment-message-horse-\(horse.name)")
                        }
                        if model.options.horseIDs.isEmpty {
                            Text("Select at least one horse.")
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                    } label: {
                        LabeledContent {
                            Text(model.availableHorses.filter { model.options.horseIDs.contains($0.id) }.map(\.name).formatted(.list(type: .and).locale(locale)))
                                .fixedSize(horizontal: false, vertical: true)
                        } label: { Text("Horses") }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("appointment-message-horses")
                    }
                    Picker("Template", selection: $model.options.kind) {
                        ForEach(AppointmentMessageKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("appointment-message-kind")
                }
                if model.options.kind == .runningLate {
                    arrivalControls(now: now)
                        .environment(\.timeZone, source.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone)
                }
                if source.timeZoneIdentifier == nil {
                    Section {
                        Text("This appointment has no saved time zone. Edit the appointment to confirm the time zone at the service location before sending.")
                            .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                    }
                }
                if source.address != nil || source.arrivalNotes != nil || source.appointmentNotes != nil {
                    Section {
                        DisclosureGroup(isExpanded: $showsOptions) {
                            if source.address != nil { Toggle("Include Address", isOn: $model.options.includesAddress) }
                            if let notes = source.arrivalNotes {
                                AppointmentMessageNoteReview(title: "Arrival Notes", inclusionTitle: "Include Arrival Notes",
                                    notes: notes, included: $model.options.includesArrivalNotes, identifier: "appointment-message-arrival")
                            }
                            if let notes = source.appointmentNotes {
                                AppointmentMessageNoteReview(title: "Appointment Notes", inclusionTitle: "Include Appointment Notes",
                                    notes: notes, included: $model.options.includesAppointmentNotes, identifier: "appointment-message-appointment")
                            }
                        } label: {
                            Text("Options").accessibilityIdentifier("appointment-message-options")
                        }
                    }
                }
                if !model.hasDraft || model.needsDraftUpdate {
                    Section {
                        Button {
                            editsBody = false
                            if model.hasManualEdits { showsReplacement = true }
                            else { generate() }
                        } label: {
                            Text(model.hasDraft ? LocalizedStringResource("Update Message") : LocalizedStringResource("Create Message"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .disabled(!model.canGenerate || model.arrivalGuidance(now: now) != nil)
                        .accessibilityIdentifier("appointment-message-generate")
                    }
                }
                if let preview = model.preview {
                    draftPreview(preview, now: now)
                }
            }
            .onChange(of: model.options) { _, _ in
                model.refreshDraftIfUnedited(now: appClock.now(), calendar: calendar, locale: locale)
            }
            .accessibilityIdentifier("appointment-message-form")
            .scrollDismissesKeyboard(.interactively)
            .farrierFlowScrollBackground()
            .onChange(of: previewRevision) { _, _ in
                proxy.scrollTo("appointment-message-preview", anchor: .top)
            }
        }
    }

    private func arrivalControls(now: Date) -> some View {
        @Bindable var model = model
        return Section {
            Text("Arrive in")
            ViewThatFits(in: .horizontal) {
                HStack { arrivalShortcuts() }
                VStack(alignment: .leading) { arrivalShortcuts() }
            }
            .buttonStyle(.bordered)
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text("Estimated Arrival").accessibilityHidden(true)
                DatePicker("Estimated Arrival", selection: $model.options.arrivalDate,
                    displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .accessibilityLabel("Estimated Arrival")
                    .accessibilityIdentifier("appointment-message-arrival")
            }
            if let guidance = model.arrivalGuidance(now: now) {
                Text(guidance)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityIdentifier("appointment-message-arrival-guidance")
            }
        }
    }

    private func arrivalShortcuts() -> some View {
        ForEach([15, 30, 60], id: \.self) { minutes in
            Button("\(minutes) min") {
                model.selectArrival(minutesFromNow: minutes, now: appClock.now())
            }
            .accessibilityLabel("Arrive in \(minutes) minutes")
            .accessibilityIdentifier("appointment-message-arrive-\(minutes)")
        }
    }

    private func draftPreview(_ preview: AppointmentMessageDraftSnapshot, now: Date) -> some View {
        @Bindable var model = model
        return Group {
            Section {
                if preview.recipient != model.options.recipient || preview.client != model.selectedClient {
                    summaryValue("Written for", value: preview.client?.name ?? String(localized: "Someone Else", locale: locale))
                        .accessibilityIdentifier("appointment-message-preview-recipient")
                }
                if model.needsDraftUpdate {
                    Label("Choices changed. Update the draft.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityIdentifier("appointment-message-preview-stale")
                }
                TextEditor(text: $model.body)
                    .frame(minHeight: 180)
                    .focused($editsBody)
                    .accessibilityLabel("Message Draft")
                    .accessibilityIdentifier("appointment-message-body")
                if TextNormalization.optional(model.body) == nil {
                    Text("Write a message before sharing.")
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityIdentifier("appointment-message-empty-guidance")
                }
            }
            .id("appointment-message-preview")
            Section {
                Button { share(using: .text) } label: {
                    deliveryLabel(preview.client.map { String(localized: "Review Text to \($0.name)") }
                        ?? String(localized: "Review Text Message"), destination: preview.client?.phone, symbol: "message")
                }
                .accessibilityIdentifier("appointment-message-sms")
                Button { share(using: .email) } label: {
                    deliveryLabel(preview.client.map { String(localized: "Review Email to \($0.name)") }
                        ?? String(localized: "Review Email"), destination: preview.client?.email, symbol: "envelope")
                }
                .accessibilityIdentifier("appointment-message-email")
                Button("Other Apps", systemImage: "square.and.arrow.up") { share(using: .share) }
                    .accessibilityIdentifier("appointment-message-share")
            } footer: {
                Text("Review the recipient before sending.")
            }
            .disabled(!model.canShare || model.arrivalGuidance(now: now) != nil || delivery != nil)
        }
    }

    @ViewBuilder
    private func summaryValue(_ title: LocalizedStringResource, value: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text(title).foregroundStyle(ColorTokens.textSecondary)
                Text(verbatim: value)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent { Text(verbatim: value) } label: { Text(title) }
        }
    }

    private func deliveryLabel(_ title: String, destination: String?, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text(title)
                if let destination {
                    Text(verbatim: destination).font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: { Image(systemName: symbol) }
    }

    private func load() { model.load(in: context, now: appClock.now(), calendar: calendar, locale: locale) }
    private func generate(replacingEdits: Bool = false) {
        if model.generateDraft(now: appClock.now(), calendar: calendar, locale: locale, replacingEdits: replacingEdits) {
            previewRevision += 1
        }
    }
    private func share(using method: Method) {
        guard delivery == nil else { return }
        editsBody = false
        guard method != .text || MFMessageComposeViewController.canSendText() else {
            model.alert = FeatureAlert(title: "Messages Unavailable", message: "Use Other Apps to choose another messaging app.")
            return
        }
        guard let payload = model.prepareShare(in: context, now: appClock.now()) else { return }
        if method == .email, !MFMailComposeViewController.canSendMail() {
            guard let url = payload.emailURL else { emailUnavailable(); return }
            openURL(url) { accepted in if !accepted { emailUnavailable() } }
        } else {
            delivery = Delivery(payload: payload, method: method)
        }
    }

    private func emailUnavailable() {
        model.alert = FeatureAlert(title: "Email Unavailable",
            message: "Set up an email app or use Other Apps. Your text is still here.")
    }
}

private struct AppointmentMessageNoteReview: View {
    let title: LocalizedStringResource
    let inclusionTitle: LocalizedStringResource
    let notes: String
    @Binding var included: Bool
    let identifier: String

    var body: some View {
        DisclosureGroup {
            Text(verbatim: notes).textSelection(.enabled)
            Toggle(isOn: $included) { Text(inclusionTitle) }
                .accessibilityIdentifier("\(identifier)-notes")
        } label: {
            LabeledContent {
                if included { Text("Included") }
                else { Text("Not Included") }
            } label: { Text(title) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .accessibilityIdentifier("\(identifier)-review")
        }
    }
}
