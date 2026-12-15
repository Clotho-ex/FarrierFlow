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
    @State private var path = NavigationPath()
    @State private var model = ScheduleModel()
    @State private var followUps = UnbookedFollowUpsModel()
    @State private var showsEditor = false
    @State private var scope = ScheduleScope.scheduled
    @State private var scheduledServiceID: PersistentIdentifier?
    @State private var completedServiceID: PersistentIdentifier?
    @State private var nextDay: Date?
    @State private var reviewExpansionOverride: Bool?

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
                if model.sections.isEmpty && !showsFollowUps {
                    ContentUnavailableView {
                        Label {
                            if selectedServiceID != nil { Text("No Matching Appointments") }
                            else if scope == .completed { Text("No Completed Appointments") }
                            else { Text("No upcoming appointments") }
                        } icon: { Image(systemName: "calendar") }
                    } description: {
                        if scope == .scheduled, selectedServiceID == nil, subscription.allowsMutations {
                            Text("Use + to schedule work.")
                                .frame(maxWidth: 320)
                        }
                    }
                } else {
                    List {
                        if showsFollowUps {
                            Section {
                                NavigationLink(value: ScheduleRoute.unbookedFollowUps) {
                                    if followUps.hasLoadFailure {
                                        Text("Follow-ups Unavailable")
                                    } else {
                                        LabeledContent("Follow-ups") {
                                            Text(followUps.rows.count, format: .number)
                                                .monospacedDigit()
                                        }
                                    }
                                }
                                .navigationLinkIndicatorVisibility(.visible)
                                .accessibilityIdentifier("schedule-unbooked-follow-ups")
                            }
                            .listRowBackground(ColorTokens.surface)
                        }
                        if model.sections.isEmpty {
                            Section {
                                if selectedServiceID == nil {
                                    Text("No upcoming appointments. Use + to schedule work, or review unbooked follow-ups.")
                                        .foregroundStyle(ColorTokens.textSecondary)
                                } else {
                                    Text("No Matching Appointments")
                                        .foregroundStyle(ColorTokens.textSecondary)
                                }
                            }
                            .listRowBackground(ColorTokens.surface)
                        }
                        if !model.reviewSections.isEmpty {
                            Section {
                                DisclosureGroup(isExpanded: reviewIsExpanded) {
                                    ForEach(model.reviewSections) { section in
                                        Text(section.dayStart, format: .dateTime.weekday(.wide).month(.abbreviated).day().year())
                                            .recordSectionHeading()
                                            .accessibilityAddTraits(.isHeader)
                                        ForEach(section.appointments) { appointment in
                                            appointmentLink(appointment, isInReview: true)
                                        }
                                    }
                                } label: {
                                    Text("Past appointments to review · \(model.reviewCount)")
                                        .font(Typography.sectionHeading)
                                        .monospacedDigit()
                                        .foregroundStyle(ColorTokens.textSecondary)
                                        .accessibilityIdentifier("schedule-review-toggle")
                                }
                                .tint(ColorTokens.textSecondary)
                            } footer: {
                                if reviewIsExpanded.wrappedValue {
                                    Text("Record work, reschedule, or cancel these appointments. Nothing is marked as a no-show automatically.")
                                }
                            }
                            .listRowBackground(ColorTokens.surface)
                        }
                        ForEach(model.currentSections) { section in
                            RecordSection(Text(section.dayStart.formatted(date: .complete, time: .omitted))) {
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
                }
            }
            .farrierFlowScreenBackground()
            .navigationTitle("Schedule")
            .toolbarTitleDisplayMode(
                usesLargeTitle ? .inlineLarge : .inline
            )
            .toolbar {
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
                case .unbookedFollowUps:
                    UnbookedFollowUpsView()
                case .detail(let id):
                    AppointmentDetailView(appointmentID: id)
                case .recordWork(let id):
                    AppointmentDetailView(appointmentID: id, initialAction: .recordWork)
                case .reschedule(let id):
                    AppointmentDetailView(appointmentID: id, initialAction: .reschedule)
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
            .onReceive(
                ModelSaveChanges.publisher(in: context.container, entities: [
                    "Appointment", "AppointmentHorse", "Barn", "Horse", "Client", "Service", "Visit", "VisitHorse", "WorkItem"
                ])
            ) {
                reload()
            }
            .alert(item: $model.alert) {
                Alert(title: Text($0.title), message: Text($0.message))
            }
        }
    }

    private func appointmentLink(_ appointment: ScheduleAppointment, isInReview: Bool = false) -> some View {
        NavigationLink(value: ScheduleRoute.detail(appointment.id)) {
            AppointmentRow(startDate: appointment.startDate, summary: appointment.summary, isInReview: isInReview)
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
            if isInReview, subscription.allowsMutations {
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

    private var reviewIsExpanded: Binding<Bool> {
        Binding(
            get: { reviewExpansionOverride ?? model.currentSections.isEmpty },
            set: { reviewExpansionOverride = $0 }
        )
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
            reload()
        })
    }

    private func reload() {
        let now = appClock.now()
        if scope == .scheduled { followUps.load(in: context, now: now, calendar: calendar) }
        nextDay = CalendarRules.dayInterval(containing: now, calendar: calendar).end
        model.load(in: context, now: now, calendar: calendar,
                   scope: scope, serviceID: selectedServiceID)
        if let selectedServiceID, model.alert == nil,
           !model.services.contains(where: { $0.id == selectedServiceID }) {
            if scope == .scheduled { scheduledServiceID = nil }
            else { completedServiceID = nil }
            model.load(in: context, now: now, calendar: calendar, scope: scope)
        }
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
