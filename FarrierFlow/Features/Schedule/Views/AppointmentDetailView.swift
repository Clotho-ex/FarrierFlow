import SwiftData
import SwiftUI

private nonisolated struct AppointmentMessageRoute: Hashable {
    let appointmentID: PersistentIdentifier
}

struct AppointmentDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appClock) private var appClock
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model = AppointmentDetailModel()
    @State private var showsEditor = false
    @State private var showsDeleteConfirmation = false
    @State private var didDeleteScheduledVisit = false
    @State private var pendingCompletedVisitID: PersistentIdentifier?
    @State private var nextAppointmentVisitID: PersistentIdentifier?
    // Day changes must refresh actions even when the saved appointment is unchanged.
    @State private var reviewBoundary = Date.distantPast
    @State private var didPerformInitialAction = false

    let appointmentID: PersistentIdentifier
    private let onVisitCompleted: (() -> Void)?
    private let initialAction: AppointmentDetailAction?

    init(
        appointmentID: PersistentIdentifier,
        initialAction: AppointmentDetailAction? = nil,
        onVisitCompleted: (() -> Void)? = nil
    ) {
        self.appointmentID = appointmentID
        self.onVisitCompleted = onVisitCompleted
        self.initialAction = initialAction
    }

    var body: some View {
        Group {
            if let detail = model.detail {
                List {
                    Section {
                        AppointmentSummaryHeader(
                            startDate: detail.startDate,
                            duration: detail.expectedDurationMinutes,
                            serviceLocation: detail.barnName
                                ?? String(localized: "Unavailable", locale: locale),
                            status: AppointmentDisplayStatus(visit: detail.visit, requiresReview: requiresReview(detail))
                        )
                        .environment(\.timeZone, detail.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone)
                        if let identifier = detail.timeZoneIdentifier, let zone = TimeZone(identifier: identifier), zone != calendar.timeZone {
                            Text(verbatim: identifier.replacingOccurrences(of: "_", with: " "))
                                .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    if let visit = detail.visit, visit.completedAt != nil {
                        Section {
                            Button {
                                model.present(visitID: visit.id, completedAt: visit.completedAt)
                            } label: {
                                LabeledContent {
                                    Image(systemName: "arrow.right")
                                        .accessibilityHidden(true)
                                } label: {
                                    Text("View Completed Visit")
                                }
                            }
                            .foregroundStyle(ColorTokens.textPrimary)
                            .accessibilityIdentifier("visit-view-action")
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }

                    if detail.visit == nil, subscription.allowsMutations {
                        Section {
                            Button {
                                guard subscription.allowsMutations else { return }
                                model.startVisit(
                                    now: appClock.now(),
                                    in: context.container,
                                    analyticsClient: analyticsClient
                                )
                            } label: {
                                AppointmentActionLabel(
                                    title: requiresReview(detail) ? "Record Work" : "Start Visit",
                                    systemImage: "arrow.right"
                                )
                            }
                            .farrierFlowPrimaryAction()
                            .controlSize(.large)
                            .accessibilityIdentifier("visit-start-action")
                        }
                        .listRowInsets(
                            EdgeInsets(
                                top: 0,
                                leading: 20,
                                bottom: SpacingTokens.standard,
                                trailing: 20
                            )
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    if requiresReview(detail), subscription.allowsMutations {
                        Section {
                            if let visit = detail.visit {
                                Button("Resume Visit") {
                                    guard subscription.allowsMutations else { return }
                                    model.present(visitID: visit.id, completedAt: visit.completedAt)
                                }
                                .accessibilityIdentifier("appointment-review-resume")
                            }
                            Button("Reschedule") {
                                showsEditor = true
                            }
                            .accessibilityIdentifier("appointment-review-reschedule")
                            Button("Cancel Appointment", role: .destructive) {
                                showsDeleteConfirmation = true
                            }
                            .foregroundStyle(ColorTokens.destructive)
                            .accessibilityIdentifier("appointment-review-cancel")
                        } header: {
                            Text("Review Appointment").recordSectionHeading()
                        } footer: {
                            Text("This appointment is from a previous day and has no completed visit. Choose what to do next.")
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }

                    if detail.visit?.completedAt == nil {
                        Section {
                            NavigationLink(value: AppointmentMessageRoute(appointmentID: appointmentID)) {
                                Label("Message Client", systemImage: "message")
                            }
                                .accessibilityIdentifier("appointment-message-action")
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }

                    RecordSection(Text("Horses")) {
                        if let name = detail.sharedClientName {
                            Text(verbatim: name).foregroundStyle(ColorTokens.textSecondary)
                                .accessibilityIdentifier("appointment-shared-owner")
                        }
                        ForEach(detail.horses) { horse in
                            if let horseName = horse.name {
                                VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                                    VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                                        Text(verbatim: horseName)
                                            .font(Typography.recordTitle)
                                        if detail.visit?.completedAt == nil, let serviceName = horse.plannedServiceName {
                                            Text(verbatim: serviceName)
                                                .foregroundStyle(ColorTokens.textSecondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                                .accessibilityLabel("Planned service: \(serviceName)")
                                                .accessibilityIdentifier("appointment-planned-service-\(horseName)")
                                        }
                                        if detail.sharedClientName == nil {
                                            Text(verbatim: horse.clientName ?? String(localized: "Client unavailable", locale: locale))
                                                .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if let safetyNotes = horse.safetyNotes {
                                            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                                                Image(systemName: "exclamationmark.triangle")
                                                    .foregroundStyle(ColorTokens.warning)
                                                    .accessibilityHidden(true)
                                                Text(verbatim: safetyNotes)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            .font(.subheadline)
                                            .foregroundStyle(ColorTokens.textPrimary)
                                            .accessibilityElement(children: .combine)
                                            .accessibilityLabel("Safety note for \(horseName): \(safetyNotes)")
                                            .accessibilityIdentifier("appointment-safety-\(horseName)")
                                        }
                                    }
                                }
                            } else {
                                Text("Horse unavailable")
                                    .foregroundStyle(ColorTokens.textSecondary)
                            }
                        }
                    }
                    .listRowBackground(ColorTokens.recordSurface)

                    if hasSupplementalDetails(detail) {
                        RecordSection(Text("Details")) {
                            if let address = detail.barnAddress {
                                ServiceLocationAddress(address: address, title: "Directions")
                                    .accessibilityIdentifier("appointment-detail-address")
                            }
                            if let arrivalNotes = detail.barnContactNotes {
                                RecordDetailField("Arrival Notes") { Text(arrivalNotes) }
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier(
                                        "appointment-detail-arrival-notes"
                                    )
                            }
                            if let notes = TextNormalization.optional(detail.notes ?? "") {
                                AppointmentNoteView(note: notes)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityIdentifier("appointment-detail-notes")
                            }
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }

                    if detail.visit?.completedAt != nil,
                       detail.horses.contains(where: { $0.plannedServiceName != nil }) {
                        Section {
                            DisclosureGroup {
                                ForEach(detail.horses) { horse in
                                    if let serviceName = horse.plannedServiceName {
                                        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                                            Text(verbatim: horse.name ?? String(localized: "Horse unavailable", locale: locale))
                                                .font(.subheadline)
                                                .foregroundStyle(ColorTokens.textSecondary)
                                            Text(serviceName)
                                        }
                                        .accessibilityElement(children: .combine)
                                        .accessibilityIdentifier("appointment-original-plan-\(horse.name ?? "unavailable")")
                                    }
                                }
                            } label: {
                                Text("Original Planned Services")
                                    .accessibilityIdentifier("appointment-original-plan")
                            }
                        }
                        .listRowBackground(ColorTokens.recordSurface)
                    }

                }
                .listSectionSpacing(.custom(SpacingTokens.standard))
                .contentMargins(.top, 0, for: .scrollContent)
                .listRowSeparatorTint(ColorTokens.border)
                .farrierFlowScrollBackground()
                .navigationTitle("Appointment")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if let visit = detail.visit, visit.completedAt == nil, !requiresReview(detail) {
                            Button(subscription.allowsMutations ? "Resume Visit" : "View Visit") {
                                if !subscription.allowsMutations {
                                    model.visitPresentation = .detail(visit.id)
                                } else {
                                    model.present(
                                        visitID: visit.id,
                                        completedAt: visit.completedAt
                                    )
                                }
                            }
                            .accessibilityIdentifier(
                                subscription.allowsMutations ? "visit-resume-action" : "visit-view-action"
                            )
                        }
                        if subscription.allowsMutations {
                            if detail.visit?.completedAt == nil {
                                Button("Edit") { showsEditor = true }
                                    .accessibilityIdentifier("appointment-edit-action")
                            }
                            Menu {
                                if detail.visit?.completedAt != nil {
                                    Button("Edit Appointment", systemImage: "pencil") { showsEditor = true }
                                        .accessibilityIdentifier("appointment-edit-action")
                                }
                                Button(
                                    requiresReview(detail) ? "Cancel Appointment" : "Delete Appointment",
                                    systemImage: "trash",
                                    role: .destructive
                                ) {
                                    showsDeleteConfirmation = true
                                }
                                .accessibilityIdentifier("appointment-delete-action")
                            } label: {
                                Label(
                                    "Appointment Actions",
                                    systemImage: "ellipsis"
                                )
                            }
                            .tint(ColorTokens.textSecondary)
                            .accessibilityIdentifier("appointment-actions-menu")
                        }
                    }
                }
                .sheet(isPresented: $showsEditor, onDismiss: reload) {
                    AppointmentEditorDestination(appointmentID: appointmentID)
                        .dynamicTypeSize(dynamicTypeSize)
                }
                .recordDeletionConfirmation(
                    .appointment(appointmentID), isPresented: $showsDeleteConfirmation,
                    title: requiresReview(detail) ? "Cancel Appointment?" : "Delete Appointment?",
                    confirmationTitle: requiresReview(detail) ? "Cancel Appointment" : "Delete Appointment",
                    accessibilityPrefix: requiresReview(detail) ? "appointment-cancel" : "appointment-delete", alert: $model.alert
                ) { dismiss() }
            } else {
                ContentUnavailableView(
                    "Appointment Unavailable",
                    systemImage: "exclamationmark.circle"
                )
            }
        }
        .navigationDestination(for: AppointmentMessageRoute.self) { route in
            AppointmentMessageView(appointmentID: route.appointmentID)
        }
        .onAppear(perform: reload)
        .task {
            guard !didPerformInitialAction, let initialAction else { return }
            didPerformInitialAction = true
            reload()
            guard subscription.allowsMutations, let detail = model.detail else { return }
            switch initialAction {
            case .recordWork:
                model.recordOrResumeVisit(now: appClock.now(), in: context.container, analyticsClient: analyticsClient)
            case .reschedule:
                if detail.visit?.completedAt == nil { showsEditor = true }
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        .onChange(of: calendar) { _, _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            reload()
        }
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
        .sheet(item: editorPresentation, onDismiss: handleVisitEditorDismissal) { presentation in
            if case let .editor(visitID) = presentation {
                VisitEditorView(
                    visitID: visitID,
                    container: context.container,
                    onScheduledVisitDeleted: { didDeleteScheduledVisit = true },
                    onCompleted: { completedVisitID in
                        pendingCompletedVisitID = completedVisitID
                    }
                )
            }
        }
        .sheet(
            isPresented: nextAppointmentIsPresented,
            onDismiss: handleNextAppointmentDismissal
        ) {
            if let nextAppointmentVisitID {
                NextAppointmentAssistantView(visitID: nextAppointmentVisitID)
            }
        }
        .sheet(item: detailPresentation, onDismiss: reload) { presentation in
            if case let .detail(visitID) = presentation {
                VisitDetailView(
                    visitID: visitID,
                    container: context.container,
                    showsDismissAction: true
                )
            }
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
    }

    private func requiresReview(_ detail: AppointmentDetail) -> Bool {
        detail.visit?.completedAt == nil && detail.startDate < reviewBoundary
    }

    private func reload() {
        reviewBoundary = CalendarRules.scheduleBoundary(now: appClock.now(), calendar: calendar)
        // Editor saves can publish before its deletion callback. Refresh or
        // leave this detail after the editor closes.
        guard !didDeleteScheduledVisit, model.editorPresentation == nil else { return }
        // Visit start and progress actions use their own contexts. Rebuild the
        // value detail in a fresh context so stale state cannot leave a Start
        // Visit action visible.
        model.load(id: appointmentID, in: ModelContext(context.container))
    }

    private func hasSupplementalDetails(_ detail: AppointmentDetail) -> Bool {
        detail.barnAddress != nil
            || detail.barnContactNotes != nil
            || TextNormalization.optional(detail.notes ?? "") != nil
    }

    private func handleVisitEditorDismissal() {
        if didDeleteScheduledVisit {
            pendingCompletedVisitID = nil
            nextAppointmentVisitID = nil
            dismiss()
            return
        }
        reload()
        guard let completedVisitID = pendingCompletedVisitID else { return }
        pendingCompletedVisitID = nil
        nextAppointmentVisitID = completedVisitID
    }

    private func handleNextAppointmentDismissal() {
        reload()
        onVisitCompleted?()
    }



    private var nextAppointmentIsPresented: Binding<Bool> {
        Binding(
            get: { nextAppointmentVisitID != nil },
            set: { isPresented in
                if !isPresented {
                    nextAppointmentVisitID = nil
                }
            }
        )
    }

    private var editorPresentation: Binding<VisitPresentation?> {
        Binding(
            get: { model.editorPresentation },
            set: { model.editorPresentation = $0 }
        )
    }

    private var detailPresentation: Binding<VisitPresentation?> {
        Binding(
            get: { model.detailPresentation },
            set: { model.detailPresentation = $0 }
        )
    }
}

private struct AppointmentActionLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        HStack(spacing: SpacingTokens.compact) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(
                    width: SpacingTokens.section,
                    height: SpacingTokens.section
                )
                .accessibilityHidden(true)
            Text(title)
                .font(.body.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct AppointmentSummaryHeader: View {
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale
    let startDate: Date
    let duration: Int?
    let serviceLocation: String
    let status: AppointmentDisplayStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                    timeText
                    durationText
                }
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    timeText
                    durationText
                }
            }
            Text(startDate, format: .dateTime.weekday(.wide).month(.wide).day().year())
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    statusBadge.fixedSize()
                    locationText
                }
                VStack(alignment: .leading, spacing: 8) {
                    statusBadge
                    locationText
                }
            }
        }
        .padding(.vertical, SpacingTokens.tight)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("appointment-summary")
        .accessibilityLabel(
            "\(startDate.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, timeZone: timeZone))), \(serviceLocation)"
        )
        .accessibilityValue([String(localized: status.title), duration.map {
            AppointmentDurationFormatter.string(minutes: $0, locale: locale)
        }].compactMap { $0 }.joined(separator: ", "))
    }

    private var timeText: some View {
        Text(startDate, format: .dateTime.hour().minute())
            .font(.title.weight(.bold)).monospacedDigit()
            .accessibilityIdentifier("appointment-summary-time")
    }

    @ViewBuilder
    private var durationText: some View {
        if let duration {
            Text(AppointmentDurationFormatter.string(minutes: duration, locale: locale))
                .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                .accessibilityIdentifier("appointment-detail-expected-duration")
        }
    }

    private var locationText: some View {
        Text(serviceLocation)
            .font(.headline)
            .foregroundStyle(ColorTokens.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var statusBadge: some View {
        if case .completed = status {
            CompletedStatusPill()
        } else if case .scheduled = status {
            EmptyView()
        } else {
            RecordStatusPill(title: status.title, tone: status.tone)
        }
    }
}

private enum AppointmentDisplayStatus {
    case scheduled
    case needsReview
    case inProgress
    case completed

    init(visit: AppointmentDetail.Visit?, requiresReview: Bool) {
        guard let visit else {
            self = requiresReview ? .needsReview : .scheduled
            return
        }
        self = visit.completedAt == nil ? .inProgress : .completed
    }

    var title: LocalizedStringResource {
        switch self {
        case .scheduled: "Scheduled"
        case .needsReview: "Needs review"
        case .inProgress: "In Progress"
        case .completed: "Completed"
        }
    }

    var tone: StatusTone {
        switch self {
        case .scheduled, .needsReview: .neutral
        case .inProgress: .active
        case .completed: .success
        }
    }
}

private struct AppointmentEditorDestination: View {
    @Environment(\.modelContext) private var context

    let appointmentID: PersistentIdentifier

    var body: some View {
        if let appointment = try? context.existingModel(
            Appointment.self,
            for: appointmentID
        ) {
            AppointmentEditorView(appointment: appointment)
        } else {
            ContentUnavailableView(
                "Appointment Unavailable",
                systemImage: "exclamationmark.circle"
            )
        }
    }
}
