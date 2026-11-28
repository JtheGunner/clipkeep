import CryptoKit
import Foundation

public enum ContentHashing {
    /// SHA-256 of the exact text, as lowercase hex.
    public static func exactHash(_ text: String) -> String {
        hex(SHA256.hash(data: Data(text.utf8)))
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
