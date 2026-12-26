import SwiftData
import SwiftUI

struct VisitHorseNotesRow: View {
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Binding var isExpanded: Bool
    @Binding var note: String
    @Binding var richFocusedHorseID: PersistentIdentifier?
    @FocusState.Binding var focusedHorseID: PersistentIdentifier?
    let horseID: PersistentIdentifier
    let horseName: String
    let formatting: Data?
    let editing: RichTextEditing
    let updateFormattedNote: (String, Data?) -> Void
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
                            Text(WorkNoteFormatting.display(note, formatting: formatting, font: .subheadline))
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
                    editor
                        .task {
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            if #available(iOS 26, *) { richFocusedHorseID = horseID }
                            else { focusedHorseID = horseID }
                        }
                } else {
                    Text(WorkNoteFormatting.display(note, formatting: formatting))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .focusedInputAnchor(horseID)
    }

    @ViewBuilder
    private var editor: some View {
        if #available(iOS 26, *) {
            VisitRichWorkNote(
                note: note, formatting: formatting,
                isFocused: Binding(
                    get: { richFocusedHorseID == horseID },
                    set: { focused in
                        if focused { richFocusedHorseID = horseID }
                        else if richFocusedHorseID == horseID { richFocusedHorseID = nil }
                    }
                ),
                editing: editing,
                name: isNotServiced ? String(localized: "Reason") : String(localized: "Work Notes"),
                identifier: "visit-work-notes-\(horseName)",
                onChange: updateFormattedNote
            )
        } else {
            TextField(title, text: $note, axis: .vertical)
                .lineLimit(3...8)
                .focused($focusedHorseID, equals: horseID)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier("visit-work-notes-\(horseName)")
                .inputLimit($note, maximum: InputLimits.notes)
        }
    }
}

@available(iOS 26, *)
private struct VisitRichWorkNote: View {
    @Environment(\.fontResolutionContext) private var fontContext
    let note: String
    let formatting: Data?
    @Binding var isFocused: Bool
    let editing: RichTextEditing
    let name: String
    let identifier: String
    let onChange: (String, Data?) -> Void

    var body: some View {
        RichTextEditor(
            document: Binding(
                get: { WorkNoteFormatting.display(note, formatting: formatting) },
                set: { draft in
                    onChange(String(draft.characters), WorkNoteFormatting.data(for: draft, context: fontContext))
                }
            ),
            isFocused: $isFocused, editing: editing,
            accessibilityName: name, identifier: identifier, height: 124,
            programmaticFocus: true, maximumCharacters: InputLimits.notes
        )
    }
}
