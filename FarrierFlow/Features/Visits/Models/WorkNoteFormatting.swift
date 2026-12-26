import CoreText
import SwiftUI
import UIKit

nonisolated enum WorkNoteFormatting {
    struct Span: Codable, Equatable, Sendable {
        var location: Int
        var length: Int
        var bold = false
        var italic = false
        var underline = false

        var range: NSRange { NSRange(location: location, length: length) }
        var hasStyle: Bool { bold || italic || underline }
    }

    private struct Document: Codable {
        let text: String
        let spans: [Span]
    }

    static func data(for text: String, spans: [Span]) -> Data? {
        guard !spans.isEmpty, valid(spans, length: text.utf16.count) else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(Document(text: text, spans: spans))
    }

    @available(iOS 26, *)
    static func data(for document: AttributedString, context: Font.Context) -> Data? {
        let text = String(document.characters)
        let spans: [Span] = document.runs.compactMap { run in
            guard let start = String.Index(run.range.lowerBound, within: text),
                  let end = String.Index(run.range.upperBound, within: text) else { return nil }
            let range = NSRange(start..<end, in: text)
            let font = run.swiftUI.font?.resolve(in: context)
            let span = Span(location: range.location, length: range.length,
                bold: font?.isBold == true, italic: font?.isItalic == true,
                underline: run.swiftUI.underlineStyle != nil)
            return span.hasStyle ? span : nil
        }
        return data(for: text, spans: spans)
    }

    static func normalized(text: String, formatting: Data?) -> (text: String?, formatting: Data?) {
        guard let trimmed = TextNormalization.optional(text) else { return (nil, nil) }
        let spans = spans(in: formatting, for: text)
        let bounds = (text as NSString).range(of: trimmed, options: .literal)
        guard bounds.location != NSNotFound else { return (trimmed, nil) }
        let adjusted = spans.compactMap { span -> Span? in
            let overlap = NSIntersectionRange(span.range, bounds)
            guard overlap.length > 0 else { return nil }
            var result = span
            result.location = overlap.location - bounds.location
            result.length = overlap.length
            return result
        }
        return (trimmed, data(for: trimmed, spans: adjusted))
    }

    static func display(_ text: String, formatting: Data?, font: Font = .body) -> AttributedString {
        var result = AttributedString(text)
        for span in spans(in: formatting, for: text) {
            guard let range = Range(span.range, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result) else { continue }
            if span.bold || span.italic {
                var face = font
                if span.bold { face = face.bold() }
                if span.italic { face = face.italic() }
                result[lower..<upper].swiftUI.font = face
            }
            if span.underline { result[lower..<upper].swiftUI.underlineStyle = .single }
        }
        return result
    }

    static func apply(_ formatting: Data?, for text: String, to attributed: NSMutableAttributedString, font: UIFont) {
        for span in spans(in: formatting, for: text) {
            if span.bold || span.italic {
                var traits = font.fontDescriptor.symbolicTraits
                if span.bold { traits.insert(.traitBold) }
                if span.italic { traits.insert(.traitItalic) }
                let descriptor = font.fontDescriptor.withSymbolicTraits(traits) ?? font.fontDescriptor
                attributed.addAttribute(.font, value: UIFont(descriptor: descriptor, size: font.pointSize), range: span.range)
            }
            if span.underline {
                attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: span.range)
                let coreTextKey = NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)
                if coreTextKey != .underlineStyle {
                    attributed.addAttribute(coreTextKey, value: CTUnderlineStyle.single.rawValue, range: span.range)
                }
            }
        }
    }

    private static func spans(in data: Data?, for text: String) -> [Span] {
        guard let data, let document = try? JSONDecoder().decode(Document.self, from: data),
              document.text == text, valid(document.spans, length: text.utf16.count) else { return [] }
        return document.spans
    }

    private static func valid(_ spans: [Span], length: Int) -> Bool {
        var previousEnd = 0
        for span in spans {
            guard span.hasStyle, span.location >= previousEnd, span.location <= length,
                  span.length > 0, span.length <= length - span.location else { return false }
            previousEnd = span.location + span.length
        }
        return true
    }
}
