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

    /// The image for bytes that start with a PNG or TIFF signature, or nil for anything else.
    /// Stored images carry no format of their own, so it is read back from the bytes.
    public init?(detecting data: Data) {
        let bytes = [UInt8](data.prefix(8))
        if bytes == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] {
            self.init(data: data, format: .png)
        } else if bytes.starts(with: [0x49, 0x49, 0x2A, 0x00])
            || bytes.starts(with: [0x4D, 0x4D, 0x00, 0x2A])
        {
            self.init(data: data, format: .tiff)
        } else {
            return nil
        }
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
    /// The rich flavours (RTF, HTML) of the text, by type; empty when there are none. Read only
    /// next to text, within the size limits of `RichFlavour`.
    public let flavours: [String: Data]

    /// Pasteboard type identifier of an NSColor.
    public static let colorType = "com.apple.cocoa.pasteboard.color"

    public init(
        changeCount: Int, types: Set<String> = [], text: String? = nil, urls: [String] = [],
        filePaths: [String] = [], colorHex: String? = nil, image: PasteboardImage? = nil,
        flavours: [String: Data] = [:]
    ) {
        self.flavours = flavours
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
