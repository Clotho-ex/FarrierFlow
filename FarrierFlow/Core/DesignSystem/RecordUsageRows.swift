import SwiftUI

struct LinkedAppointmentRow: View {
    @Environment(\.recordDates) private var recordDates
    let appointment: RecordUsageSnapshot.AppointmentReference
    var allowsNavigation = true

    var body: some View {
        Group {
            if allowsNavigation {
                NavigationLink(value: ClientRoute.appointment(appointment.id)) { label }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityHint("Opens the appointment details")
            } else {
                label
            }
        }
        .accessibilityIdentifier("linked-appointment-\(appointment.location)")
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            let timeZone = appointment.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? recordDates.timeZone
            Text(verbatim: recordDates.inTimeZone(timeZone).dateTime(appointment.startDate))
                .font(Typography.recordTitle)
                .foregroundStyle(ColorTokens.textPrimary)
            Text(appointment.location)
            if let others = appointment.otherHorseNames {
                if !others.isEmpty {
                    Text("Also scheduled: \(others.formatted(.list(type: .and)))")
                }
            } else {
                Text(appointment.horseNames.formatted(.list(type: .and)))
            }
        }
        .font(Typography.recordMetadata)
        .foregroundStyle(ColorTokens.textSecondary)
        .accessibilityElement(children: .combine)
    }
}

struct LinkedVisitRow: View {
    @Environment(\.recordDates) private var recordDates
    let visit: RecordUsageSnapshot.VisitReference
    var allowsNavigation = true

    var body: some View {
        Group {
            if allowsNavigation {
                NavigationLink(value: ClientRoute.visit(visit.id)) { label }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityHint("Opens the visit details")
            } else {
                label
            }
        }
        .accessibilityIdentifier("linked-visit-\(visit.horseNames.joined(separator: ", "))")
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            Text(verbatim: recordDates.dateTime(visit.startedAt))
                .font(Typography.recordTitle)
                .foregroundStyle(ColorTokens.textPrimary)
            Text(visit.location)
            Text(visit.horseNames.joined(separator: ", "))
            if !visit.serviceNames.isEmpty {
                Text(visit.serviceNames.joined(separator: ", "))
            }
            Text(visit.isCompleted ? "Completed" : "In Progress")
            ForEach(visit.invoiceNumbers, id: \.self) { number in
                Text("Invoice \(number)")
            }
        }
        .font(Typography.recordMetadata)
        .foregroundStyle(ColorTokens.textSecondary)
        .accessibilityElement(children: .combine)
    }
}
