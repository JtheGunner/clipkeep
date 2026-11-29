import CoreGraphics
import Foundation
import ImageIO

/// The size of an image in pixels.
public struct PixelSize: Sendable, Equatable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// For example "1920 × 1080 px".
    public var label: String { "\(width) × \(height) px" }
}

/// A scaled-down image with the pixel size of the original.
public struct Thumbnail: @unchecked Sendable {
    public let image: CGImage
    public let originalSize: PixelSize
}

/// Reads sizes and scaled-down copies of encoded images with ImageIO, which decodes only what the
/// thumbnail needs instead of the full bitmap.
public enum ImageThumbnailer {
    /// The pixel size from the image header, or nil when the bytes are not an image.
    public static func pixelSize(of data: Data) -> PixelSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { return nil }
        return PixelSize(width: width, height: height)
    }

    /// The image scaled so its longer side is at most `maxPixel` (never enlarged), or nil when
    /// the bytes are not an image.
    public static func thumbnail(of data: Data, maxPixel: Int) -> Thumbnail? {
        guard maxPixel > 0, let size = pixelSize(of: data),
            let source = CGImageSourceCreateWithData(data as CFData, sourceOptions)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixel, max(size.width, size.height)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return Thumbnail(image: image, originalSize: size)
    }

    private static var sourceOptions: CFDictionary {
        [kCGImageSourceShouldCache: false] as CFDictionary
    }
}
