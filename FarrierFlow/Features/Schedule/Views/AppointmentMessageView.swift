import MessageUI
import SwiftData
import SwiftUI
import UIKit

struct AppointmentMessageView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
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
    @State private var showedSoftwareKeyboard = false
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
            if #available(iOS 26, *) {
                AppointmentMessageFormattingHost(model: model, focus: $editsBody) { editor in
                    messageContent(editor)
                }
            } else {
                messageContent(TextEditor(text: $model.body))
                    .keyboardDoneAccessory(isFocused: editsBody, identifier: "appointment-message-keyboard-done") {
                        editsBody = false
                    }
            }
        }
        .gesture(MessageKeyboardDismissSwipe(isEnabled: editsBody) { editsBody = false })
        .farrierFlowScreenBackground()
        .navigationTitle("Message Client")
        .toolbarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .background {
            UnsavedChangesNavigationGuard(protectsEdits: model.hasManualEdits) {
                editsBody = false
                showsDiscard = true
            }
            .frame(width: 0, height: 0)
        }
        .actionConfirmation(
            "Replace Edited Draft?", isPresented: $showsReplacement, actionTitle: "Replace",
            role: .destructive, actionIdentifier: "appointment-message-replace",
            message: Text("This uses the current choices and discards your edits.")
        ) {
            generate(replacingEdits: true)
        }
        .actionConfirmation(
            "Discard Message Draft?", isPresented: $showsDiscard, actionTitle: "Discard",
            role: .destructive, actionIdentifier: "appointment-message-discard"
        ) {
            dismiss()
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
        .onReturnFromBackground { model.checkForChanges(in: context) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            if editsBody { showedSoftwareKeyboard = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            if showedSoftwareKeyboard { editsBody = false }
            showedSoftwareKeyboard = false
        }
        .onReceive(ModelSaveChanges.publisher(in: context.container, entities: [
            "Appointment", "AppointmentHorse", "Barn", "Horse", "Client", "Visit", "BusinessProfile"
        ])) { model.checkForChanges(in: context) }
        .alert(item: $model.alert) { Alert(title: Text($0.title), message: Text($0.message)) }
    }

    @ViewBuilder
    private func messageContent<Editor: View>(_ editor: Editor) -> some View {
        if model.isLoading {
            ProgressView("Loading Appointment…")
        } else if let source = model.source {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                messageForm(source: source, now: appClock.now(), editor: editor)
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
                            draftEditor(editor)
                        } header: { Text("Draft Text") } footer: {
                            Text("Your text is retained. Reload the appointment before sharing.")
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .listRowSeparatorTint(ColorTokens.border)
                    .farrierFlowScrollBackground()
                }
            }
        }
    }

    private func draftEditor(_ editor: some View) -> some View {
        editor
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.always)
            .frame(minHeight: 180)
            .focused($editsBody)
            .accessibilityLabel("Message Draft")
            .accessibilityIdentifier("appointment-message-body")
    }

    private func messageForm<Editor: View>(source: AppointmentMessageSource, now: Date, editor: Editor) -> some View {
        @Bindable var model = model
        return ScrollViewReader { proxy in
            Form {
                if model.needsReload {
                    Section {
                        Text("Appointment changed.")
                        Button("Reload Appointment", action: load)
                            .accessibilityIdentifier("appointment-message-reload")
                    }
                    .listRowBackground(ColorTokens.recordSurface)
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
                .listRowBackground(ColorTokens.recordSurface)
                if model.options.kind == .runningLate {
                    arrivalControls(now: now)
                        .environment(\.timeZone, source.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone)
                }
                if source.timeZoneIdentifier == nil {
                    Section {
                        Text("This appointment has no saved time zone. Edit the appointment to confirm the time zone at the service location before sending.")
                            .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                    }
                    .listRowBackground(ColorTokens.recordSurface)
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
                    .listRowBackground(ColorTokens.recordSurface)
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
                    .listRowBackground(ColorTokens.recordSurface)
                }
                if let preview = model.preview {
                    draftPreview(preview, now: now, editor: editor)
                }
            }
            .onChange(of: model.options) { _, _ in
                model.refreshDraftIfUnedited(now: appClock.now(), calendar: calendar, locale: locale)
            }
            .accessibilityIdentifier("appointment-message-form")
            .scrollDismissesKeyboard(.interactively)
            .listRowSeparatorTint(ColorTokens.border)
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
        .listRowBackground(ColorTokens.recordSurface)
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

    private func draftPreview<Editor: View>(_ preview: AppointmentMessageDraftSnapshot, now: Date, editor: Editor) -> some View {
        Group {
            Section {
                if preview.recipient != model.options.recipient || preview.client != model.selectedClient {
                    RecordDetailField("Written for", value: preview.client?.name ?? String(localized: "Someone Else", locale: locale))
                        .accessibilityIdentifier("appointment-message-preview-recipient")
                }
                if model.needsDraftUpdate {
                    Label("Choices changed. Update the draft.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityIdentifier("appointment-message-preview-stale")
                }
                draftEditor(editor)
                if TextNormalization.optional(model.body) == nil {
                    Text("Write a message before sharing.")
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityIdentifier("appointment-message-empty-guidance")
                }
            }
            .listRowBackground(ColorTokens.recordSurface)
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
            .listRowBackground(ColorTokens.recordSurface)
            .disabled(!model.canShare || model.arrivalGuidance(now: now) != nil || delivery != nil)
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

private struct MessageKeyboardDismissSwipe: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let dismiss: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = false
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        pan.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        // Native scrolling moves the keyboard. Finish dismissal for short drafts and hardware keyboards.
        if pan.state == .ended, pan.translation(in: nil).y > 64 { dismiss() }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return velocity.y > abs(velocity.x) * 1.25
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

@available(iOS 26, *)
private struct AppointmentMessageFormattingHost<Content: View>: View {
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: AppointmentMessageModel
    let focus: FocusState<Bool>.Binding
    @ViewBuilder let content: (TextEditor) -> Content
    @State private var selection = AttributedTextSelection()

    var body: some View {
        content(TextEditor(text: $model.formattedBody, selection: $selection))
            .onChange(of: model.preview) { _, _ in selection = AttributedTextSelection() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focus.wrappedValue {
                    formattingBar
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
    }

    private var formattingBar: some View {
        HStack(spacing: 0) {
            ForEach(Style.allCases, id: \.self) { style in
                let active = isActive(style)
                Button {
                    model.formattedBody.transformAttributes(in: &selection) { attributes in
                        style.set(!active, on: &attributes)
                    }
                } label: {
                    controlIcon(style.symbol)
                        .foregroundStyle(active ? ColorTokens.brandActionText : ColorTokens.textPrimary)
                }
                .accessibilityLabel(style.title)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("appointment-message-format-\(style.rawValue)")
            }
            listButton("Bulleted List", symbol: "list.bullet", identifier: "bullets", style: .bullets)
            listButton("Numbered List", symbol: "list.number", identifier: "numbers", style: .numbers)
            Spacer(minLength: 0)
            Button {
                focus.wrappedValue = false
            } label: {
                controlIcon("keyboard.chevron.compact.down")
            }
            .accessibilityLabel("Done")
            .accessibilityHint("Dismisses the keyboard")
            .accessibilityIdentifier("appointment-message-keyboard-done")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, SpacingTokens.compact)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, SpacingTokens.standard)
        .padding(.vertical, SpacingTokens.compact)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("appointment-message-format-toolbar")
    }

    private func listButton(_ title: LocalizedStringKey, symbol: String, identifier: String,
                            style: AppointmentMessageListStyle) -> some View {
        Button {
            style.apply(to: &model.formattedBody, selection: &selection)
        } label: {
            controlIcon(symbol)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("appointment-message-format-\(identifier)")
    }

    private func controlIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .frame(width: SpacingTokens.minimumTouchTarget, height: SpacingTokens.minimumTouchTarget)
            .contentShape(.rect)
    }

    private func isActive(_ style: Style) -> Bool {
        let text = model.formattedBody
        switch selection.indices(in: text) {
        case .insertionPoint:
            return style.isActive(in: selection.typingAttributes(in: text), context: fontContext)
        case .ranges:
            return selection.attributes(in: text).allSatisfy { style.isActive(in: $0, context: fontContext) }
        }
    }

    private enum Style: String, CaseIterable {
        case bold, italic, underline

        var title: LocalizedStringKey {
            switch self {
            case .bold: "Bold"
            case .italic: "Italic"
            case .underline: "Underline"
            }
        }

        var symbol: String { rawValue }

        func isActive(in attributes: AttributeContainer, context: Font.Context) -> Bool {
            switch self {
            case .bold: attributes.swiftUI.font?.resolve(in: context).isBold == true
            case .italic: attributes.swiftUI.font?.resolve(in: context).isItalic == true
            case .underline: attributes.swiftUI.underlineStyle != nil
            }
        }

        func set(_ active: Bool, on attributes: inout AttributeContainer) {
            switch self {
            case .bold: attributes.swiftUI.font = (attributes.swiftUI.font ?? .body).bold(active)
            case .italic: attributes.swiftUI.font = (attributes.swiftUI.font ?? .body).italic(active)
            case .underline: attributes.swiftUI.underlineStyle = active ? .single : nil
            }
        }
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
