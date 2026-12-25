import SwiftUI
import SwiftData

struct ScheduleView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.appClock) private var appClock
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appWorkflowActions) private var workflowActions
    @Binding var opensCompletedSchedule: Bool
    let scheduleReselection: Bool
    @State private var path = NavigationPath()
    @State private var model = ScheduleModel()
    @State private var followUps = UnbookedFollowUpsModel()
    @State private var showsEditor = false
    @State private var scope = ScheduleScope.scheduled
    @State private var scheduledServiceID: PersistentIdentifier?
    @State private var completedServiceID: PersistentIdentifier?
    @State private var nextDay: Date?

    init(opensCompletedSchedule: Binding<Bool> = .constant(false), scheduleReselection: Bool = false) {
        _opensCompletedSchedule = opensCompletedSchedule
        self.scheduleReselection = scheduleReselection
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Appointment Status", selection: $scope) {
                    Text("Scheduled").tag(ScheduleScope.scheduled)
                    Text("Completed").tag(ScheduleScope.completed)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, SpacingTokens.standard)
                .padding(.vertical, SpacingTokens.compact)
                .accessibilityIdentifier("schedule-status-tabs")
                List {
                    attentionSection
                    if model.currentSections.isEmpty {
                        Section { emptySchedule }
                    }
                    ForEach(model.currentSections) { section in
                        RecordSection(Text(verbatim: scheduleDay(section.dayStart))) {
                            ForEach(section.appointments) { appointment in
                                appointmentLink(appointment)
                            }
                        }
                        .listRowBackground(ColorTokens.surface)
                    }
                }
                .listSectionSpacing(.custom(SpacingTokens.standard))
                .padding(.top, SpacingTokens.compact)
                .farrierFlowScrollBackground()
                .farrierFlowRefreshable { reload() }
            }
            .farrierFlowScreenBackground()
            .navigationTitle("Schedule")
            .toolbarTitleDisplayMode(
                usesLargeTitle ? .inlineLarge : .inline
            )
            .toolbar {
                if selectedServiceID == nil || model.services.contains(where: { $0.id == selectedServiceID }) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Service", selection: serviceSelection) {
                                Text("All Services").tag(PersistentIdentifier?.none)
                                ForEach(model.services) { service in
                                    Text(verbatim: serviceFilterTitle(service)).tag(Optional(service.id))
                                }
                            }
                        } label: {
                            Label("Filter by Service", systemImage: selectedServiceID == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                        }
                        .farrierFlowToolbarAction()
                        .accessibilityIdentifier("schedule-service-filter")
                    }
                }
                if subscription.allowsMutations {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Schedule Appointment", systemImage: "plus") {
                            showsEditor = true
                        }
                        .farrierFlowToolbarAction()
                    }
                }
            }
            .navigationDestination(for: ScheduleRoute.self) { route in
                switch route {
                case .reviewAppointments:
                    reviewAppointments
                case .unbookedFollowUps:
                    UnbookedFollowUpsView()
                case .detail(let id):
                    AppointmentDetailView(appointmentID: id, onAppointmentRemoved: reload)
                case .recordWork(let id):
                    AppointmentDetailView(appointmentID: id, initialAction: .recordWork, onAppointmentRemoved: reload)
                case .reschedule(let id):
                    AppointmentDetailView(appointmentID: id, initialAction: .reschedule, onAppointmentRemoved: reload)
                }
            }
            .sheet(isPresented: $showsEditor, onDismiss: reload) {
                AppointmentEditorView { _ in
                    scheduledServiceID = nil
                    scope = .scheduled
                }
            }
            .onAppear(perform: reload)
            .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
            .onChange(of: calendar) { _, _ in reload() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                reload()
            }
            .task(id: nextDay) {
                guard let nextDay else { return }
                let delay = nextDay.timeIntervalSince(appClock.now())
                guard delay > 0 else { reload(); return }
                do { try await Task.sleep(for: .seconds(delay)) }
                catch { return }
                guard !Task.isCancelled else { return }
                reload()
            }
            .onChange(of: scope) { _, _ in reload() }
            .onChange(of: workflowActions?.dismissedUnbookedFollowUps) { reload() }
            .onReceive(
                ModelSaveChanges.publisher(in: context.container, entities: [
                    "Appointment", "AppointmentHorse", "Barn", "Horse", "Client", "Service", "Visit", "VisitHorse", "WorkItem"
                ])
            ) {
                reload()
            }
        }
        .onChange(of: scheduleReselection) {
            guard scope == .completed, !opensCompletedSchedule else { return }
            scope = .scheduled
        }
        .onChange(of: opensCompletedSchedule, initial: true) { _, requested in
            guard requested else { return }
            opensCompletedSchedule = false
            path = NavigationPath()
            completedServiceID = nil
            if scope == .completed { reload() }
            else { scope = .completed }
        }
    }

    @ViewBuilder
    private var attentionSection: some View {
        if model.reviewCount > 0 || showsFollowUps {
            Section {
                if model.reviewCount > 0 {
                    NavigationLink(value: ScheduleRoute.reviewAppointments) {
                        LabeledContent {
                            Text(model.reviewCount, format: .number)
                                .monospacedDigit()
                                .foregroundStyle(ColorTokens.textSecondary)
                        } label: {
                            Label {
                                Text("Needs Review").font(.headline)
                            } icon: {
                                Image(systemName: "exclamationmark.circle")
                                    .foregroundStyle(ColorTokens.warning)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityHint("Opens past appointments without a completed visit.")
                    .accessibilityIdentifier("schedule-review-open")
                }
                if showsFollowUps {
                    NavigationLink(value: ScheduleRoute.unbookedFollowUps) {
                        if followUps.hasLoadFailure {
                            Text("Follow-ups Unavailable")
                        } else {
                            LabeledContent("Unbooked Follow-ups") {
                                Text(followUps.rows.count, format: .number)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .foregroundStyle(ColorTokens.textSecondary)
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityIdentifier("schedule-unbooked-follow-ups")
                }
            }
            .listRowBackground(ColorTokens.surface)
        }
    }

    private var reviewAppointments: some View {
        List {
            if let alert = model.alert {
                RecordEmptyStateRow(alert.title, description: Text(alert.message)) {
                    emptyScheduleAction("Retry", symbol: "arrow.clockwise", identifier: "schedule-review-retry", action: reload)
                }
            } else if model.reviewCount == 0 {
                ContentUnavailableView("No Appointments Need Review", systemImage: "calendar.badge.checkmark")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(model.reviewSections) { section in
                        ForEach(section.appointments) { appointment in
                            appointmentLink(appointment, isInReview: true)
                                .listRowBackground(ColorTokens.recordSurface)
                        }
                    }
                } header: {
                    Text("Open a past appointment to record work, reschedule, or cancel.")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .textCase(nil)
                }
            }
        }
        .farrierFlowScrollBackground()
        .navigationTitle("Needs Review")
        .navigationBarTitleDisplayMode(.inline)
        .farrierFlowRefreshable { reload() }
        .onAppear(perform: reload)
    }

    private func scheduleDay(_ date: Date) -> String {
        RecordDateFormatter(now: appClock.now(), calendar: calendar, locale: locale, timeZone: calendar.timeZone)
            .date(date, includesWeekday: true)
    }

    private var emptyScheduleTitle: LocalizedStringResource {
        if let alert = model.alert { return alert.title }
        if selectedServiceID != nil {
            return model.reviewCount > 0 ? "No Matching Upcoming Appointments" : "No Matching Appointments"
        }
        return scope == .completed ? "No Completed Appointments" : "No upcoming appointments"
    }

    private var emptySchedule: some View {
        RecordEmptyStateRow(emptyScheduleTitle, description: model.alert.map { Text($0.message) }) {
            if model.alert != nil {
                emptyScheduleAction("Retry", symbol: "arrow.clockwise", identifier: "schedule-empty-retry", action: reload)
            } else if selectedServiceID != nil {
                emptyScheduleAction("Clear Filter", symbol: "line.3.horizontal.decrease", identifier: "schedule-empty-clear-filter") {
                    serviceSelection.wrappedValue = nil
                }
            } else if scope == .scheduled, subscription.allowsMutations {
                emptyScheduleAction("New Appointment", symbol: "plus", identifier: "schedule-empty-create") {
                    showsEditor = true
                }
            }
        }
    }

    private func emptyScheduleAction(_ title: LocalizedStringKey, symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .farrierFlowStandardPrimaryActionLabel()
        }
        .farrierFlowStandardPrimaryAction()
        .accessibilityIdentifier(identifier)
    }

    private func appointmentLink(_ appointment: ScheduleAppointment, isInReview: Bool = false) -> some View {
        NavigationLink(value: ScheduleRoute.detail(appointment.id)) {
            if isInReview {
                AppointmentReviewRow(startDate: appointment.startDate, summary: appointment.summary)
            } else {
                AppointmentRow(startDate: appointment.startDate, summary: appointment.summary,
                               isInCompletedList: scope == .completed)
            }
        }
        .navigationLinkIndicatorVisibility(.visible)
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if isInReview, subscription.allowsMutations {
                Button {
                    path.append(ScheduleRoute.recordWork(appointment.id))
                } label: {
                    Label(appointment.summary.state == .inProgress ? "Resume Visit" : "Record Work", systemImage: "arrow.right")
                }
                .tint(ColorTokens.brandPrimary)
                .accessibilityIdentifier("schedule-review-record-\(appointment.summary.barnName)")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isInReview, appointment.summary.state == .needsReview, subscription.allowsMutations {
                Button("Reschedule", systemImage: "calendar") {
                    path.append(ScheduleRoute.reschedule(appointment.id))
                }
                .tint(ColorTokens.information)
                .accessibilityIdentifier("schedule-review-reschedule-\(appointment.summary.barnName)")
            }
        }
    }

    private var showsFollowUps: Bool {
        scope == .scheduled && (followUps.hasLoadFailure || !followUps.rows.isEmpty)
    }

    private var usesLargeTitle: Bool {
        // Earlier navigation bars overlap a large title with the header outside the List.
        if #available(iOS 26, *) { !dynamicTypeSize.isAccessibilitySize }
        else { false }
    }

    private func serviceFilterTitle(_ service: ServiceChoice) -> String {
        guard model.services.contains(where: { $0.id != service.id && $0.name == service.name }),
              let price = MoneyFormatter.currency(minorUnits: service.defaultAmountMinorUnits,
                  currencyCode: service.currencyCode, locale: locale) else { return service.name }
        return "\(service.name) · \(price)"
    }

    private var selectedServiceID: PersistentIdentifier? {
        scope == .scheduled ? scheduledServiceID : completedServiceID
    }

    private var serviceSelection: Binding<PersistentIdentifier?> {
        Binding(get: { selectedServiceID }, set: { id in
            if scope == .scheduled { scheduledServiceID = id }
            else { completedServiceID = id }
            model.applyServiceFilter(id)
        })
    }

    private func reload() {
        let now = appClock.now()
        if scope == .scheduled {
            followUps.load(in: context, now: now, calendar: calendar,
                excluding: workflowActions?.dismissedUnbookedFollowUps ?? [])
        }
        nextDay = CalendarRules.dayInterval(containing: now, calendar: calendar).end
        model.load(in: context, now: now, calendar: calendar,
                   scope: scope, serviceID: selectedServiceID)
    }
}

#Preview("Schedule — Empty") {
    if let container = try? ModelContainerFactory.inMemoryTest() {
        ScheduleView()
            .modelContainer(container)
            .preferredColorScheme(.dark)
    } else {
        ModelContainerFailureView()
    }
}
