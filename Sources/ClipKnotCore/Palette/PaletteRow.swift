import Foundation

/// One line of the search palette: what to show for an entry.
public struct PaletteRow: Sendable, Equatable {
    public let contentID: Int64
    /// The text to copy.
    public let text: String
    public let title: String
    public let subtitle: String
    /// The German name of the entry's type, for tooltips and accessibility.
    public let typeName: String
    /// The SF Symbol that stands for the entry's type.
    public let symbolName: String
    /// Whether the palette suggests this entry for the next paste.
    public let isSuggested: Bool
    /// Pinned entries say so in the subtitle.
    public let isPinned: Bool
    /// The colour swatch or image thumbnail drawn in place of the type icon.
    public let preview: EntryPreview

    public static let maximumTitleLength = 120

    /// Whether the entry is a captured image: its `text` is only a label, the bytes live in the
    /// content store.
    public var isImage: Bool { typeName == Self.typeName(ContentKind.image.rawValue) }

    /// The entry a pasteboard shortcut names: the subtitle shows the shortcut and the pasteboard.
    public init(entry: PasteboardEntry, pasteboardName: String) {
        contentID = entry.contentID
        typeName = Self.typeName(entry.kind)
        symbolName = ClipboardRow.symbolName(for: entry.kind)
        text = entry.text
        title = Self.title(of: entry.text)
        isPinned = false
        isSuggested = false
        preview = EntryPreview(kind: entry.kind, text: entry.text)
        subtitle = ["Kürzel \(entry.shortcut ?? "")", pasteboardName, typeName]
            .joined(separator: " · ")
    }

    public init(hit: SearchHit, now: Date = Date(), calendar: Calendar = .current) {
        contentID = hit.contentID
        typeName = Self.typeName(hit.kind)
        symbolName = ClipboardRow.symbolName(for: hit.kind)
        isSuggested = false
        text = hit.text
        title = Self.title(of: hit.text)
        isPinned = hit.isPinned
        preview = EntryPreview(kind: hit.kind, text: hit.text)
        var parts: [String] = []
        if hit.isPinned { parts.append("angeheftet") }
        if let app = hit.lastAppName { parts.append(app) }
        parts.append(Self.age(of: hit.lastCopiedAt, now: now, calendar: calendar))
        parts.append(Self.typeName(hit.kind))
        if let hex = preview.colorHex { parts.append(hex) }
        if hit.hasImageText { parts.append("Text aus Bild") }
        if hit.occurrenceCount > 1 { parts.append("\(hit.occurrenceCount)×") }
        subtitle = parts.joined(separator: " · ")
    }

    /// A row of the paste queue: `contentID` is the position (0 pastes next).
    public init(queuedText: String, position: Int) {
        contentID = Int64(position)
        typeName = "Warteschlange"
        symbolName = ClipboardRow.symbolName(for: ContentKind.text.rawValue)
        text = queuedText
        title = Self.title(of: queuedText)
        isPinned = false
        isSuggested = false
        preview = .none
        subtitle = position == 0 ? "Nr. 1 · als Nächstes" : "Nr. \(position + 1)"
    }

    /// A snippet row: `contentID` is the snippet id, the subtitle reads
    /// `age · language · count× · N Varianten` (the variants only when several texts merged).
    public init(snippet: Snippet, now: Date = Date(), calendar: Calendar = .current) {
        contentID = snippet.id
        typeName = snippet.language.displayName
        let kind: ContentKind =
            switch snippet.language {
            case .shell, .powershell: .command
            case .plaintext: .text
            case .c, .cpp, .csharp, .css, .dockerfile, .go, .hcl, .html, .ini, .java,
                .javascript, .json, .kotlin, .markdown, .php, .python, .ruby, .rust, .scss, .sql,
                .swift, .toml, .typescript, .xml, .yaml:
                .code
            }
        symbolName = ClipboardRow.symbolName(for: kind.rawValue)
        isSuggested = false
        text = snippet.text
        title = Self.title(of: snippet.text)
        isPinned = false
        preview = .none
        var parts = [Self.age(of: snippet.lastCopiedAt, now: now, calendar: calendar), typeName]
        if snippet.copyCount > 1 { parts.append("\(snippet.copyCount)×") }
        if snippet.variantCount > 1 { parts.append("\(snippet.variantCount) Varianten") }
        subtitle = parts.joined(separator: " · ")
    }

    private init(copying row: PaletteRow, subtitle: String) {
        contentID = row.contentID
        text = row.text
        title = row.title
        self.subtitle = subtitle
        typeName = row.typeName
        symbolName = row.symbolName
        isPinned = row.isPinned
        preview = row.preview
        isSuggested = true
    }

    /// The same row marked as a suggestion: the subtitle starts with "Vorschlag" and the
    /// signals behind it, for example "Vorschlag: Folge, Ziel-App · gerade eben · Befehl".
    public func suggested(because reasons: [SuggestionReason]) -> PaletteRow {
        let labels = reasons.map(\.label).joined(separator: ", ")
        let prefix = labels.isEmpty ? "Vorschlag" : "Vorschlag: \(labels)"
        return PaletteRow(copying: self, subtitle: "\(prefix) · \(subtitle)")
    }

    /// A template row: `contentID` is the template id and `text` the unfilled body.
    public init(template: Template) {
        contentID = template.id
        typeName = "Template"
        symbolName = "doc.text"
        text = template.body
        title = template.name
        isPinned = false
        isSuggested = false
        preview = .none
        let count = template.fields.count
        subtitle =
            count == 0 ? "Template" : "Template · \(count) \(count == 1 ? "Feld" : "Felder")"
    }

    /// The first non-empty line, cut to fit one row.
    static func title(of text: String) -> String {
        let line =
            text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        guard line.count > maximumTitleLength else { return line }
        return String(line.prefix(maximumTitleLength - 1)) + "…"
    }

    static func age(of date: Date, now: Date, calendar: Calendar) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "gerade eben" }
        if seconds < 3_600 { return "vor \(Int(seconds / 60)) Min." }
        if calendar.isDate(date, inSameDayAs: now) { return "vor \(Int(seconds / 3_600)) Std." }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return "gestern"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_CH")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter.string(from: date)
    }

    static func typeName(_ kind: String) -> String {
        switch ContentKind(rawValue: kind) {
        case .text: "Text"
        case .url: "Link"
        case .email: "E-Mail"
        case .path: "Pfad"
        case .command: "Befehl"
        case .json: "JSON"
        case .stacktrace: "Stacktrace"
        case .code: "Code"
        case .number: "Zahl"
        case .color: "Farbe"
        case .phone: "Telefonnummer"
        case .secret: "Secret"
        case .image: "Bild"
        case nil: "Text"
        }
    }
}

/// Where the palette gets its rows from: the clipboard history or the snippet collection.
public protocol PaletteSource: Sendable {
    func rows(for query: String, now: Date) throws -> [PaletteRow]
}

/// The clipboard history search behind the palette. Without a query the entries are listed by their
/// latest copy only; for a query pinned entries come first. A query that is exactly a pasteboard
/// shortcut puts that entry on top, and `@Name` at the start limits the search to the pasteboard
/// with that name (`@Name docker` searches it for "docker").
public struct PaletteSearch: PaletteSource {
    public static let rowLimit = 20

    private let search: SearchService
    private let pasteboards: PasteboardStore
    private let pasteboardsEnabled: @Sendable () -> Bool

    /// - Parameter pasteboardsEnabled: asked on every search; while it says no, `@Name` and
    ///   pasteboard shortcuts are ordinary search text.
    public init(
        database: Database, pasteboardsEnabled: @escaping @Sendable () -> Bool = { true }
    ) {
        search = SearchService(database: database, reads: .search)
        pasteboards = PasteboardStore(database: database, reads: .search)
        self.pasteboardsEnabled = pasteboardsEnabled
    }

    /// Placeholders of parked secrets are left out: copying them would only paste their label.
    public func rows(for query: String, now: Date = Date()) throws -> [PaletteRow] {
        var text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var filter = Self.filter()
        filter.pinnedFirst = !text.isEmpty
        var shortcutRow: PaletteRow?
        if !pasteboardsEnabled() {
            // The Pasteboards module is off: nothing to scope to or to look up by shortcut.
        } else if let scoped = try pasteboards.pasteboardPrefix(in: text) {
            filter.pasteboardID = scoped.pasteboard.id
            text = scoped.rest
        } else if let entry = try pasteboards.entry(forShortcut: text),
            entry.kind != ContentKind.secret.rawValue,
            let board = try pasteboards.list().first(where: { $0.id == entry.pasteboardID })
        {
            shortcutRow = PaletteRow(entry: entry, pasteboardName: board.name)
        }
        let hits = try search.search(text, filter: filter)
        let rows = hits.map { PaletteRow(hit: $0, now: now) }
        guard let shortcutRow else { return rows }
        return [shortcutRow] + rows.filter { $0.contentID != shortcutRow.contentID }
    }

    /// The pinned entries, then the starred ones that are not pinned, each newest copy first. Each
    /// group has its own row limit, so many pinned entries never hide the starred ones.
    func pinnedAndStarredRows(now: Date) throws -> [PaletteRow] {
        let pinned = try search.search("", filter: Self.filter(isPinned: true))
        let starred = try search.search("", filter: Self.filter(isPinned: false, isStarred: true))
        return (pinned + starred).map { PaletteRow(hit: $0, now: now) }
    }

    private static func filter(isPinned: Bool? = nil, isStarred: Bool? = nil) -> SearchFilter {
        SearchFilter(
            excludedKind: ContentKind.secret.rawValue, isPinned: isPinned, isStarred: isStarred,
            limit: rowLimit)
    }
}
