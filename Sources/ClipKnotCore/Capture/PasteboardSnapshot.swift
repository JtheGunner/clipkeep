import Foundation

/// The encoded bytes of a copied image.
public struct PasteboardImage: Sendable, Equatable {
    public enum Format: String, Sendable, Equatable {
        case png = "PNG"
        case tiff = "TIFF"
    }

    public let data: Data
    public let format: Format

    public init(data: Data, format: Format) {
        self.data = data
        self.format = format
    }
}

/// What was on the pasteboard at one `changeCount`, reduced to what the capture pipeline needs.
public struct PasteboardSnapshot: Sendable, Equatable {
    public let changeCount: Int
    /// Raw pasteboard type identifiers, such as `public.utf8-plain-text`.
    public let types: Set<String>
    public let text: String?
    /// Absolute URL strings of `public.url` items.
    public let urls: [String]
    /// File system paths of `public.file-url` items.
    public let filePaths: [String]
    /// A color on the pasteboard (an NSColor) as a `#RRGGBB` or `#RRGGBBAA` string.
    public let colorHex: String?
    /// An image on the pasteboard, read only when it carries no text, URL or file.
    public let image: PasteboardImage?

    /// Pasteboard type identifier of an NSColor.
    public static let colorType = "com.apple.cocoa.pasteboard.color"

    public init(
        changeCount: Int, types: Set<String> = [], text: String? = nil, urls: [String] = [],
        filePaths: [String] = [], colorHex: String? = nil, image: PasteboardImage? = nil
    ) {
        self.image = image
        self.colorHex = colorHex
        self.changeCount = changeCount
        self.types = types
        self.text = text
        self.urls = urls
        self.filePaths = filePaths
    }
}

/// Source of pasteboard snapshots.
public protocol PasteboardReading: Sendable {
    var changeCount: Int { get }
    /// A consistent view of the pasteboard, or nil when it changed while it was read; the next
    /// poll then picks the new content up.
    func snapshot() -> PasteboardSnapshot?
}

/// The apps that were frontmost while a copy may have happened.
public protocol SourceAppProviding: Sendable {
    /// Apps frontmost between `start` and `end`, oldest first. The first one was frontmost at
    /// `start`. Never empty in practice; an empty result means the source is unknown.
    func sources(from start: Date, to end: Date) -> [CopyContext]
}
