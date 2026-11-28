public enum ContentKind: String, Sendable, Equatable, CaseIterable {
    case text
    case url
    case email
    case path
    case command
    case json
    case stacktrace
    case code
    case number
    case color
    case phone
    /// Placeholder for a secret that was parked in the Keychain.
    case secret
    /// A copied PNG or TIFF image; `text` holds a short label, the bytes live in `image_data`.
    case image
}
