import Foundation

/// The formatted representations of a copied text that ClipKnot keeps next to the plain text.
public enum RichFlavour {
    public static let rtf = "public.rtf"
    public static let html = "public.html"

    /// Pasteboard type identifiers that are stored. Everything else on the pasteboard is ignored.
    public static let supportedTypes: Set<String> = [rtf, html]

    /// A flavour over this many bytes is not stored; the plain text still is.
    public static let maximumBytes = 1_000_000

    /// Flavours are not read for a text longer than this many UTF-8 bytes: formatted output is
    /// many times the size of its text, and reading it costs the source app time and memory.
    public static let maximumTextBytes = 200_000

    /// An RTF source nested deeper than this is dropped.
    public static let maximumRTFDepth = 256
}
