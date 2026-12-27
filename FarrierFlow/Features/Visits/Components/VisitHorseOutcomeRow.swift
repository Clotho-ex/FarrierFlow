import SwiftUI

struct VisitHorseOutcomeRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    let horse: VisitHorseDraft
    let identityDetails: [VisitHorseRecordingIdentity.Detail]
    let plannedService: ServiceChoice?
    let onMarkServiced: () -> Void
    let onChooseService: (() -> Void)?
    let onOutcomeSelected: (VisitOutcome) -> Void
    let onUndoServiced: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            if dynamicTypeSize.isAccessibilitySize, !identityDetails.isEmpty,
               horse.outcome != .serviced || onUndoServiced != nil {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text(verbatim: horse.horseName)
                        .fontWeight(.semibold)
                    ForEach(identityDetails.filter { $0.kind != .plannedService }) { detail in
                        Text(verbatim: detail.value ?? detail.text(locale: locale))
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            }
            outcomeActions
        }
    }

    @ViewBuilder
    private var outcomeActions: some View {
        if horse.outcome == .serviced, let onUndoServiced {
            Button(action: onUndoServiced) {
                actionLabel("Undo Serviced")
            }
            .farrierFlowBorderedAction()
            .farrierFlowCardActionShape()
            .accessibilityLabel(outcomeLabel("Undo Serviced"))
            .accessibilityIdentifier("visit-undo-serviced-\(horse.horseName)")
        } else if horse.workItems.isEmpty {
            if horse.outcome == .notServiced {
                outcomeAction("Undo Not Serviced", outcome: .pending)
            } else {
                let fillsRowHeight = !dynamicTypeSize.isAccessibilitySize
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: SpacingTokens.compact))
                    : AnyLayout(HStackLayout(spacing: SpacingTokens.compact))
                layout {
                    primaryAction(fillsRowHeight: fillsRowHeight)
                    outcomeAction("Mark Not Serviced", outcome: .notServiced, fillsRowHeight: fillsRowHeight)
                }
                // The horizontal row takes the taller label's height, and both fills expand to it.
                .fixedSize(horizontal: false, vertical: fillsRowHeight)
            }
        } else if horse.outcome != .serviced {
            if horse.outcome == .notServiced {
                StatusNotice(
                    title: Text("Review Recorded Work"),
                    message: Text("Confirm the recorded services or remove them to keep this horse marked Not Serviced."),
                    tone: .warning
                )
                .accessibilityIdentifier("visit-outcome-conflict-\(horse.horseName)")
            }
            outcomeAction("Confirm Recorded Work", outcome: .serviced)
        }
    }

    private func primaryAction(fillsRowHeight: Bool) -> some View {
        Button(action: onChooseService ?? onMarkServiced) {
            actionLabel(onChooseService == nil ? "Mark Serviced" : "Choose Service", fillsRowHeight: fillsRowHeight)
        }
        .farrierFlowStandardPrimaryAction()
        .farrierFlowCardActionShape()
        .accessibilityLabel(
            onChooseService == nil
                ? outcomeLabel("Mark Serviced")
                : outcomeLabel("Choose Service", defaultLabel: Text("Choose Service for \(horse.horseName)"))
        )
        .accessibilityHint(
            plannedService.map { Text("Record \($0.name) as performed for \(horse.horseName)") }
                ?? Text("Choose an active service to record the work performed.")
        )
        .accessibilityIdentifier(primaryActionIdentifier)
    }

    private var primaryActionIdentifier: String {
        if onChooseService != nil { return "visit-add-service-\(horse.horseName)" }
        return plannedService == nil ? "visit-mark-serviced-\(horse.horseName)" : "visit-record-planned-\(horse.horseName)"
    }

    private func outcomeAction(
        _ title: LocalizedStringResource,
        outcome: VisitOutcome,
        fillsRowHeight: Bool = false
    ) -> some View {
        Button {
            onOutcomeSelected(outcome)
        } label: {
            actionLabel(title, fillsRowHeight: fillsRowHeight)
        }
        .farrierFlowBorderedAction()
        .farrierFlowCardActionShape()
        .accessibilityLabel(outcomeLabel(title))
        .accessibilityIdentifier("visit-outcome-\(horse.horseName)")
    }

    private func outcomeLabel(_ title: LocalizedStringResource, defaultLabel: Text? = nil) -> Text {
        guard !identityDetails.isEmpty else { return defaultLabel ?? Text(title) }
        var title = title
        title.locale = locale
        let action = String(localized: title)
        let details = identityDetails.map { $0.text(locale: locale) }.formatted(.list(type: .and).locale(locale))
        return Text("\(action) for \(horse.horseName). \(details)")
    }

    private func actionLabel(_ title: LocalizedStringResource, fillsRowHeight: Bool = false) -> some View {
        Text(title)
            .visitActionLabel()
            .frame(maxHeight: fillsRowHeight ? .infinity : nil)
            .contentShape(.rect)
    }
}
