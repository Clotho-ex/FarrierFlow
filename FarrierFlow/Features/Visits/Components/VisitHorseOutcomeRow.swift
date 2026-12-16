import SwiftUI

struct VisitHorseOutcomeRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let horse: VisitHorseDraft
    let onOutcomeSelected: (VisitOutcome) -> Void

    var body: some View {
        if horse.workItems.isEmpty {
            if horse.outcome == .notServiced {
                action("Undo Not Serviced", systemImage: "arrow.uturn.backward", outcome: .pending)
            } else {
                action("Mark Not Serviced", systemImage: "minus.circle", outcome: .notServiced)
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
            action("Confirm Recorded Work", systemImage: "checkmark", outcome: .serviced)
        }
    }

    private func action(_ title: LocalizedStringKey, systemImage: String, outcome: VisitOutcome) -> some View {
        Button {
            onOutcomeSelected(outcome)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                if !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .tint(ColorTokens.brandActionText)
        .accessibilityIdentifier("visit-outcome-\(horse.horseName)")
    }
}
