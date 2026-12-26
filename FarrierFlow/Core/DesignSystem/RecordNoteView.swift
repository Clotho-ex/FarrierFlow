import SwiftUI
import UIKit

struct RecordNoteView: View {
    let title: LocalizedStringKey
    let note: String
    var formatting: Data? = nil
    var noteIdentifier: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ColorTokens.textPrimary)
            noteBody
                .foregroundStyle(ColorTokens.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(SpacingTokens.related)
                .background(
                    ColorTokens.noteSurface,
                    in: .rect(cornerRadius: SpacingTokens.related)
                )
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private var noteBody: some View {
        let text = WorkNoteText(note: note, formatting: formatting)
        if let noteIdentifier {
            text.accessibilityIdentifier(noteIdentifier)
        } else {
            text
        }
    }
}

struct WorkNoteText: View {
    let note: String
    let formatting: Data?
    var compact = false
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17
    @ScaledMetric(relativeTo: .subheadline) private var compactSize: CGFloat = 15

    var body: some View {
        if let formatting {
            let font = UIFont.systemFont(ofSize: compact ? compactSize : bodySize)
            FormattedNoteTextView(
                text: Self.attributedNote(note, formatting: formatting, font: font, compact: compact),
                compact: compact
            )
            .accessibilityRepresentation { Text(verbatim: note) }
        } else {
            Text(verbatim: note)
                .font(compact ? .subheadline : .body)
                .lineLimit(compact ? 2 : nil)
        }
    }

    static func attributedNote(_ note: String, formatting: Data?, font: UIFont,
                               compact: Bool = false) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = compact ? 0 : 3
        let text = NSMutableAttributedString(string: note, attributes: [
            .font: font, .foregroundColor: ColorTokens.Palette.textSecondary, .paragraphStyle: paragraph
        ])
        WorkNoteFormatting.apply(formatting, for: note, to: text, font: font)
        return text
    }
}

// Keep the UIKit font traits used by the editor and the PDF. The SwiftUI
// rounded design still drops italics on read-only attributed Text.
private struct FormattedNoteTextView: UIViewRepresentable {
    let text: NSAttributedString
    let compact: Bool

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        view.isSelectable = !compact
        view.isUserInteractionEnabled = !compact
        view.textContainer.maximumNumberOfLines = compact ? 2 : 0
        view.textContainer.lineBreakMode = compact ? .byTruncatingTail : .byWordWrapping
        if view.attributedText != text { view.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}
