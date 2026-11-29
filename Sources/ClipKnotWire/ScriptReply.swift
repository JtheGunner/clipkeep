import Foundation

/// A history entry as exposed to scripts.
public struct ScriptEntry: Codable, Equatable, Sendable {
    public let id: Int64
    public let kind: String
    public let copiedAt: Date
    public let preview: String

    public init(id: Int64, kind: String, copiedAt: Date, preview: String) {
        self.id = id
        self.kind = kind
        self.copiedAt = copiedAt
        self.preview = preview
    }
}

/// Why a request failed. Messages are fixed texts and never contain user content.
public enum ScriptErrorCode: String, Codable, Sendable {
    case interfaceOff
    case notFound
    case secret
    case invalidArgument
    case tooLarge

    public var message: String {
        switch self {
        case .interfaceOff: "The scriptable interface is turned off in ClipKnot."
        case .notFound: "No matching entry was found."
        case .secret: "The entry is marked as secret and cannot be read by scripts."
        case .invalidArgument: "The request contains an invalid argument."
        case .tooLarge: "The text is larger than the allowed maximum."
        }
    }
}

/// The app's answer to a `ScriptRequest`.
public enum ScriptReply: Codable, Equatable, Sendable {
    case entries([ScriptEntry])
    case text(String)
    case added(id: Int64, isDuplicate: Bool)
    case notStored(reason: String)
    case copied
    case filters([String])
    case failure(ScriptErrorCode)
}
