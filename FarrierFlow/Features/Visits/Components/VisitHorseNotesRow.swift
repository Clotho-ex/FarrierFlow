import SwiftData
import SwiftUI

struct VisitHorseNotesRow: View {
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Binding var isExpanded: Bool
    @Binding var note: String
    @FocusState.Binding var focusedHorseID: PersistentIdentifier?
    let horseID: PersistentIdentifier
    let horseName: String
    var isNotServiced = false

    private var title: LocalizedStringKey { isNotServiced ? "Reason" : "Work Notes" }

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            Button {
                isExpanded.toggle()
            } label: {
                VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                    if !isExpanded, TextNormalization.optional(note) == nil {
                        HStack {
                            Text(title)
                            Spacer(minLength: SpacingTokens.compact)
                            Text("Add Note")
                                .foregroundStyle(ColorTokens.brandActionText)
                        }
                    } else {
                        Text(title)
                        if !isExpanded {
                            Text(verbatim: note)
                                .lineLimit(2)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("visit-work-notes-toggle-\(horseName)")
            if isExpanded {
                if subscription.allowsMutations {
                    TextField(title, text: $note, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focusedHorseID, equals: horseID)
                        .accessibilityLabel(Text(title))
                        .accessibilityIdentifier("visit-work-notes-\(horseName)")
                        .inputLimit($note, maximum: InputLimits.notes)
                        .task {
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            focusedHorseID = horseID
                        }
                } else {
                    Text(verbatim: note)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .focusedInputAnchor(horseID)
    }
}
