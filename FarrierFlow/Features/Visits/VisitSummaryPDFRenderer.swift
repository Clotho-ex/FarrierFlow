import CoreText
import Foundation
import ImageIO
import UIKit

nonisolated struct VisitSummaryPDFContent: Sendable {
    enum Style: Equatable, Sendable { case title, heading, metadata, body, caption }
    struct Paragraph: Sendable {
        let text: String
        let style: Style
        var label: String? = nil
        var noteFormatting: Data? = nil
    }
    struct PhotoPage: Sendable {
        let id: UUID
        let caption: String
    }
    let paragraphs: [Paragraph]
    let photographs: [PhotoPage]
    let locale: Locale
    var metadata: VisitSummaryPDFMetadata? = nil

    var title: String {
        metadata?.title ?? String(localized: "Visit Summary", locale: locale)
    }
}

nonisolated struct VisitSummaryPDFMetadata: Sendable {
    let title: String
    let filename: String
    let author: String?
}

extension VisitSummaryRequest {
    nonisolated func content(calendar: Calendar, locale: Locale, reviewedAt: Date = .now) throws -> VisitSummaryPDFContent {
        let horses = try selectedHorses()
        var paragraphs: [VisitSummaryPDFContent.Paragraph] = []
        var photographs: [VisitSummaryPDFContent.PhotoPage] = []
        func append(_ text: String, _ style: VisitSummaryPDFContent.Style = .body) {
            paragraphs.append(.init(text: text, style: style))
        }
        func field(_ label: String, _ value: String, style: VisitSummaryPDFContent.Style = .metadata) {
            paragraphs.append(.init(text: String(localized: "\(label): \(value)", locale: locale), style: style, label: label))
        }
        func date(_ value: Date, timeZoneIdentifier: String? = nil) -> String {
            value.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale,
                calendar: calendar, timeZone: timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone).timeZone(.specificName(.short)))
        }
        append(String(localized: "Visit Summary", locale: locale), .title)
        if let name = source.businessName { field(String(localized: "Prepared by", locale: locale), name) }
        if let client = source.clients.first(where: { selection.recipient == .client($0.id) }) {
            field(String(localized: "Client", locale: locale), client.name)
        }
        field(String(localized: "Visit date", locale: locale), date(source.startedAt))
        field(String(localized: "Location", locale: locale), source.location)
        for horse in horses {
            append(horse.name, .heading)
            if horse.wasServiced {
                let work = horse.services.isEmpty
                    ? String(localized: "No services recorded", locale: locale)
                    : horse.services.formatted(.list(type: .and).locale(locale))
                field(String(localized: "Work performed", locale: locale), work)
            } else { append(String(localized: "Not Serviced", locale: locale)) }
            if selection.noteIDs.contains(horse.id) {
                append(String(localized: "Notes", locale: locale), .caption)
                paragraphs.append(.init(text: noteText(for: horse), style: .body,
                                        noteFormatting: horse.workNoteFormatting))
            }
            if selection.includesNextAppointment {
                append(String(localized: "Next Appointment", locale: locale), .caption)
                if let next = horse.nextAppointment {
                    append(date(next.startDate, timeZoneIdentifier: next.timeZoneIdentifier))
                    field(String(localized: "Location", locale: locale), next.location, style: .body)
                }
                else { append(String(localized: "No upcoming appointment", locale: locale)) }
            }
            let selectedPhotos = horse.photographs.filter { selection.photographIDs.contains($0.id) }
            if !selectedPhotos.isEmpty { append(String(localized: "Photos", locale: locale), .caption) }
            for photo in selectedPhotos {
                let number = photographs.count + 1
                let title = String(localized: "Photo \(number)", locale: locale)
                append("\(title) · \(horse.name)\n\(date(photo.createdAt))", .body)
                photographs.append(.init(id: photo.id, caption: "\(horse.name) · \(title)\n\(date(photo.createdAt))"))
            }
        }
        if let billing {
            append(String(localized: "Billing", locale: locale), .heading)
            field(String(localized: "Invoice Number", locale: locale), billing.invoiceNumber)
            switch billing.payment {
            case .paid:
                field(String(localized: "Payment Status", locale: locale), String(localized: "Paid", locale: locale))
            case .due:
                guard let amount = billing.formattedAmountDue(locale: locale) else { throw VisitSummaryError.invalidSelection }
                let label = billing.coversMultipleVisits
                    ? String(localized: "Invoice Balance", locale: locale)
                    : String(localized: "Amount Due", locale: locale)
                field(label, amount)
            }
            field(String(localized: "As of", locale: locale), reviewedAt.formatted(
                Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            ))
            if billing.coversMultipleVisits {
                append(String(localized: "This invoice also covers other visits.", locale: locale))
            }
        }
        let author = source.businessName.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let business = author ?? String(localized: "Visit Summary", locale: locale)
        let location = source.location.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let shareTitle = String(localized: "\(business) — \(location)", locale: locale)
        let fileDate = source.startedAt.formatted(
            Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day().dateSeparator(.dash)
        )
        let metadata = VisitSummaryPDFMetadata(title: shareTitle, filename: "\(shareTitle) — \(fileDate)", author: author)
        return VisitSummaryPDFContent(paragraphs: paragraphs, photographs: photographs, locale: locale, metadata: metadata)
    }
}

nonisolated struct VisitSummaryPDFRenderer: Sendable {
    static let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let ink = UIColor(white: 0.14, alpha: 1)
    private static let accent = UIColor(red: 0.48, green: 0.23, blue: 0.07, alpha: 1)
    private static let rule = UIColor(red: 0.88, green: 0.82, blue: 0.75, alpha: 1)
    private static let textBounds = CGRect(x: 48, y: 60, width: 516, height: 682)

    func render(_ content: VisitSummaryPDFContent, fileStore: PhotographFileStore) throws -> Data {
        let text = NSMutableAttributedString()
        var sectionHeadings: Set<Int> = []
        var keepWithNext: [Range<Int>] = []
        var groupStart: Int?
        for (index, paragraph) in content.paragraphs.enumerated() {
            let font: UIFont
            let color: UIColor
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            style.lineBreakMode = .byWordWrapping
            switch paragraph.style {
            case .title:
                font = .systemFont(ofSize: 28, weight: .bold)
                color = Self.ink
                style.alignment = .center
                style.paragraphSpacing = 24
            case .heading:
                font = .systemFont(ofSize: 19, weight: .bold)
                color = Self.ink
                style.paragraphSpacingBefore = 21
                style.paragraphSpacing = 8
                sectionHeadings.insert(text.length)
            case .metadata:
                font = .systemFont(ofSize: 12)
                color = Self.ink
                style.paragraphSpacing = 5
            case .body:
                font = .systemFont(ofSize: 13)
                color = Self.ink
                style.paragraphSpacing = 4
            case .caption:
                font = .systemFont(ofSize: 11, weight: .bold)
                color = Self.accent
                style.paragraphSpacingBefore = index > 0 && content.paragraphs[index - 1].style == .heading ? 0 : 7
                style.paragraphSpacing = 3
            }
            let start = text.length
            if paragraph.style == .heading || paragraph.style == .caption {
                if groupStart == nil { groupStart = start }
            } else if let first = groupStart {
                keepWithNext.append(first..<(start + 1))
                groupStart = nil
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .paragraphStyle: style, .foregroundColor: color
            ]
            let styled = NSMutableAttributedString(string: paragraph.text, attributes: attributes)
            if let label = paragraph.label {
                let range = (paragraph.text as NSString).range(of: label)
                if range.location != NSNotFound {
                    styled.addAttribute(.font, value: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold), range: range)
                }
            }
            WorkNoteFormatting.apply(paragraph.noteFormatting, for: paragraph.text, to: styled, font: font)
            styled.append(NSAttributedString(string: "\n", attributes: attributes))
            text.append(styled)
        }
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let format = UIGraphicsPDFRendererFormat()
        var documentInfo = [kCGPDFContextTitle as String: content.title]
        if let author = content.metadata?.author { documentInfo[kCGPDFContextAuthor as String] = author }
        format.documentInfo = documentInfo
        var failure: Error?
        let data = UIGraphicsPDFRenderer(bounds: Self.pageBounds, format: format).pdfData { context in
            var page = 0
            func beginPage() {
                context.beginPage()
                page += 1
                UIColor.white.setFill()
                UIRectFill(Self.pageBounds)
                let label = String(localized: "Page \(page)", locale: content.locale)
                (label as NSString).draw(at: CGPoint(x: 40, y: 756), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.darkGray
                ])
            }
            do {
                var offset = 0
                while offset < text.length {
                    try Task.checkCancellation()
                    let path = CGPath(rect: Self.textBounds, transform: nil)
                    var frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), path, nil)
                    let end = offset + CTFrameGetVisibleStringRange(frame).length
                    if let split = keepWithNext.last(where: { offset < $0.lowerBound && $0.lowerBound < end && end < $0.upperBound }) {
                        frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: split.lowerBound - offset), path, nil)
                    }
                    let visible = CTFrameGetVisibleStringRange(frame)
                    guard visible.length > 0 else { throw VisitSummaryError.renderingFailed }
                    beginPage()
                    let cg = context.cgContext
                    cg.saveGState()
                    cg.textMatrix = .identity
                    cg.translateBy(x: 0, y: Self.pageBounds.height)
                    cg.scaleBy(x: 1, y: -1)
                    drawSectionDividers(in: frame, headings: sectionHeadings, context: cg)
                    CTFrameDraw(frame, cg)
                    cg.restoreGState()
                    offset += visible.length
                }
                for photo in content.photographs {
                    try Task.checkCancellation()
                    try autoreleasepool {
                        let isAvailable: Bool
                        do { isAvailable = try fileStore.canonicalFileIsAvailable(for: photo.id) }
                        catch { throw VisitSummaryError.photographUnavailable }
                        guard isAvailable,
                              let source = CGImageSourceCreateWithURL(fileStore.canonicalURL(for: photo.id) as CFURL,
                                  [kCGImageSourceShouldCache: false] as CFDictionary),
                              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: 1600,
                                  kCGImageSourceShouldCacheImmediately: true
                              ] as CFDictionary), image.width > 0, image.height > 0 else {
                            throw VisitSummaryError.photographUnavailable
                        }
                        let caption = NSAttributedString(string: photo.caption, attributes: [
                            .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                            .foregroundColor: UIColor.black
                        ])
                        let captionFramesetter = CTFramesetterCreateWithAttributedString(caption)
                        var captionOffset = 0
                        while captionOffset < caption.length {
                            try Task.checkCancellation()
                            let remaining = CFRange(location: captionOffset, length: caption.length - captionOffset)
                            let measured = CTFramesetterSuggestFrameSizeWithConstraints(captionFramesetter, remaining,
                                nil, CGSize(width: 532, height: CGFloat.greatestFiniteMagnitude), nil)
                            let height = min(484, max(32, ceil(measured.height) + 4))
                            let frame = CTFramesetterCreateFrame(captionFramesetter, remaining,
                                CGPath(rect: CGRect(x: 40, y: 792 - 40 - height, width: 532, height: height), transform: nil), nil)
                            let visible = CTFrameGetVisibleStringRange(frame)
                            guard visible.length > 0 else { throw VisitSummaryError.renderingFailed }
                            beginPage()
                            let cg = context.cgContext
                            cg.saveGState()
                            cg.textMatrix = .identity
                            cg.translateBy(x: 0, y: 792)
                            cg.scaleBy(x: 1, y: -1)
                            CTFrameDraw(frame, cg)
                            cg.restoreGState()
                            captionOffset += visible.length
                            if captionOffset == caption.length {
                                let top = 40 + height + 16
                                let availableHeight = 740 - top
                                let scale = min(532 / CGFloat(image.width), availableHeight / CGFloat(image.height))
                                let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                                // Decode pixels only; original EXIF/GPS never enter the PDF.
                                UIImage(cgImage: image).draw(in: CGRect(x: (612 - size.width) / 2,
                                    y: top + (availableHeight - size.height) / 2, width: size.width, height: size.height))
                            }
                        }
                    }
                }
            } catch { failure = error }
        }
        if let failure { throw failure }
        try Task.checkCancellation()
        return data
    }

    private func drawSectionDividers(in frame: CTFrame, headings: Set<Int>, context: CGContext) {
        let lines = CTFrameGetLines(frame) as NSArray
        var origins = Array(repeating: CGPoint.zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        context.setStrokeColor(Self.rule.cgColor)
        context.setLineWidth(0.8)
        for (index, line) in (lines as? [CTLine] ?? []).enumerated()
        where headings.contains(CTLineGetStringRange(line).location) {
            var ascent: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, nil, nil)
            let y = min(Self.textBounds.maxY + 5, Self.textBounds.minY + origins[index].y + ascent + 6)
            context.move(to: CGPoint(x: Self.textBounds.minX, y: y))
            context.addLine(to: CGPoint(x: Self.textBounds.maxX, y: y))
        }
        context.strokePath()
    }
}
