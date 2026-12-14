import CoreText
import Foundation
import ImageIO
import UIKit

nonisolated struct VisitSummaryPDFContent: Sendable {
    enum Style: Equatable, Sendable { case title, heading, body, caption }
    struct Paragraph: Sendable {
        let text: String
        let style: Style
    }
    struct PhotoPage: Sendable {
        let id: UUID
        let caption: String
    }
    let paragraphs: [Paragraph]
    let photographs: [PhotoPage]
    let locale: Locale
}

extension VisitSummaryRequest {
    nonisolated func content(calendar: Calendar, locale: Locale) throws -> VisitSummaryPDFContent {
        let horses = try selectedHorses()
        var paragraphs: [VisitSummaryPDFContent.Paragraph] = []
        var photographs: [VisitSummaryPDFContent.PhotoPage] = []
        func append(_ text: String, _ style: VisitSummaryPDFContent.Style = .body) {
            paragraphs.append(.init(text: text, style: style))
        }
        func date(_ value: Date, timeZoneIdentifier: String? = nil) -> String {
            value.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale,
                calendar: calendar, timeZone: timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? calendar.timeZone).timeZone(.specificName(.short)))
        }
        append(String(localized: "Visit Summary", locale: locale), .title)
        if let name = source.businessName { append(name, .heading) }
        if let client = source.clients.first(where: { selection.recipient == .client($0.id) }) {
            append(String(localized: "For: \(client.name)", locale: locale))
        }
        append(String(localized: "Visit: \(date(source.startedAt))", locale: locale))
        append(source.location)
        for horse in horses {
            append(horse.name, .heading)
            if horse.wasServiced {
                if horse.services.isEmpty { append(String(localized: "No services recorded", locale: locale)) }
                else { for service in horse.services { append("• \(service)") } }
            } else { append(String(localized: "Not Serviced", locale: locale)) }
            if selection.noteIDs.contains(horse.id) {
                append(String(localized: "Notes", locale: locale), .caption)
                append(noteText(for: horse))
            }
            if selection.includesNextAppointment {
                append(String(localized: "Next Appointment", locale: locale), .caption)
                if let next = horse.nextAppointment { append("\(date(next.startDate, timeZoneIdentifier: next.timeZoneIdentifier))\n\(next.location)") }
                else { append(String(localized: "No upcoming appointment", locale: locale)) }
            }
            for photo in horse.photographs where selection.photographIDs.contains(photo.id) {
                let number = photographs.count + 1
                let title = String(localized: "Photo \(number)", locale: locale)
                append("\(title) · \(horse.name)\n\(date(photo.createdAt))", .caption)
                photographs.append(.init(id: photo.id, caption: "\(horse.name) · \(title)\n\(date(photo.createdAt))"))
            }
        }
        return VisitSummaryPDFContent(paragraphs: paragraphs, photographs: photographs, locale: locale)
    }
}

nonisolated struct VisitSummaryPDFRenderer: Sendable {
    static let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)

    func render(_ content: VisitSummaryPDFContent, fileStore: PhotographFileStore) throws -> Data {
        let text = NSMutableAttributedString()
        for paragraph in content.paragraphs {
            let font: UIFont
            switch paragraph.style {
            case .title: font = .systemFont(ofSize: 25, weight: .bold)
            case .heading: font = .systemFont(ofSize: 18, weight: .semibold)
            case .body: font = .systemFont(ofSize: 13)
            case .caption: font = .systemFont(ofSize: 12, weight: .semibold)
            }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            style.paragraphSpacing = paragraph.style == .heading ? 12 : 8
            style.lineBreakMode = .byWordWrapping
            text.append(NSAttributedString(string: paragraph.text + "\n", attributes: [
                .font: font, .paragraphStyle: style, .foregroundColor: UIColor(white: 0.12, alpha: 1)
            ]))
        }
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: String(localized: "Visit Summary", locale: content.locale)]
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
                    let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0),
                        CGPath(rect: CGRect(x: 40, y: 60, width: 532, height: 692), transform: nil), nil)
                    let visible = CTFrameGetVisibleStringRange(frame)
                    guard visible.length > 0 else { throw VisitSummaryError.renderingFailed }
                    beginPage()
                    let cg = context.cgContext
                    cg.saveGState()
                    cg.textMatrix = .identity
                    cg.translateBy(x: 0, y: Self.pageBounds.height)
                    cg.scaleBy(x: 1, y: -1)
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
}
