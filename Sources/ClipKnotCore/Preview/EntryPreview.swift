import Foundation

/// What a list row or the detail draws for an entry besides its text.
public enum EntryPreview: Sendable, Equatable {
    case none
    /// A colour swatch with its hex value.
    case color(ColorSwatch)
    /// A thumbnail of the stored image; it is loaded after the row appears.
    case image

    /// The preview of an entry of `kind` with this `text`. A "Farbe" entry whose text cannot be
    /// read as a colour has no preview.
    public init(kind: String, text: String) {
        switch ContentKind(rawValue: kind) {
        case .color:
            self = ColorSwatch(parsing: text).map(EntryPreview.color) ?? .none
        case .image:
            self = .image
        default:
            self = .none
        }
    }

    /// The hex value of a colour preview, shown in the subtitle.
    public var colorHex: String? {
        guard case .color(let swatch) = self else { return nil }
        return swatch.hex
    }
}
