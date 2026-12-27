import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

@MainActor
enum ClientInvitationQRCode {
    static func makeImage(for code: String) -> UIImage? {
        guard ClientInvitation.isValid(code),
              let appIcon = UIImage(named: "FarrierFlowInvitationAppIcon") else { return nil }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "H"
        guard let output = filter.outputImage,
              let symbol = CIContext(options: [.cacheIntermediates: false]).createCGImage(output, from: output.extent)
        else { return nil }

        let pixelsPerModule = 10
        let margin = 4 * pixelsPerModule
        let side = (symbol.width + 8) * pixelsPerModule
        let symbolBounds = CGRect(
            x: margin, y: margin, width: symbol.width * pixelsPerModule, height: symbol.height * pixelsPerModule
        )

        // Cover only a small, module-aligned area and leave the outer markers untouched.
        let badgeModules = 9
        let badgeOrigin = margin + (symbol.width - badgeModules) / 2 * pixelsPerModule
        let badgeSide = badgeModules * pixelsPerModule
        let badgeBounds = CGRect(x: badgeOrigin, y: badgeOrigin, width: badgeSide, height: badgeSide)
        let iconBounds = badgeBounds.insetBy(dx: CGFloat(pixelsPerModule), dy: CGFloat(pixelsPerModule))

        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        format.preferredRange = .standard
        let canvas = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(bounds: canvas, format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(canvas)
            renderer.cgContext.interpolationQuality = .none
            UIImage(cgImage: symbol).draw(in: symbolBounds)
            UIColor.white.setFill()
            renderer.fill(badgeBounds)
            renderer.cgContext.interpolationQuality = .high
            appIcon.draw(in: iconBounds)
        }
    }
}
