import SwiftData
import SwiftUI

struct NextAppointmentAssistantView: View {
    @Environment(\.appClock) private var appClock
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.selectedAppTab) private var selectedAppTab
    @Environment(\.backupSync) private var backupSync
    @Environment(\.appWorkflowActions) private var workflowActions
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model: NextAppointmentAssistantModel
    @State private var isScheduling = false

    private let returnsToToday: Bool

    init(visitID: PersistentIdentifier, returnsToToday: Bool = true) {
        self.returnsToToday = returnsToToday
        _model = State(
            initialValue: NextAppointmentAssistantModel(visitID: visitID)
        )
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Next Appointment")
                .toolbarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: SpacingTokens.compact) {
                        if subscription.allowsMutations {
                            Button {
                                guard !isScheduling else { return }
                                isScheduling = true
                                if model.schedule(in: context, now: appClock.now(),
                                    calendar: calendar, locale: locale, analyticsClient: analyticsClient) != nil {
                                    backupSync?.appointmentWasSaved()
                                    workflowActions?.appointmentSaved()
                                    finish()
                                } else {
                                    isScheduling = false
                                }
                            } label: {
                                (booksTogether ? Text("Schedule Together") : Text("Schedule"))
                                    .farrierFlowStandardPrimaryActionLabel()
                            }
                            .farrierFlowStandardPrimaryAction()
                            .disabled(isScheduling || model.makeSeed() == nil)
                            .accessibilityIdentifier("next-appointment-confirm")
                        }
                        Button("Not Now", role: .cancel, action: finish)
                            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
                            .buttonStyle(.plain)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .accessibilityIdentifier("next-appointment-not-now")
                    }
                    .padding(.horizontal, SpacingTokens.standard)
                    .padding(.vertical, SpacingTokens.compact)
                    .background(ColorTokens.background)
                }
                .onAppear(perform: load)
                .alert(item: $model.alert) {
                    Alert(title: Text($0.title), message: Text($0.message))
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.loadState {
        case .loading:
            ProgressView("Loading Next Appointment…")
        case .failed:
            ContentUnavailableView {
                Label("Next Appointment Unavailable", systemImage: "calendar.badge.exclamationmark")
            } description: {
                Text("The current visit and schedule couldn’t be loaded.")
            } actions: {
                Button("Retry", action: load)
            }
        case .loaded:
            if let projection = model.projection {
                loadedForm(projection)
            }
        }
    }

    private func loadedForm(_ projection: NextAppointmentAssistantProjection) -> some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    DatePicker(
                        "Proposed Start",
                        selection: Binding(
                            get: { model.projection?.proposedStart ?? projection.proposedStart },
                            set: { proposedStart in
                                model.setProposedStart(proposedStart)
                            }
                        ),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .environment(\.timeZone, model.appointmentTimeZone)
                    if booksTogether {
                        Text("All selected horses will be booked for this start.")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                    if !projection.hasFollowUpSuggestion {
                        Text("No selected Horse has a follow-up suggestion. Choose any available start.")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                } footer: {
                    Text("Last visit at \(projection.sourceBarnName) on \(dateFormatter.date(projection.sourceWorkDate))")
                }
                .listRowBackground(ColorTokens.recordSurface)

                RecordSection(Text("Horses")) {
                    ForEach(projection.options) { option in
                        horseRow(option)
                    }
                }
                .listRowBackground(ColorTokens.recordSurface)
            }
            .farrierFlowScrollBackground()
            .environment(\.timeZone, model.appointmentTimeZone)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ColorTokens.background)
    }

    private func horseRow(_ option: NextAppointmentHorseOption) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            horseSelection(option)
            horseSchedule(option)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func horseSelection(_ option: NextAppointmentHorseOption) -> some View {
        if option.unavailabilityReason == nil {
            Toggle(
                isOn: Binding(
                    get: { selectedState(for: option.id, fallback: option.isSelected) },
                    set: { isSelected in
                        if isSelected != selectedState(
                            for: option.id,
                            fallback: option.isSelected
                        ) {
                            model.toggleHorse(option.id)
                        }
                    }
                )
            ) {
                horseIdentity(option)
            }
            .toggleStyle(.switch)
            .frame(minHeight: SpacingTokens.minimumTouchTarget)
            .accessibilityLabel(option.horseName)
            .accessibilityValue(accessibilityValue(for: option))
            .accessibilityIdentifier("next-appointment-horse-\(option.horseName)")
            .disabled(!subscription.allowsMutations)
        } else {
            horseIdentity(option)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(option.horseName)
                .accessibilityValue(accessibilityValue(for: option))
                .accessibilityIdentifier("next-appointment-horse-\(option.horseName)")
        }
    }

    @ViewBuilder
    private func horseSchedule(_ option: NextAppointmentHorseOption) -> some View {
        if let suggestedStart = option.suggestedStart {
            Divider()
            VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                suggestedDate(suggestedStart)
                if let bookingDifference = bookingDifference(for: option) {
                    Text(bookingDifference)
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            }
        } else if option.outcome == .serviced, option.unavailabilityReason == nil {
            Text("Suggestion unavailable")
                .font(Typography.recordMetadata)
                .foregroundStyle(ColorTokens.textSecondary)
        }
        if let reason = option.unavailabilityReason {
            Text(unavailabilityText(reason, option: option))
                .font(Typography.recordMetadata)
                .foregroundStyle(ColorTokens.textSecondary)
        }
    }

    private func horseIdentity(_ option: NextAppointmentHorseOption) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            Text(option.horseName)
                .font(Typography.recordTitle)
            if option.outcome != .serviced {
                Text(outcomeText(option.outcome))
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            if option.outcome == .serviced, let weeks = option.intervalWeeks {
                Text("Interval: \(AppointmentIntervalFormatter.string(weeks: weeks, locale: locale))")
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
    }

    private func suggestedDate(_ start: Date) -> some View {
        let label = Text("Suggested").foregroundStyle(ColorTokens.textSecondary)
        let date = Text(verbatim: formattedDate(start))
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                label.fixedSize()
                Spacer(minLength: 0)
                date.fixedSize()
            }
            VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                label
                date
            }
        }
        .font(Typography.recordMetadata)
    }

    private var booksTogether: Bool {
        (model.projection?.options.filter(\.isSelected).count ?? 0) > 1
    }

    private func bookingDifference(for option: NextAppointmentHorseOption) -> String? {
        guard booksTogether, option.isSelected, let projected = model.projection,
              let suggestedStart = option.suggestedStart,
              !calendar.isDate(suggestedStart, equalTo: projected.proposedStart, toGranularity: .minute) else {
            return nil
        }
        return String(localized: "Books for \(formattedDate(projected.proposedStart))", locale: locale)
    }

    private func finish() {
        dismiss()
        if returnsToToday { selectedAppTab?.wrappedValue = .today }
    }

    private func load() {
        let projectionNow = appClock.now()
        model.load(
            in: context,
            now: projectionNow,
            calendar: calendar,
            locale: locale
        )
    }

    private func selectedState(
        for optionID: PersistentIdentifier,
        fallback: Bool
    ) -> Bool {
        model.projection?.options.first { $0.id == optionID }?.isSelected ?? fallback
    }

    private func outcomeText(_ outcome: VisitOutcome) -> String {
        switch outcome {
        case .pending:
            return String(localized: "Pending", locale: locale)
        case .serviced:
            return String(localized: "Serviced", locale: locale)
        case .notServiced:
            return String(localized: "Not Serviced", locale: locale)
        }
    }

    private func unavailabilityText(
        _ reason: NextAppointmentHorseUnavailabilityReason,
        option: NextAppointmentHorseOption
    ) -> String {
        switch reason {
        case .alreadyScheduled:
            let date: String?
            if let scheduledAppointmentStart = option.scheduledAppointmentStart {
                date = formattedDate(scheduledAppointmentStart)
            } else {
                date = nil
            }
            let location = option.scheduledServiceLocationName
            return [String(localized: "Already Scheduled", locale: locale), date, location]
                .compactMap { $0 }
                .formatted(.list(type: .and).locale(locale))
        case .newerServicedVisit:
            return String(localized: "Newer serviced Visit recorded", locale: locale)
        case .moved:
            let location = option.currentServiceLocationName
                ?? String(localized: "another Service Location", locale: locale)
            return String(localized: "Moved to \(location)", locale: locale)
        case .clientUnavailable:
            return String(localized: "Client unavailable", locale: locale)
        case .invalidAppointmentInterval:
            return String(localized: "Appointment interval unavailable", locale: locale)
        case .invalidOutcome:
            return String(localized: "Visit outcome unavailable", locale: locale)
        case .invalidCurrentGraph:
            return String(localized: "Horse details unavailable", locale: locale)
        }
    }

    private func accessibilityValue(for option: NextAppointmentHorseOption) -> String {
        var values = [outcomeText(option.outcome)]
        if option.outcome == .serviced, let weeks = option.intervalWeeks {
            values.append(AppointmentIntervalFormatter.string(weeks: weeks, locale: locale))
        }
        if let suggestedStart = option.suggestedStart {
            values.append(
                String(localized: "Suggested \(formattedDate(suggestedStart))", locale: locale)
            )
        } else if option.outcome == .serviced, option.unavailabilityReason == nil {
            values.append(String(localized: "Suggestion unavailable", locale: locale))
        }
        if let bookingDifference = bookingDifference(for: option) {
            values.append(bookingDifference)
        }
        if let reason = option.unavailabilityReason {
            values.append(unavailabilityText(reason, option: option))
        } else {
            values.append(
                selectedState(for: option.id, fallback: option.isSelected)
                    ? String(localized: "Selected", locale: locale)
                    : String(localized: "Not selected", locale: locale)
            )
        }
        return values.formatted(.list(type: .and).locale(locale))
    }

    private var dateFormatter: RecordDateFormatter {
        RecordDateFormatter(now: appClock.now(), calendar: calendar, locale: locale, timeZone: model.appointmentTimeZone)
    }

    private func formattedDate(_ date: Date) -> String {
        dateFormatter.dateTime(date)
    }
}
