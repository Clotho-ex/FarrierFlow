import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(OnboardingExperienceModel.self) private var onboarding
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.appWorkflowActions) private var workflowActions
    @Environment(\.selectedAppTab) private var selectedAppTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var path = NavigationPath()
    @State private var model = TodayModel()
    @State private var scheduleNow: Date?
    @State private var clockRevision = 0
    @State private var presentedSheet: TodaySheet?
    @State private var showsProUpgrade = false
    @State private var visitFollowUp: TodayVisitFollowUp?

    var body: some View {
        let refresh = ClockRefresh(dates: scheduledRefreshDates, revision: clockRevision)
        NavigationStack(path: $path) {
            Group {
                switch model.loadState {
                case .loading:
                    ProgressView("Loading Run Sheet…")
                case .failed:
                    unavailableContent
                case .loaded:
                    if let emptyState = model.emptyState, model.remainingStops.isEmpty {
                        emptyRunSheet(emptyState)
                    } else {
                        runSheet
                    }
                }
            }
            .navigationTitle(Text(TodayGreeting(at: scheduleNow ?? appClock.now(), calendar: calendar).title))
            .toolbarTitleDisplayMode(
                dynamicTypeSize.isAccessibilitySize ? .inline : .inlineLarge
            )
            .navigationDestination(for: TodayRoute.self) { route in
                destination(for: route)
            }
            .navigationDestination(for: SubscriptionRoute.self) { route in
                switch route {
                case .store:
                    SubscriptionView(
                        presentation: .standard(
                            showsManageSubscriptionButton: true
                        )
                    )
                }
            }
            .sheet(item: $presentedSheet, onDismiss: handleSheetDismissal) { sheet in
                switch sheet {
                case .appointment:
                    AppointmentEditorView()
                case .client:
                    ClientEditorView()
                case .horse(let clientID):
                    HorseEditorView(preselectedClientID: clientID)
                case .visit(let id):
                    VisitEditorView(
                        visitID: id,
                        container: context.container
                    )
                case .nextAppointment(let visitID):
                    NextAppointmentAssistantView(visitID: visitID, returnsToToday: false)
                        .dynamicTypeSize(dynamicTypeSize)
                }
            }
            .sheet(isPresented: $showsProUpgrade) {
                NavigationStack {
                    SubscriptionView(presentation: .upgrade)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showsProUpgrade = false }
                                    .farrierFlowToolbarAction()
                                    .accessibilityIdentifier("subscription-dismiss")
                            }
                        }
                }
                .dynamicTypeSize(dynamicTypeSize)
            }
            .onChange(of: subscription.access) { _, access in
                if access == .pro { showsProUpgrade = false }
            }
            .onChange(of: workflowActions?.pendingVisitFollowUps) { _, _ in reloadFollowUp() }
            .onChange(of: calendar) { _, _ in refreshClock() }
            .onAppear(perform: reload)
            .task(id: refresh) {
                await updateScheduleClock(at: refresh.dates)
            }
            .onReceive(
                ModelSaveChanges.publisher(in: context.container, entities: [
                    "BusinessProfile", "Client", "Barn", "Horse", "Service",
                    "Appointment", "AppointmentHorse", "Visit", "VisitHorse", "WorkItem",
                    "Invoice", "InvoiceVisit", "InvoiceLineItem", "Payment"
                ])
            ) {
                reload()
            }
            .onReturnFromBackground(refreshClock)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                refreshClock()
            }
            .alert(item: $model.alert) {
                Alert(title: Text($0.title), message: Text($0.message))
            }
        }
    }

    private var showsProInvitation: Bool {
        if case .resumeVisit = model.primaryAction { return false }
        return onboarding.shouldInviteToPro(
            access: subscription.access,
            hasCompletedWork: model.hasCompletedWork
        )
    }

    private var proInvitation: some View {
        SubscriptionUpgradeInvitation {
            onboarding.dismissProInvitation()
            showsProUpgrade = true
        } onDismiss: {
            onboarding.dismissProInvitation()
        }
    }

    private var runSheet: some View {
        List {
            identityContent
            if model.dayIsComplete, model.emptyState == nil {
                Section {
                    VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                        Label("All done for today", systemImage: "checkmark.circle")
                            .font(.headline)
                        Text("All of today’s scheduled stops are complete.")
                            .font(.subheadline)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            primaryActionContent
            if let visitFollowUp, subscription.allowsMutations {
                Section { followUpCard(visitFollowUp) }
                    .listRowBackground(ColorTokens.recordSurface)
                    .listRowSeparator(.hidden)
            }

            stopSection(
                model.remainingStops.filter { $0.id.state != .completed },
                title: nil
            )
            stopSection(
                model.remainingStops.filter { $0.id.state == .completed },
                title: "Completed Stops"
            )
            if showsProInvitation {
                Section { proInvitation }
                    .listRowBackground(ColorTokens.surface)
            }
        }
        .listSectionSpacing(.custom(20))
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.top, 0, for: .scrollContent)
        .farrierFlowScrollBackground()
        .farrierFlowRefreshable { reload() }
    }

    private var identityContent: some View {
        Section {
            dateText
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var dateFormatter: RecordDateFormatter {
        RecordDateFormatter(now: appClock.now(), calendar: calendar, locale: locale, timeZone: calendar.timeZone)
    }

    private var dateText: some View {
        Text(verbatim: dateFormatter.date(appClock.now(), includesWeekday: true))
            .font(.subheadline)
            .foregroundStyle(ColorTokens.textSecondary)
            .accessibilityIdentifier("today-date")
    }

    private func emptyRunSheet(_ state: TodayEmptyState) -> some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    dateText
                    if let visitFollowUp, subscription.allowsMutations {
                        followUpCard(visitFollowUp)
                            .padding(SpacingTokens.standard)
                            .background(ColorTokens.recordSurface, in: .rect(cornerRadius: SpacingTokens.standard))
                            .padding(.top, SpacingTokens.related)
                    }
                    Spacer(minLength: SpacingTokens.section)
                    emptyStateContent(state)
                        .frame(maxWidth: .infinity)
                    if showsProInvitation {
                        proInvitation
                            .padding(.horizontal, SpacingTokens.standard)
                            .padding(.vertical, SpacingTokens.compact)
                            .background(ColorTokens.recordSurface, in: .rect(cornerRadius: SpacingTokens.standard))
                            .padding(.top, SpacingTokens.section)
                    }
                    Spacer(minLength: SpacingTokens.section)
                }
                .padding(.horizontal, SpacingTokens.standard)
                .padding(.bottom, SpacingTokens.section)
                .frame(minHeight: geometry.size.height)
            }
            .farrierFlowRefreshable { reload() }
        }
        .farrierFlowScreenBackground()
    }

    private func emptyStateContent(_ state: TodayEmptyState) -> some View {
        ContentUnavailableView {
            switch state {
            case .addClient where subscription.allowsMutations:
                Label("Add your first client", systemImage: "person.badge.plus")
            case .addHorse where subscription.allowsMutations:
                Label("Add your first horse", systemImage: "plus")
            case .addClient, .addHorse, .noAppointments:
                Label("No appointments scheduled", systemImage: "calendar.badge.plus")
            case .noStops:
                Label("No stops today", systemImage: "calendar")
            case .allDone:
                Label("All done for today", systemImage: "checkmark.circle")
            }
        } description: {
            emptyStateDescription(state)
                .frame(maxWidth: 320)
        } actions: {
            switch state {
            case .addClient where subscription.allowsMutations:
                Button("Add Client") { presentedSheet = .client }
                    .farrierFlowPrimaryAction()
                    .controlSize(.large)
                    .accessibilityIdentifier("today-add-first-client")
                DemoDataButton(onLoaded: reload)
            case .addHorse where subscription.allowsMutations:
                Button("Add Horse") {
                    if case .addHorse(let clientID) = model.primaryAction {
                        presentedSheet = .horse(clientID)
                    }
                }
                .farrierFlowPrimaryAction()
                .controlSize(.large)
                .accessibilityIdentifier("today-add-first-horse")
            case .noAppointments where subscription.allowsMutations:
                Button {
                    presentedSheet = .appointment
                } label: {
                    if dynamicTypeSize.isAccessibilitySize {
                        Text("Schedule")
                    } else {
                        Text("Schedule Appointment")
                    }
                }
                .accessibilityLabel("Schedule Appointment")
                .farrierFlowPrimaryAction()
                .controlSize(.large)
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func emptyStateDescription(_ state: TodayEmptyState) -> some View {
        switch state {
        case .addClient where subscription.allowsMutations:
            Text("Start with a client, then add their horses and schedule work.")
        case .addHorse where subscription.allowsMutations:
            Text("Add a client’s horse and service location, then schedule work.")
        case .addClient, .addHorse, .noAppointments:
            if subscription.allowsMutations {
                Text("Schedule your first appointment to start planning your work.")
            } else {
                Text("There are no appointments in your schedule.")
            }
        case .noStops(let nextAppointment):
            if let nextAppointment {
                let date = AppointmentDateDisplay(start: nextAppointment.startDate, now: appClock.now(),
                    savedTimeZone: nextAppointment.timeZoneIdentifier, calendar: calendar, locale: locale)
                Text("Your day is clear. Your next appointment is \(date.dateTimeWithZone).")
            } else {
                Text("Your day is clear.")
            }
        case .allDone:
            Text("All of today’s scheduled stops are complete.")
        }
    }

    @ViewBuilder
    private func stopSection(_ stops: [TodayStopSummary], title: LocalizedStringResource?) -> some View {
        if !stops.isEmpty {
            Section {
                ForEach(stops.flatMap(\.appointments)) { appointment in
                    NavigationLink(value: TodayRoute.appointment(appointment.id)) {
                        TodayStopRow(stop: TodayStopSummary(
                            id: .init(serviceLocationID: appointment.serviceLocationID,
                                      startDate: appointment.startDate, state: appointment.state),
                            appointments: [appointment]
                        ))
                            .foregroundStyle(ColorTokens.textPrimary)
                    }
                    .buttonStyle(.automatic)
                    .navigationLinkIndicatorVisibility(.visible)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                    .listRowBackground(ColorTokens.recordSurface)
                    .accessibilityIdentifier("today-stop-row")
                }
            } header: {
                if let title {
                    stopSectionHeader(title: title, count: stops.reduce(0) { $0 + $1.appointments.count })
                } else {
                    stopSectionHeader(
                        title: model.remainingSectionTitle(at: scheduleNow ?? appClock.now()),
                        count: stops.reduce(0) { $0 + $1.appointments.count }
                    )
                }
            }
        }
    }

    private struct ClockRefresh: Equatable {
        let dates: [Date]
        let revision: Int
    }

    private var scheduledRefreshDates: [Date] {
        let now = appClock.now()
        var dates = model.remainingStops
            .filter { $0.id.state != .completed }
            .map(\.id.startDate)
        if case .openAppointment(let appointment) = model.primaryAction {
            dates.append(appointment.startDate)
        }
        if let nextGreeting = TodayGreeting(at: now, calendar: calendar).nextChange(after: now, calendar: calendar) {
            dates.append(nextGreeting)
        }
        dates.append(CalendarRules.dayInterval(containing: now, calendar: calendar).end)
        return Set(dates).sorted()
    }

    private func updateScheduleClock(at dates: [Date]) async {
        let now = appClock.now()
        let dayEnd = CalendarRules.dayInterval(containing: now, calendar: calendar).end
        scheduleNow = now
        for date in dates {
            let delay = date.timeIntervalSince(appClock.now())
            guard delay > 0 else { continue }
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return // The run sheet disappeared or its scheduled starts changed.
            }
            guard !Task.isCancelled else { return }
            if appClock.now() >= dayEnd {
                reload()
                return
            }
            scheduleNow = appClock.now()
        }
    }

    private func stopSectionHeader(title: LocalizedStringResource, count: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).recordSectionHeading()
                Spacer()
                Text("\(count) appointments")
                    .font(.subheadline)
                    .rollingStateText(value: count)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).recordSectionHeading()
                Text("\(count) appointments")
                    .font(.subheadline)
                    .rollingStateText(value: count)
            }
        }
        .foregroundStyle(ColorTokens.textSecondary)
        .textCase(nil)
    }

    @ViewBuilder
    private var primaryActionContent: some View {
        switch model.primaryAction {
        case .resumeVisit(let visit):
            Section {
                Button {
                    if subscription.allowsMutations {
                        presentedSheet = .visit(visit.id)
                    } else {
                        path.append(TodayRoute.visit(visit.id))
                    }
                } label: {
                    TodayRunSheetBand(state: .active(visit), now: scheduleNow ?? appClock.now())
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(ColorTokens.featuredSurface)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("today-run-sheet-active")
            }
        case .openAppointment(let appointment):
            Section {
                Button {
                    path.append(TodayRoute.appointment(appointment.id))
                } label: {
                    TodayRunSheetBand(state: .scheduled(appointment, model.featuredStop), now: scheduleNow ?? appClock.now())
                }
                .buttonStyle(.automatic)
                .listRowInsets(EdgeInsets())
                .listRowBackground(ColorTokens.featuredSurface)
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("today-run-sheet-scheduled")
            }
            if subscription.allowsMutations {
                Section {
                    Button {
                        path.append(TodayRoute.startVisit(appointment.id))
                    } label: {
                        StartVisitActionLabel(title: "Start Visit")
                    }
                    .farrierFlowStandardPrimaryAction()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("today-start-visit")
                }
                .listSectionSpacing(.custom(SpacingTokens.related))
            }
        case .addClient, .addHorse, .scheduleAppointment:
            if let emptyState = model.emptyState {
                Section {
                    emptyStateContent(emptyState)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        case .createInvoice(let candidate) where subscription.allowsMutations:
            RecordSection(Text("Ready to Invoice")) {
                if candidate.recipient.isAmbiguous {
                    StatusNotice(title: Text("Matching Client Names"),
                        message: Text("Add a distinct phone number or email to tell these clients apart before invoicing."),
                        tone: .warning)
                    if let selectedAppTab {
                        Button("Open Clients") { selectedAppTab.wrappedValue = .clients }
                    }
                } else {
                    todayInvoiceAction(candidate)
                        .listRowBackground(ColorTokens.surface)
                }
            }
        case .reviewInvoice(let invoice):
            RecordSection(Text("Payment Status")) {
                RecordNavigationLink(value: TodayRoute.invoice(invoice.id)) {
                    TodayPrimaryActionLabel(
                        title: "Review Invoice \(invoice.number)",
                        detail: "\(invoice.clientName), issued \(dateFormatter.date(invoice.invoiceDate)), payment pending",
                        systemImage: "creditcard",
                        detailAccessibilityIdentifier: "today-review-invoice-context"
                    )
                }
                .accessibilityIdentifier("today-review-invoice-action")
                .listRowBackground(ColorTokens.surface)
            }
        default:
            EmptyView()
        }
    }

    private func todayInvoiceAction(_ candidate: TodayInvoiceCandidate) -> some View {
        let recipient = candidate.recipient.label(locale: locale)
        return VStack(alignment: .leading, spacing: SpacingTokens.related) {
            Text(onboarding.showsInvoiceCreationHint && candidate.recipient.detail == nil
                 ? "Completed work can now become a customer invoice."
                 : "Work complete for \(recipient) on \(dateFormatter.date(candidate.workDate))")
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("today-create-invoice-context")
            Button {
                onboarding.markInvoiceCreationHintSeen()
                path.append(TodayRoute.createInvoice(clientID: candidate.clientID, visitID: candidate.visitID))
            } label: {
                Label("Create Invoice", systemImage: "doc.text")
                    .farrierFlowStandardPrimaryActionLabel()
            }
            .farrierFlowStandardPrimaryAction()
            .accessibilityIdentifier("today-create-invoice-action")
        }
    }

    private var unavailableContent: some View {
        ContentUnavailableView {
            Label("Run Sheet Unavailable", systemImage: "exclamationmark.circle")
        } description: {
            Text("FarrierFlow couldn’t load today’s work.")
        } actions: {
            Button("Retry", action: reload)
        }
    }

    @ViewBuilder
    private func destination(for route: TodayRoute) -> some View {
        switch route {
        case .createInvoice(let clientID, let visitID):
            InvoiceCreationView(
                clientID: clientID,
                initiallySelectedVisitID: visitID
            ) { invoiceID in
                if path.count > 0 { path.removeLast() }
                path.append(TodayRoute.invoice(invoiceID))
            }
        case .startVisit(let id):
            AppointmentDetailView(appointmentID: id, initialAction: .recordWork) {
                if path.count > 0 { path.removeLast() }
            }
        case .appointment(let id):
            AppointmentDetailView(appointmentID: id) {
                if path.count > 0 { path.removeLast() }
            }
        case .invoice(let id):
            InvoiceDetailView(invoiceID: id)
        case .visit(let id):
            VisitDetailView(visitID: id, container: context.container)
        }
    }

    private func reload() {
        let now = appClock.now()
        scheduleNow = now
        model.load(in: context, now: now, calendar: calendar, locale: locale)
        reloadFollowUp()
    }

    private func refreshClock() {
        reload()
        clockRevision += 1
    }

    private func handleSheetDismissal() {
        reload()
    }

    private func followUpCard(_ followUp: TodayVisitFollowUp) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            HStack(alignment: .top, spacing: SpacingTokens.related) {
                Label {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text("Next Appointment").font(.headline).foregroundStyle(ColorTokens.textPrimary)
                        Text(verbatim: followUp.location)
                        Text(verbatim: todayHorseSummaryText(followUp.horseNames))
                    }
                    .font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "calendar.badge.plus")
                        .foregroundStyle(ColorTokens.brandActionText)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    workflowActions?.dismissVisitFollowUp(followUp.id)
                } label: {
                    Label("Dismiss next appointment reminder", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .frame(minWidth: SpacingTokens.minimumTouchTarget, minHeight: SpacingTokens.minimumTouchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("today-next-appointment-dismiss")
            }
            Button {
                presentedSheet = .nextAppointment(followUp.visitID)
            } label: {
                Text("Schedule Next Appointment")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .farrierFlowStandardPrimaryActionLabel()
            }
            .farrierFlowBorderedAction()
            .accessibilityIdentifier("today-next-appointment-open")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-next-appointment-card")
    }

    private func reloadFollowUp() {
        guard let workflowActions, !workflowActions.pendingVisitFollowUps.isEmpty else {
            visitFollowUp = nil
            return
        }
        let now = appClock.now()
        let lookupContext = ModelContext(context.container)
        var reminder: TodayVisitFollowUp?
        var settledIDs: [UUID] = []
        for id in workflowActions.pendingVisitFollowUps {
            var descriptor = FetchDescriptor<Visit>(predicate: #Predicate { $0.syncID == id })
            descriptor.fetchLimit = 2
            guard let matches = try? lookupContext.fetch(descriptor) else { continue }
            if matches.isEmpty {
                settledIDs.append(id)
                continue
            }
            guard matches.count == 1, let visit = matches.first else { continue }
            let assistant = NextAppointmentAssistantModel(visitID: visit.persistentModelID)
            assistant.load(in: lookupContext, now: now, calendar: calendar, locale: locale)
            guard let projection = assistant.projection else { continue }
            let horseNames = projection.options.filter { $0.unavailabilityReason == nil }.map(\.horseName)
            if !horseNames.isEmpty {
                reminder = TodayVisitFollowUp(id: id, visitID: projection.sourceVisitID,
                                               location: projection.sourceBarnName, horseNames: horseNames)
                break
            }
            if projection.options.allSatisfy({ $0.unavailabilityReason == .alreadyScheduled || $0.unavailabilityReason == .newerServicedVisit }) {
                settledIDs.append(id)
            }
        }
        visitFollowUp = reminder
        for id in settledIDs { workflowActions.dismissVisitFollowUp(id) }
    }
}

private struct TodayVisitFollowUp {
    let id: UUID
    let visitID: PersistentIdentifier
    let location: String
    let horseNames: [String]
}

private struct TodayPrimaryActionLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    let systemImage: String
    let detailAccessibilityIdentifier: String

    @ViewBuilder
    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    TodayPrimaryActionMarker(
                        systemImage: systemImage,
                        fillsAvailableHeight: false
                    )
                    Text(title)
                        .font(.headline)
                }
                detailText
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        } else {
            HStack(alignment: .top, spacing: 12) {
                TodayPrimaryActionMarker(
                    systemImage: systemImage,
                    fillsAvailableHeight: true
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                    detailText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
    }

    private var detailText: some View {
        Text(detail)
            .font(.subheadline)
            .foregroundStyle(ColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(detailAccessibilityIdentifier)
    }
}

private struct TodayPrimaryActionMarker: View {
    @ScaledMetric(relativeTo: .headline) private var markerSize = 24.0

    let systemImage: String
    let fillsAvailableHeight: Bool

    var body: some View {
        ZStack {
            Rectangle()
                .frame(width: 1)
                .frame(
                    maxHeight: fillsAvailableHeight ? .infinity : markerSize + 10
                )
                .foregroundStyle(ColorTokens.border)

            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ColorTokens.brandActionText)
                .frame(width: markerSize, height: markerSize)
                .background(ColorTokens.surface, in: Circle())
        }
        .frame(width: markerSize)
        .frame(maxHeight: fillsAvailableHeight ? .infinity : nil)
        .accessibilityHidden(true)
    }
}

private enum TodayRoute: Hashable {
    case createInvoice(
        clientID: PersistentIdentifier,
        visitID: PersistentIdentifier
    )
    case appointment(PersistentIdentifier)
    case startVisit(PersistentIdentifier)
    case invoice(PersistentIdentifier)
    case visit(PersistentIdentifier)
}

private struct TodayStopRow: View {
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let stop: TodayStopSummary

    var body: some View {
        let date = AppointmentDateDisplay(start: stop.id.startDate, now: appClock.now(),
            savedTimeZone: stop.appointments.first?.timeZoneIdentifier, calendar: calendar, locale: locale)
        VStack(alignment: .leading, spacing: 8) {
            if let barnDate = date.barnDate {
                Text(verbatim: barnDate)
                    .font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            headerLayout {
                Text(verbatim: date.time)
                    .font(.headline)
                    .monospacedDigit()
                if let zone = date.zone {
                    Text(verbatim: zone)
                        .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                }
                if stop.id.state != .scheduled {
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: SpacingTokens.compact) }
                    Text(stop.id.state.localizedTitle)
                        .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                }
            }
            if let appointment = stop.appointments.first {
                Text(appointment.serviceLocationName)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(todayHorseSummaryText(stop.horseNames))
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(date.accessibilityTime), \(stop.appointments.first?.serviceLocationName ?? "")")
        .accessibilityValue([metadataText, stop.horseNames.formatted(.list(type: .and))].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint("Opens the appointment.")
    }

    private var headerLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.tight))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.compact))
    }

    private var metadataText: String {
        stop.id.state == .scheduled ? "" : String(localized: stop.id.state.localizedTitle)
    }

}

private struct TodayRunSheetBand: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(SubscriptionAccessModel.self) private var subscription

    enum State {
        case scheduled(TodayAppointmentSummary, TodayStopSummary?)
        case active(TodayVisitSummary)
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let state: State
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch state {
            case .scheduled(let appointment, let stop):
                scheduledContent(appointment, stop: stop)
            case .active(let visit):
                activeContent(visit)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(ColorTokens.featuredSurface)
        .foregroundStyle(ColorTokens.textPrimary)
    }

    private func scheduledContent(_ appointment: TodayAppointmentSummary, stop: TodayStopSummary?) -> some View {
        let date = AppointmentDateDisplay(start: appointment.startDate, now: now,
            savedTimeZone: appointment.timeZoneIdentifier, calendar: calendar, locale: locale)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(appointment.heading(at: now))
                    .rollingStateText(value: String(localized: appointment.heading(at: now)))
                    .font(.headline)
                Spacer(minLength: SpacingTokens.compact)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                    .foregroundStyle(ColorTokens.textSecondary).accessibilityHidden(true)
            }
            if let barnDate = date.barnDate {
                Text(verbatim: barnDate)
                    .font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            Text(verbatim: date.time)
                .font(
                    dynamicTypeSize.isAccessibilitySize
                        ? .title2.weight(.bold)
                        : .title.weight(.bold)
                )
                .monospacedDigit()
            if let zone = date.zone {
                Text(verbatim: zone)
                    .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
            }
            recordDetails(
                location: appointment.serviceLocationName,
                address: appointment.serviceLocationAddress,
                horseNames: stop?.horseNames ?? appointment.horseNames
            )

        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(String(localized: appointment.heading(at: now))), \(appointment.serviceLocationName)")
        .accessibilityValue(scheduledAccessibilityValue(
            appointment, date: date, horseNames: stop?.horseNames ?? appointment.horseNames
        ))
        .accessibilityHint("Opens the appointment.")
    }

    private func activeContent(_ visit: TodayVisitSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let heading = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.tight))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.compact))
            heading {
                Text(visit.serviceLocationName)
                    .font(.title3.weight(.semibold))
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                RecordStatusPill(title: "In Progress", tone: .active)
            }
            if dynamicTypeSize.isAccessibilitySize {
                actionLabel(activeActionLabel)
            }
            VStack(alignment: .leading, spacing: 4) {
                stopContext(address: visit.serviceLocationAddress, horseNames: visit.horseNames)
            }
            Text("\(visit.recordedServiceCount) services recorded")
                .rollingStateText(value: visit.recordedServiceCount)
                .font(.subheadline)
                .monospacedDigit()
            if !dynamicTypeSize.isAccessibilitySize {
                actionLabel(activeActionLabel)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Visit in progress, \(visit.serviceLocationName)")
        .accessibilityValue(activeAccessibilityValue(visit))
        .accessibilityHint(
            subscription.allowsMutations
                ? "Resumes the visit."
                : "Opens visit details."
        )
    }

    private var activeActionLabel: LocalizedStringKey {
        subscription.allowsMutations ? "Resume Visit" : "View Visit"
    }

    private func actionLabel(_ title: LocalizedStringKey) -> some View {
        Label(title, systemImage: "arrow.right")
            .font(.headline)
            .foregroundStyle(ColorTokens.brandActionText)
    }

    private func recordDetails(
        location: String,
        address: String?,
        horseNames: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(location)
                .font(.title3.weight(.semibold))
            stopContext(address: address, horseNames: horseNames)
        }
    }

    @ViewBuilder
    private func stopContext(address: String?, horseNames: [String]) -> some View {
        if let address {
            Text(address)
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textSecondary)
        }
        Text(todayHorseSummaryText(horseNames))
            .font(.body)
            .foregroundStyle(ColorTokens.textSecondary)
    }

    private func scheduledAccessibilityValue(
        _ appointment: TodayAppointmentSummary,
        date: AppointmentDateDisplay,
        horseNames: [String]
    ) -> String {
        let time = date.accessibilityTime
        let schedule = String(
            localized: "Scheduled at \(time)",
            comment: "VoiceOver value for a scheduled appointment time."
        )
        return [
            schedule,
            appointment.serviceLocationAddress,
            todayHorseSummaryText(horseNames),
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private func activeAccessibilityValue(_ visit: TodayVisitSummary) -> String {
        let progress = String(
            localized: "\(visit.recordedServiceCount) services recorded",
            comment: "Number of saved service entries in the active visit."
        )
        return [
            progress,
            visit.serviceLocationAddress,
            todayHorseSummaryText(visit.horseNames),
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

}

private func todayHorseSummaryText(_ horseNames: [String]) -> String {
    let summary = TodayHorseSummary(horseNames: horseNames)
    let visibleNames = summary.visibleHorseNames.formatted(.list(type: .and))
    guard summary.remainingHorseCount > 0 else { return visibleNames }
    return String(
        localized: "\(visibleNames), and \(summary.remainingHorseCount) more horses",
        comment: "A shortened horse list followed by the number of additional horses."
    )
}

private enum TodaySheet: Identifiable {
    case appointment
    case client
    case horse(PersistentIdentifier?)
    case visit(PersistentIdentifier)
    case nextAppointment(PersistentIdentifier)

    var id: String {
        switch self {
        case .appointment:
            "appointment"
        case .client:
            "client"
        case .horse:
            "horse"
        case .visit(let id):
            "visit-\(String(describing: id))"
        case .nextAppointment(let id):
            "next-appointment-\(String(describing: id))"
        }
    }
}

#Preview("Today — Empty") {
    if let container = try? ModelContainerFactory.inMemoryTest() {
        TodayView()
            .modelContainer(container)
            .environment(
                SubscriptionAccessModel(
                    client: StaticSubscriptionClient(isPro: true)
                )
            )
    } else {
        ModelContainerFailureView()
    }
}
