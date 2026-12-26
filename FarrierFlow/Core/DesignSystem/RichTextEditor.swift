import SwiftUI
import UIKit

@available(iOS 26, *)
struct RichTextEditor: UIViewRepresentable {
    @Binding var document: AttributedString
    @Binding var isFocused: Bool
    let editing: RichTextEditing
    var accessibilityName: String = String(localized: "Message Draft")
    var identifier = "appointment-message-body"
    var height: CGFloat = 210
    var programmaticFocus = false
    var maximumCharacters: Int? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fontResolutionContext) private var fontContext

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.tintColor = ColorTokens.Palette.brandActionText
        view.adjustsFontForContentSizeCategory = true
        view.keyboardDismissMode = .interactive
        view.accessibilityLabel = accessibilityName
        view.accessibilityIdentifier = identifier
        editing.toggleStyle = { [weak view, weak coordinator = context.coordinator] style in
            if let view { coordinator?.toggle(style, in: view) }
        }
        editing.toggleList = { [weak view, weak coordinator = context.coordinator] list in
            if let view { coordinator?.toggle(list, in: view) }
        }
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.accessibilityLabel = accessibilityName
        context.coordinator.render(document, in: view)
        if !isFocused, view.isFirstResponder {
            view.resignFirstResponder()
        } else if programmaticFocus, isFocused, !view.isFirstResponder {
            Task { @MainActor [weak view, weak coordinator = context.coordinator] in
                guard let view, view.window != nil, !view.isFirstResponder,
                      coordinator?.parent.isFocused == true else { return }
                view.becomeFirstResponder()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: RichTextEditor
        private var renderedDocument: AttributedString?
        private var renderedTextSize: DynamicTypeSize?
        private var isRendering = false

        init(_ parent: RichTextEditor) { self.parent = parent }

        func render(_ draft: AttributedString, in view: UITextView) {
            guard renderedDocument != draft || renderedTextSize != parent.dynamicTypeSize else { return }
            isRendering = true
            defer { isRendering = false }
            renderedDocument = draft
            renderedTextSize = parent.dynamicTypeSize
            let styled = NSMutableAttributedString(string: "")
            for run in draft.runs {
                let attributes = Set(RichTextStyle.allCases.filter {
                    $0.isActive(in: run.attributes, context: parent.fontContext)
                })
                styled.append(NSAttributedString(string: String(draft[run.range].characters),
                                                 attributes: nativeAttributes(attributes, in: view)))
            }
            let previousSelection = view.selectedRange
            view.attributedText = styled
            if NSMaxRange(previousSelection) <= styled.length { view.selectedRange = previousSelection }
            if styled.length == 0 { view.typingAttributes = nativeAttributes([], in: view) }
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.isFocused = true
            refreshControls(in: textView)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.isFocused { parent.isFocused = false }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            if !isRendering, textView.isFirstResponder { refreshControls(in: textView) }
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard let maximum = parent.maximumCharacters, let current = view.text,
                  let replacement = Range(range, in: current) else { return true }
            let proposed = current.replacingCharacters(in: replacement, with: text)
            return proposed == InputLimits.accepting(proposed, previous: current, maximum: maximum, rejectOverflow: true)
        }

        func textViewDidChange(_ view: UITextView) {
            guard !isRendering else { return }
            var draft = makeDraft(from: view)
            var chosen = selection(in: draft, for: view)
            let typed = draft
            if view.markedTextRange == nil {
                RichTextListStyle.continueAfterReturn(from: parent.document, in: &draft, selection: &chosen)
            }
            if draft != typed, fits(draft, previous: parent.document) {
                apply(draft, selection: chosen, in: view)
            } else {
                publish(typed, in: view)
            }
        }

        func toggle(_ style: RichTextStyle, in view: UITextView) {
            let enabled = !parent.editing.activeStyles.contains(style)
            let range = view.selectedRange
            if range.length == 0 {
                var styles = styles(in: view.typingAttributes)
                if enabled { styles.insert(style) } else { styles.remove(style) }
                view.typingAttributes = nativeAttributes(styles, in: view)
                refreshControls(in: view)
                return
            }

            let storage = view.textStorage
            var changes: [(NSRange, [NSAttributedString.Key: Any])] = []
            storage.enumerateAttributes(in: range) { attributes, subrange, _ in
                var styles = self.styles(in: attributes)
                if enabled { styles.insert(style) } else { styles.remove(style) }
                changes.append((subrange, self.nativeAttributes(styles, in: view)))
            }
            storage.beginEditing()
            for (subrange, attributes) in changes { storage.addAttributes(attributes, range: subrange) }
            storage.endEditing()
            view.selectedRange = range
            publish(makeDraft(from: view), in: view)
        }

        func toggle(_ list: RichTextListStyle, in view: UITextView) {
            var draft = parent.document
            var chosen = selection(in: draft, for: view)
            list.apply(to: &draft, selection: &chosen)
            if fits(draft, previous: parent.document) {
                apply(draft, selection: chosen, in: view)
            }
        }

        private func fits(_ draft: AttributedString, previous: AttributedString) -> Bool {
            guard let maximum = parent.maximumCharacters else { return true }
            let count = draft.characters.count
            return count <= maximum || count <= previous.characters.count
        }

        private func apply(_ draft: AttributedString, selection: AttributedTextSelection, in view: UITextView) {
            let text = String(draft.characters)
            let typing = view.typingAttributes
            render(draft, in: view)
            let range: Range<AttributedString.Index>
            switch selection.indices(in: draft) {
            case .insertionPoint(let index): range = index..<index
            case .ranges(let ranges): range = ranges.ranges.first ?? draft.endIndex..<draft.endIndex
            }
            if let lower = String.Index(range.lowerBound, within: text),
               let upper = String.Index(range.upperBound, within: text) {
                view.selectedRange = NSRange(lower..<upper, in: text)
                if lower == upper { view.typingAttributes = typing }
            }
            publish(draft, in: view)
        }

        private func publish(_ draft: AttributedString, in view: UITextView) {
            renderedDocument = draft
            parent.document = draft
            refreshControls(in: view)
        }

        private func refreshControls(in view: UITextView) {
            let range = view.selectedRange
            var active = styles(in: view.typingAttributes)
            if range.length > 0 {
                active = Set(RichTextStyle.allCases)
                view.textStorage.enumerateAttributes(in: range) { attributes, _, _ in
                    active.formIntersection(self.styles(in: attributes))
                }
            }
            parent.editing.activeStyles = active
            let draft = parent.document
            let chosen = selection(in: draft, for: view)
            parent.editing.activeList =
                RichTextListStyle.bullets.isActive(in: draft, selection: chosen) ? .bullets
                : RichTextListStyle.numbers.isActive(in: draft, selection: chosen) ? .numbers : nil
        }

        private func selection(in draft: AttributedString, for view: UITextView) -> AttributedTextSelection {
            let text = String(draft.characters)
            guard let range = Range(view.selectedRange, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: draft),
                  let upper = AttributedString.Index(range.upperBound, within: draft) else {
                return AttributedTextSelection(insertionPoint: draft.endIndex)
            }
            return range.isEmpty ? AttributedTextSelection(insertionPoint: lower)
                : AttributedTextSelection(range: lower..<upper)
        }

        private func makeDraft(from view: UITextView) -> AttributedString {
            let text = view.textStorage.string as NSString
            var draft = AttributedString()
            view.textStorage.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
                var part = AttributedString(text.substring(with: range))
                var formatting = AttributeContainer()
                let active = self.styles(in: attributes)
                for style in RichTextStyle.allCases where active.contains(style) {
                    style.set(true, on: &formatting)
                }
                part.setAttributes(formatting)
                draft += part
            }
            return draft
        }

        private func nativeAttributes(_ styles: Set<RichTextStyle>,
                                      in view: UITextView) -> [NSAttributedString.Key: Any] {
            let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: view.traitCollection)
            var traits = body.fontDescriptor.symbolicTraits.subtracting([.traitBold, .traitItalic])
            if styles.contains(.bold) { traits.insert(.traitBold) }
            if styles.contains(.italic) { traits.insert(.traitItalic) }
            let descriptor = body.fontDescriptor.withSymbolicTraits(traits) ?? body.fontDescriptor
            let font = UIFont(descriptor: descriptor, size: body.pointSize)
            return [
                .font: font,
                .foregroundColor: ColorTokens.Palette.textPrimary,
                .underlineStyle: styles.contains(.underline) ? NSUnderlineStyle.single.rawValue : 0
            ]
        }

        private func styles(in attributes: [NSAttributedString.Key: Any]) -> Set<RichTextStyle> {
            let traits = (attributes[.font] as? UIFont)?.fontDescriptor.symbolicTraits ?? []
            var styles: Set<RichTextStyle> = []
            if traits.contains(.traitBold) { styles.insert(.bold) }
            if traits.contains(.traitItalic) { styles.insert(.italic) }
            if (attributes[.underlineStyle] as? Int ?? 0) > 0 { styles.insert(.underline) }
            return styles
        }
    }
}

@Observable
@MainActor
final class RichTextEditing {
    @ObservationIgnored var toggleStyle: ((RichTextStyle) -> Void)?
    @ObservationIgnored var toggleList: ((RichTextListStyle) -> Void)?
    var activeStyles: Set<RichTextStyle> = []
    var activeList: RichTextListStyle?
}
