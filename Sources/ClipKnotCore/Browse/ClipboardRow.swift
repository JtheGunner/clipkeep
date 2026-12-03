import Foundation

extension SearchFilter {
    /// A filter for the copies made on the calendar day of `date`.
    public static func copiedOn(_ date: Date, limit: Int, calendar: Calendar = .current)
        -> SearchFilter
    {
        var filter = SearchFilter(limit: limit)
        let start = calendar.startOfDay(for: date)
        filter.copiedAfter = start
        filter.copiedBefore = calendar.date(byAdding: .day, value: 1, to: start)
        return filter
    }
}

/// One line of an entry list, from a search hit.
public struct ClipboardRow: Sendable, Equatable {
    public let contentID: Int64
    public let title: String
    /// The stored text the title is cut from; for a secret that is its placeholder label.
    public let text: String
    /// The size column: the character count of a text, the hex value of a colour. Nil for an
    /// image, whose pixel size is known only once its thumbnail is made.
    public let sizeLabel: String?
    /// The repo, ticket or domain found in the content; set once the list has loaded them.
    public let entity: RowEntity?
    public let isPinned: Bool
    public let isStarred: Bool
    /// When the entry was last copied; the list groups its rows by the day of it.
    public let copiedAt: Date
    /// The raw content kind, as stored.
    public var kindName: String { kind }
    private let kind: String
    /// The colour swatch or image thumbnail drawn in place of the type icon.
    public let preview: EntryPreview
    /// True for the placeholder of a secret that was kept out of the history.
    public var isSecret: Bool { kind == ContentKind.secret.rawValue }
    /// The entry's type; an unknown kind reads as plain text.
    public var contentKind: ContentKind { ContentKind(rawValue: kind) ?? .text }
    /// The German name of the entry's type, for tooltips and accessibility.
    public var typeName: String { Self.typeName(for: kind) }

    /// The name of a content type, such as "Text" or "Bild".
    public static func typeName(for kind: String) -> String { PaletteRow.typeName(kind) }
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
            contentID: contentID, title: title, text: text, sizeLabel: sizeLabel, entity: entity,
            kind: kind,
            preview: preview, isPinned: isPinned, isStarred: isStarred, copiedAt: copiedAt)
    }

    /// The same row with the entity shown in its column.
    public func with(entity: RowEntity?) -> ClipboardRow {
        ClipboardRow(
            contentID: contentID, title: title, text: text, sizeLabel: sizeLabel, entity: entity,
            kind: kind,
            preview: preview, isPinned: isPinned, isStarred: isStarred, copiedAt: copiedAt)
    }

    private init(
        contentID: Int64, title: String, text: String, sizeLabel: String?, entity: RowEntity?,
        kind: String,
        preview: EntryPreview, isPinned: Bool, isStarred: Bool, copiedAt: Date
    ) {
        self.copiedAt = copiedAt
        self.contentID = contentID
        self.kind = kind
        self.preview = preview
        self.title = title
        self.text = text
        self.sizeLabel = sizeLabel
        self.entity = entity
        self.isPinned = isPinned
        self.isStarred = isStarred
    }

    /// The size of an entry as a list shows it: the hex value of a colour, the characters of a
    /// text, nothing for an image (its pixel size is only known once its thumbnail is made).
    public static func sizeLabel(text: String, kind: String, preview: EntryPreview) -> String? {
        if let hex = preview.colorHex { return hex }
        if kind == ContentKind.image.rawValue { return nil }
        return "\(text.count) Zeichen"
    }

    public init(hit: SearchHit) {
        self.init(
            contentID: hit.contentID, text: hit.text, kind: hit.kind,
            copiedAt: hit.lastCopiedAt, isPinned: hit.isPinned, isStarred: hit.isStarred)
    }

    private init(
        contentID: Int64, text: String, kind: String, copiedAt: Date,
        isPinned: Bool, isStarred: Bool
    ) {
        self.copiedAt = copiedAt
        self.contentID = contentID
        self.kind = kind
        preview = EntryPreview(kind: kind, text: text)
        self.text = text
        title = PaletteRow.title(of: String(text.prefix(PaletteRow.maximumTitleLength * 4)))
        entity = nil
        sizeLabel = Self.sizeLabel(text: text, kind: kind, preview: preview)
        self.isPinned = isPinned
        self.isStarred = isStarred
    }
}

/// The one entity a list row shows: the most specific repo, ticket or domain of its content, and
/// how many more it has.
public struct RowEntity: Sendable, Equatable {
    public let kind: String
    public let value: String
    public let othersCount: Int

    /// "Repo", "Domain" or "Ticket".
    public var kindName: String { ClipboardFormat.entityKindName(kind) }

    /// Tickets name a piece of work and repos a project, so both say more than a bare domain.
    private static let specificity = ["ticket", "repo", "domain"]

    public init?(entities: [EntityFilter]) {
        let ranked = entities.sorted {
            Self.rank($0.kind) != Self.rank($1.kind)
                ? Self.rank($0.kind) < Self.rank($1.kind) : $0.value < $1.value
        }
        guard let first = ranked.first else { return nil }
        kind = first.kind
        value = first.value
        othersCount = ranked.count - 1
    }

    private static func rank(_ kind: String) -> Int {
        specificity.firstIndex(of: kind) ?? specificity.count
    }
}
