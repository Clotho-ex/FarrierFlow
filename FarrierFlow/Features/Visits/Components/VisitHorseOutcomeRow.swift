import SwiftUI

struct VisitHorseOutcomeRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let horse: VisitHorseDraft
    let plannedService: ServiceChoice?
    let onMarkServiced: () -> Void
    let onOutcomeSelected: (VisitOutcome) -> Void
    let onUndoServiced: (() -> Void)?

    var body: some View {
        if horse.outcome == .serviced, let onUndoServiced {
            Button(action: onUndoServiced) {
                actionLabel("Undo Serviced")
            }
            .farrierFlowBorderedAction()
            .accessibilityIdentifier("visit-undo-serviced-\(horse.horseName)")
        } else if horse.workItems.isEmpty {
            if horse.outcome == .notServiced {
                outcomeAction("Undo Not Serviced", outcome: .pending)
            } else {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: SpacingTokens.compact))
                    : AnyLayout(HStackLayout(spacing: SpacingTokens.compact))
                layout {
                    markServicedAction
                    outcomeAction("Mark Not Serviced", outcome: .notServiced)
                }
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

    private var markServicedAction: some View {
        Button(action: onMarkServiced) {
            actionLabel("Mark Serviced")
        }
        .farrierFlowStandardPrimaryAction()
        .accessibilityHint(
            plannedService.map { Text("Record \($0.name) as performed for \(horse.horseName)") }
                ?? Text("Choose an active service to record the work performed.")
        )
        .accessibilityIdentifier(plannedService == nil
                                 ? "visit-mark-serviced-\(horse.horseName)"
                                 : "visit-record-planned-\(horse.horseName)")
    }

    private func outcomeAction(_ title: LocalizedStringKey, outcome: VisitOutcome) -> some View {
        Button {
            onOutcomeSelected(outcome)
        } label: {
            actionLabel(title)
        }
        .farrierFlowBorderedAction()
        .accessibilityIdentifier("visit-outcome-\(horse.horseName)")
    }

    private func actionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Typography.recordMetadata.weight(.semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }
}
