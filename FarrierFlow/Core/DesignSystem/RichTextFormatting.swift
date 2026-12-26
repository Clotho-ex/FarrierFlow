import SwiftUI

enum RichTextStyle: String, CaseIterable {
    case bold, italic, underline

    var title: LocalizedStringKey {
        switch self {
        case .bold: "Bold"
        case .italic: "Italic"
        case .underline: "Underline"
        }
    }

    @available(iOS 26, *)
    func isActive(in attributes: AttributeContainer, context: Font.Context) -> Bool {
        switch self {
        case .bold: attributes.swiftUI.font?.resolve(in: context).isBold == true
        case .italic: attributes.swiftUI.font?.resolve(in: context).isItalic == true
        case .underline: attributes.swiftUI.underlineStyle != nil
        }
    }

    @available(iOS 26, *)
    func set(_ active: Bool, on attributes: inout AttributeContainer) {
        switch self {
        case .bold:
            attributes.swiftUI.font = (attributes.swiftUI.font ?? .body).bold(active)
        case .italic:
            attributes.swiftUI.font = (attributes.swiftUI.font ?? .body).italic(active)
        case .underline:
            attributes.swiftUI.underlineStyle = active ? .single : nil
        }
    }
}

enum RichTextListStyle: Equatable {
    case bullets, numbers

    @available(iOS 26, *)
    func isActive(in draft: AttributedString, selection: AttributedTextSelection) -> Bool {
        let lines = lineOffsets(in: draft, selection: selection)
        return !lines.isEmpty && lines.allSatisfy { Self.marker(in: draft, at: $0)?.style == self }
    }

    @available(iOS 26, *)
    func apply(to draft: inout AttributedString, selection: inout AttributedTextSelection) {
        let lines = lineOffsets(in: draft, selection: selection)
        let removing = lines.allSatisfy { Self.marker(in: draft, at: $0)?.style == self }
        let caretInMarker: Bool
        if case .insertionPoint(let index) = selection.indices(in: draft), let first = lines.first {
            let offset = draft.characters.distance(from: draft.startIndex, to: index)
            caretInMarker = offset <= first + (Self.marker(in: draft, at: first)?.length ?? 0)
        } else {
            caretInMarker = false
        }
        let typing = caretInMarker ? selection.typingAttributes(in: draft) : nil
        draft.transform(updating: &selection) { draft in
            for (number, offset) in lines.enumerated().reversed() {
                let prefix = removing ? "" : marker(number: number + 1)
                Self.replaceMarker(in: &draft, at: offset, with: prefix)
            }
        }
        if caretInMarker, let first = lines.first {
            let offset = first + (removing ? 0 : marker(number: 1).count)
            selection = AttributedTextSelection(insertionPoint: draft.characters.index(draft.startIndex, offsetBy: offset),
                                                typingAttributes: typing)
        }
    }

    @available(iOS 26, *)
    static func continueAfterReturn(from old: AttributedString, in draft: inout AttributedString,
                                    selection: inout AttributedTextSelection) {
        let oldText = old.characters
        let newText = draft.characters
        guard newText.count == oldText.count + 1 else { return }
        let matchingPrefix = zip(oldText, newText).prefix(while: { $0.0 == $0.1 }).count
        var offset = matchingPrefix
        if case .insertionPoint(let point) = selection.indices(in: draft), point > draft.startIndex {
            let proposed = newText.distance(from: draft.startIndex, to: point) - 1
            if proposed <= matchingPrefix,
               newText.dropFirst(proposed + 1).elementsEqual(oldText.dropFirst(proposed)) {
                offset = proposed
            }
        }
        let newline = newText.index(draft.startIndex, offsetBy: offset)
        guard newText[newline].isNewline,
              newText.suffix(from: newText.index(after: newline)).elementsEqual(oldText.dropFirst(offset)) else { return }
        let start = lineStart(in: draft, at: newline)
        let startOffset = newText.distance(from: draft.startIndex, to: start)
        guard let marker = marker(in: draft, at: startOffset) else { return }
        let contentStart = newText.index(start, offsetBy: marker.length)
        let typing: AttributeContainer?
        if case .insertionPoint = selection.indices(in: draft) {
            typing = selection.typingAttributes(in: draft)
        } else {
            typing = nil
        }
        let caretOffset: Int

        if contentStart >= newline || newText[contentStart..<newline].allSatisfy(\.isWhitespace) {
            draft.removeSubrange(start..<newText.index(after: newline))
            caretOffset = startOffset
        } else {
            let next = newText.index(after: newline)
            let prefix = marker.style.marker(number: marker.number + 1)
            draft.insert(AttributedString(prefix), at: next)
            caretOffset = offset + 1 + prefix.count
            if marker.style == .numbers {
                renumberFollowingItems(in: &draft, after: caretOffset, startingAt: marker.number + 2)
            }
        }
        selection = AttributedTextSelection(insertionPoint: draft.characters.index(draft.startIndex, offsetBy: caretOffset),
                                            typingAttributes: typing)
    }

    @available(iOS 26, *)
    private func lineOffsets(in draft: AttributedString, selection: AttributedTextSelection) -> [Int] {
        let ranges: [Range<AttributedString.Index>]
        switch selection.indices(in: draft) {
        case .insertionPoint(let point): ranges = [point..<point]
        case .ranges(let selected): ranges = Array(selected.ranges)
        }

        let characters = draft.characters
        return Set(ranges.flatMap { range in
            let first = Self.lineStart(in: draft, at: range.lowerBound)
            let next = characters[range].indices.compactMap { index -> AttributedString.Index? in
                let next = characters.index(after: index)
                return characters[index].isNewline && next < range.upperBound ? next : nil
            }
            return ([first] + next).map { characters.distance(from: characters.startIndex, to: $0) }
        }).sorted()
    }

    private static func lineStart(in draft: AttributedString, at index: AttributedString.Index) -> AttributedString.Index {
        let characters = draft.characters
        return characters[..<index].lastIndex(where: \.isNewline).map { characters.index(after: $0) } ?? draft.startIndex
    }

    private static func marker(in draft: AttributedString, at offset: Int)
    -> (style: Self, length: Int, number: Int)? {
        let start = draft.characters.index(draft.startIndex, offsetBy: offset)
        let text = String(draft.characters[start...].prefix(11))
        if text.hasPrefix("• ") { return (.bullets, 2, 0) }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 9, text.dropFirst(digits.count).hasPrefix(". "),
              let number = Int(digits) else { return nil }
        return (.numbers, digits.count + 2, number)
    }

    private func marker(number: Int) -> String { self == .bullets ? "• " : "\(number). " }

    private static func replaceMarker(in draft: inout AttributedString, at offset: Int, with prefix: String) {
        let start = draft.characters.index(draft.startIndex, offsetBy: offset)
        let end = draft.characters.index(start, offsetBy: marker(in: draft, at: offset)?.length ?? 0)
        draft.replaceSubrange(start..<end, with: AttributedString(prefix))
    }

    private static func renumberFollowingItems(in draft: inout AttributedString, after caret: Int, startingAt number: Int) {
        let characters = draft.characters
        let start = characters.index(draft.startIndex, offsetBy: caret)
        var following: [Int] = []
        for newline in characters[start...].indices where characters[newline].isNewline {
            let offset = characters.distance(from: draft.startIndex, to: characters.index(after: newline))
            guard marker(in: draft, at: offset)?.style == .numbers else { break }
            following.append(offset)
        }
        for (index, offset) in following.enumerated().reversed() {
            replaceMarker(in: &draft, at: offset, with: Self.numbers.marker(number: number + index))
        }
    }
}
