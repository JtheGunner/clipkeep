import Foundation

/// What the clipboard history window searches in: everything, or one day, session or topic.
public enum ClipboardScope: Sendable, Equatable {
    case all
    case day(Date)
    case session(Int64)
    case topic(Int64)

    public func filter(limit: Int, calendar: Calendar = .current) -> SearchFilter {
        var filter = SearchFilter(limit: limit)
        switch self {
        case .all: break
        case .day(let date):
            let start = calendar.startOfDay(for: date)
            filter.copiedAfter = start
            filter.copiedBefore = calendar.date(byAdding: .day, value: 1, to: start)
        case .session(let id): filter.sessionID = id
        case .topic(let id): filter.topicID = id
        }
        return filter
    }
}

/// One line of an entry list, from a session entry or a search hit.
public struct ClipboardRow: Sendable, Equatable {
    public let contentID: Int64
    public let title: String
    private let info: String
    public var subtitle: String {
        info + (isPinned ? " · angeheftet" : "") + (isStarred ? " · markiert" : "")
    }
    public let isPinned: Bool
    public let isStarred: Bool
    /// When the entry was last copied; the list groups its rows by the day of it.
    public let copiedAt: Date
    private let kind: String
    /// The colour swatch or image thumbnail drawn in place of the type icon.
    public let preview: EntryPreview
    /// True for the placeholder of a secret that was kept out of the history.
    public var isSecret: Bool { kind == ContentKind.secret.rawValue }
    /// The entry's type; an unknown kind reads as plain text.
    public var contentKind: ContentKind { ContentKind(rawValue: kind) ?? .text }
    /// The German name of the entry's type, for tooltips and accessibility.
    public var typeName: String { PaletteRow.typeName(kind) }
    /// The SF Symbol that stands for the entry's type.
    public var symbolName: String { Self.symbolName(for: kind) }

    /// The SF Symbol for a content kind; an unknown kind reads as plain text.
    public static func symbolName(for kind: String) -> String {
        switch ContentKind(rawValue: kind) {
        case .text, nil: "text.alignleft"
        case .url: "link"
        case .email: "envelope"
        case .path: "folder"
        case .command: "terminal"
        case .json: "curlybraces"
        case .stacktrace: "exclamationmark.triangle"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .number: "number"
        case .color: "paintpalette"
        case .phone: "phone"
        case .secret: "lock"
        case .image: "photo"
        }
    }

    /// The same row after a pin or star change.
    public func with(isPinned: Bool, isStarred: Bool) -> ClipboardRow {
        ClipboardRow(
            contentID: contentID, title: title, info: info, kind: kind, preview: preview,
            isPinned: isPinned, isStarred: isStarred, copiedAt: copiedAt)
    }

    private init(
        contentID: Int64, title: String, info: String, kind: String, preview: EntryPreview,
        isPinned: Bool, isStarred: Bool, copiedAt: Date
    ) {
        self.copiedAt = copiedAt
        self.contentID = contentID
        self.kind = kind
        self.preview = preview
        self.title = title
        self.info = info
        self.isPinned = isPinned
        self.isStarred = isStarred
    }

    public init(entry: SessionEntry, format: ClipboardFormat) {
        self.init(
            contentID: entry.contentID, text: entry.preview, kind: entry.kind,
            time: format.dateTime(entry.copiedAt), copiedAt: entry.copiedAt, app: entry.appName,
            isPinned: entry.isPinned, isStarred: entry.isStarred)
    }

    public init(hit: SearchHit, format: ClipboardFormat) {
        self.init(
            contentID: hit.contentID, text: hit.text, kind: hit.kind,
            time: format.dateTime(hit.lastCopiedAt), copiedAt: hit.lastCopiedAt,
            app: hit.lastAppName, isPinned: hit.isPinned, isStarred: hit.isStarred)
    }

    private init(
        contentID: Int64, text: String, kind: String, time: String, copiedAt: Date, app: String?,
        isPinned: Bool, isStarred: Bool
    ) {
        self.copiedAt = copiedAt
        self.contentID = contentID
        self.kind = kind
        preview = EntryPreview(kind: kind, text: text)
        title = PaletteRow.title(of: String(text.prefix(PaletteRow.maximumTitleLength * 4)))
        var parts = [time]
        if let app { parts.append(app) }
        parts.append(PaletteRow.typeName(kind))
        if let hex = preview.colorHex { parts.append(hex) }
        info = parts.joined(separator: " · ")
        self.isPinned = isPinned
        self.isStarred = isStarred
    }
}
