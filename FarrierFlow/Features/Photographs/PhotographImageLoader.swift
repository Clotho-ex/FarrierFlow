import Foundation
import ImageIO
import UIKit

nonisolated struct PhotographImageLoader: Sendable {
    func load(url: URL, maximumPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard maximumPixelSize > 0,
                  let values = try? url.resourceValues(
                    forKeys: [.isRegularFileKey, .isSymbolicLinkKey]
                  ),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true,
                  let source = CGImageSourceCreateWithURL(
                    url as CFURL,
                    [kCGImageSourceShouldCache: false] as CFDictionary
                  )
            else {
                return nil
            }
            return downsample(source, maximumPixelSize: maximumPixelSize)
        }.value
    }

    func load(data: Data, maximumPixelSize: Int) async -> UIImage? {
        guard maximumPixelSize > 0, !Task.isCancelled else { return nil }
        let decode = Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard !Task.isCancelled,
                  let source = CGImageSourceCreateWithData(
                    data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
                  ) else { return nil }
            let image = downsample(source, maximumPixelSize: maximumPixelSize)
            return Task.isCancelled ? nil : image
        }
        return await withTaskCancellationHandler {
            await decode.value
        } onCancel: {
            decode.cancel()
        }
    }

    private func downsample(_ source: CGImageSource, maximumPixelSize: Int) -> UIImage? {
        guard let image = CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
        ) else { return nil }
        return UIImage(cgImage: image)
    }
}
