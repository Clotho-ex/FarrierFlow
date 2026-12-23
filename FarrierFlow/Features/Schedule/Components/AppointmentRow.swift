import SwiftUI

struct AppointmentRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let startDate: Date
    let summary: AppointmentRowSummary
    var isInCompletedList = false

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            headerLayout {
                Text(startDate, format: .dateTime.hour().minute())
                    .font(.title2.weight(.semibold))
                    .accessibilityLabel(Text(verbatim: startDate.formatted(Date.FormatStyle(
                        date: .omitted,
                        time: .shortened, locale: locale, timeZone: appointmentTimeZone
                    ))))
                if let identifier = summary.timeZoneIdentifier, let zone = TimeZone(identifier: identifier), zone != .current {
                    Text(verbatim: zone.abbreviation(for: startDate) ?? identifier)
                        .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                }
                if summary.state != .scheduled && !hidesStatus {
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: SpacingTokens.compact) }
                    Text(summary.state.title)
                        .font(Typography.recordMetadata)
                        .foregroundStyle(statusColor(summary.state))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                Text(verbatim: summary.barnName)
                    .font(Typography.recordTitle)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: summary.horseDetail)
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let services = summary.plannedServices {
                Text(verbatim: services)
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, SpacingTokens.tight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        .lineLimit(nil)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(hidesStatus ? Text(summary.state.title) : Text(""))
        .accessibilityIdentifier("appointment-row-\(summary.barnName)")
        .environment(\.timeZone, appointmentTimeZone)
    }

    private var appointmentTimeZone: TimeZone {
        summary.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    private var hidesStatus: Bool {
        isInCompletedList && summary.state == .completed
    }

    private var headerLayout: AnyLayout {
        if dynamicTypeSize.isAccessibilitySize {
            AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.rowContent))
        } else {
            AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        }
    }

    private func statusColor(_ state: AppointmentRowSummary.State) -> Color {
        switch state {
        case .scheduled, .needsReview: ColorTokens.textSecondary
        case .inProgress: ColorTokens.brandActionText
        case .completed: ColorTokens.success
        }
    }
}

struct AppointmentReviewRow: View {
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    let startDate: Date
    let summary: AppointmentRowSummary

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            Text(verbatim: summary.barnName)
                .font(Typography.recordTitle)
            Text(verbatim: summary.horseDetail)
                .font(Typography.recordMetadata)
                .foregroundStyle(ColorTokens.textSecondary)
            Text(verbatim: dateAndTime)
                .font(.footnote)
                .foregroundStyle(ColorTokens.textSecondary)
                .accessibilityIdentifier("appointment-review-date")
            if summary.state == .inProgress {
                Text(summary.state.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ColorTokens.brandActionText)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(summary.state == .needsReview ? Text(summary.state.title) : Text(""))
        .accessibilityIdentifier("appointment-row-\(summary.barnName)")
    }

    private var dateAndTime: String {
        let appointmentZone = summary.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone
        let formatter = RecordDateFormatter(now: appClock.now(), calendar: calendar, locale: locale, timeZone: appointmentZone)
        let date = formatter.dateTime(startDate)
        guard appointmentZone != calendar.timeZone,
              let abbreviation = appointmentZone.abbreviation(for: startDate) else { return date }
        return "\(date) \(abbreviation)"
    }
}
