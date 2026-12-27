import SwiftUI

struct VisitHorseExecutionHeader: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    let horse: VisitHorseDraft
    let information: VisitHorseContext?
    let recordingIdentity: VisitHorseRecordingIdentity
    let showsClient: Bool
    @Binding var isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            // Keep the header independent of the expanding Form rows.
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(alignment: .center, spacing: SpacingTokens.compact) {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        name
                        if dynamicTypeSize.isAccessibilitySize, showsStatus { status }
                        ForEach(visibleIdentityDetails) { detail in
                            if detail.kind != .safetyNotes || information?.safetyNotes == nil || detail.value == nil {
                                Text(verbatim: detail.text(locale: locale))
                                    .font(Typography.recordMetadata)
                                    .foregroundStyle(ColorTokens.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if recordingIdentity.isAmbiguous, horse.outcome != .pending {
                            Text("Work Unavailable")
                                .font(Typography.recordMetadata)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                        if let serviceNames {
                            Text("\(serviceLabel): \(serviceNames)")
                                .font(Typography.recordMetadata)
                                .foregroundStyle(ColorTokens.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !dynamicTypeSize.isAccessibilitySize, showsStatus { status }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .frame(width: 14, height: 14)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("visit-horse-toggle-\(horse.horseName)")
            if let notes = information?.safetyNotes {
                HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(ColorTokens.warning)
                        .accessibilityHidden(true)
                    Text(verbatim: notes)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
                .foregroundStyle(ColorTokens.textPrimary)
                .padding(.bottom, showsClient ? SpacingTokens.compact : 0)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Safety note for \(horse.horseName): \(notes)")
                .accessibilityIdentifier("visit-safety-notes-\(horse.horseName)")
            }
            if showsClient, !recordingIdentity.details.contains(where: { $0.kind == .client }),
               let client = information?.clientName {
                Text("Client · \(client)")
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
    }

    private var name: some View {
        Text(verbatim: horse.horseName)
            .accessibilityIdentifier("visit-horse-name-\(horse.horseName)")
            .font(Typography.recordTitle)
            .foregroundStyle(ColorTokens.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var statusTitle: LocalizedStringResource {
        if recordingIdentity.isAmbiguous, horse.outcome == .pending { return "Work Unavailable" }
        if horse.outcome == .pending { return "In Progress" }
        return horse.outcome == .serviced && !horse.hasRecordedOutcome ? "Needs Service" : horse.outcome.localizedTitle
    }

    private var showsStatus: Bool {
        !isExpanded || horse.outcome != .serviced || !horse.hasRecordedOutcome
    }

    private var visibleIdentityDetails: [VisitHorseRecordingIdentity.Detail] {
        recordingIdentity.details.filter { detail in
            detail.kind != .plannedService || detail.value != serviceNames
        }
    }

    private var serviceLabel: String {
        horse.workItems.count == 1 ? String(localized: "Service", locale: locale) : String(localized: "Services", locale: locale)
    }

    private var serviceNames: String? {
        guard !isExpanded, horse.outcome == .serviced, horse.hasRecordedOutcome else { return nil }
        return horse.workItems.map(\.serviceNameSnapshot).formatted(.list(type: .and).locale(locale))
    }

    private var status: some View {
        Text(statusTitle)
            .accessibilityIdentifier("visit-horse-status-\(horse.horseName)")
            .font(Typography.recordMetadata.weight(.semibold))
            .foregroundStyle(ColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .rollingStateText(value: String(localized: statusTitle))
    }

    private var accessibilityLabel: String {
        var localizedStatus = statusTitle
        localizedStatus.locale = locale
        var parts = [horse.horseName, String(localized: localizedStatus)]
        parts += recordingIdentity.details.map { $0.text(locale: locale) }
        if recordingIdentity.isAmbiguous, horse.outcome != .pending {
            parts.append(String(localized: "Work Unavailable", locale: locale))
        }
        if let serviceNames { parts.append("\(serviceLabel): \(serviceNames)") }
        if !recordingIdentity.details.contains(where: { $0.kind == .client }), let client = information?.clientName {
            parts.append(String(localized: "Client, \(client)"))
        }
        if (!recordingIdentity.details.isEmpty || recordingIdentity.isAmbiguous),
           !recordingIdentity.details.contains(where: { $0.kind == .safetyNotes }),
           let notes = information?.safetyNotes {
            parts.append(String(localized: "Safety note for \(horse.horseName): \(notes)", locale: locale))
        }
        return parts.joined(separator: ", ")
    }
}
