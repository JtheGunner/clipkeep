import CryptoKit
import Foundation

public enum ContentHashing {
    /// SHA-256 of the exact text, as lowercase hex.
    public static func exactHash(_ text: String) -> String {
        hex(SHA256.hash(data: Data(text.utf8)))
    }

    /// SHA-256 of the text as the identity of a stored entry: line endings are unified to `\n` and
    /// the text is Unicode-composed (NFC), so the same text in another encoding is the same entry.
    /// Case and whitespace stay significant. Every lookup against `contents.hash` and
    /// `snippet_variants.hash` goes through this; the text itself is stored as it was copied.
    public static func canonicalHash(_ text: String) -> String {
        exactHash(canonicalForm(text))
    }

    static func canonicalForm(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .precomposedStringWithCanonicalMapping
    }

    /// SHA-256 of the image bytes with an `image:` prefix, so it never equals the hash of a text.
    public static func imageHash(_ data: Data) -> String {
        "image:" + hex(SHA256.hash(data: data))
    }

    /// The text of an image entry, for example `Bild PNG, 12 KB (3fa9c1d2)`.
    static func imageLabel(format: String, byteCount: Int, hash: String) -> String {
        let size = byteCount < 1_000 ? "\(byteCount) B" : "\(max(byteCount / 1_000, 1)) KB"
        let digest = hash.dropFirst("image:".count).prefix(8)
        return "Bild \(format), \(size) (\(digest))"
    }

    /// Hash that ignores case, Unicode composition, surrounding whitespace and runs of whitespace.
    public static func normalizedHash(_ text: String) -> String {
        exactHash(normalize(text))
    }

    static func normalize(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased().split(
            whereSeparator: \.isWhitespace
        ).joined(separator: " ")
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
