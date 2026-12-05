import Foundation

public struct Template: Sendable, Equatable, Identifiable {
    public let id: Int64
    public let name: String
    public let body: String
    public let createdAt: Date
    public let updatedAt: Date

    /// The fields the form has to ask for.
    public var fields: [TemplateField] { TemplateParser.fields(of: body) }
}

public enum TemplateError: Error, Equatable {
    case emptyName
    case nameTooLong
    case emptyBody
    case bodyTooLong
    case notFound
}

/// The global templates. They live in their own table, apart from the clipboard history and the
/// snippets, and never pass through the secret detector or the capture pipeline: a template such
/// as `password: {{password}}` is stored exactly as written and is not mistaken for a secret.
public struct TemplateStore: Sendable {
    public static let maximumNameLength = 200
    public static let maximumBodyLength = 100_000

    private static let columns = "id, name, body, created_at, updated_at"
    private let database: Database
    private let reads: ReadConnection

    /// `reads` is where `list` and `search` run.
    public init(database: Database, reads: ReadConnection = .writer) {
        self.database = database
        self.reads = reads
    }

    /// This store with `list` and `search` on the search connection.
    fileprivate var forTyping: TemplateStore { TemplateStore(database: database, reads: .search) }

    @discardableResult
    public func add(name: String, body: String, at date: Date = Date()) throws -> Template {
        let name = try Self.validName(name)
        try Self.validate(body)
        let id = try database.write { connection in
            try connection.execute(
                """
                INSERT INTO templates (name, body, search_text, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?)
                """,
                [
                    .text(name), .text(body), .text(Self.searchText(name: name, body: body)),
                    SQLValue(date), SQLValue(date),
                ])
            return connection.lastInsertRowID
        }
        guard let template = try get(id: id) else { throw TemplateError.notFound }
        return template
    }

    @discardableResult
    public func update(
        id: Int64, name: String, body: String, at date: Date = Date()
    ) throws -> Template {
        let name = try Self.validName(name)
        try Self.validate(body)
        let changed = try database.write { connection in
            try connection.execute(
                "UPDATE templates SET name = ?, body = ?, search_text = ?, updated_at = ? WHERE id = ?",
                [
                    .text(name), .text(body), .text(Self.searchText(name: name, body: body)),
                    SQLValue(date), .int(id),
                ])
            return connection.changedRowCount
        }
        guard changed > 0, let template = try get(id: id) else { throw TemplateError.notFound }
        return template
    }

    @discardableResult
    public func delete(id: Int64) throws -> Bool {
        try database.write { connection in
            try connection.execute("DELETE FROM templates WHERE id = ?", [.int(id)])
            return connection.changedRowCount > 0
        }
    }

    public func get(id: Int64) throws -> Template? {
        try database.read { connection in
            try connection.query(
                "SELECT \(Self.columns) FROM templates WHERE id = ?", [.int(id)], map: Self.map
            ).first
        }
    }

    /// Every template by name.
    public func list(limit: Int = 1_000) throws -> [Template] {
        try database.read(from: reads) { connection in
            try connection.query(
                "SELECT \(Self.columns) FROM templates ORDER BY name COLLATE NOCASE, id LIMIT ?",
                [.int(Int64(limit))], map: Self.map)
        }
    }

    /// Templates whose name or body contains `query`, ignoring case. Name matches come first.
    public func search(_ query: String, limit: Int = 20) throws -> [Template] {
        let folded = SearchText.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !folded.isEmpty else { return try list(limit: limit) }
        return try database.read(from: reads) { connection in
            try connection.query(
                """
                SELECT \(Self.columns) FROM templates WHERE instr(search_text, ?) > 0
                ORDER BY instr(lower(name), ?) = 0, name COLLATE NOCASE, id LIMIT ?
                """,
                [.text(folded), .text(folded), .int(Int64(limit))], map: Self.map)
        }
    }

    private static func validName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TemplateError.emptyName }
        guard trimmed.count <= maximumNameLength else { throw TemplateError.nameTooLong }
        return trimmed
    }

    private static func validate(_ body: String) throws {
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TemplateError.emptyBody
        }
        guard body.count <= maximumBodyLength else { throw TemplateError.bodyTooLong }
    }

    private static func searchText(name: String, body: String) -> String {
        SearchText.fold(name + "\n" + body)
    }

    private static func map(_ row: Row) -> Template {
        Template(
            id: row.int(0), name: row.text(1), body: row.text(2),
            createdAt: Date(timeIntervalSince1970: row.double(3)),
            updatedAt: Date(timeIntervalSince1970: row.double(4)))
    }
}

/// The template search behind the palette's template mode.
public struct TemplatePaletteSearch: PaletteSource {
    private let store: TemplateStore

    public init(store: TemplateStore) {
        self.store = store.forTyping
    }

    /// An empty query lists the templates by name.
    public func rows(for query: String, now: Date = Date()) throws -> [PaletteRow] {
        try store.search(query, limit: PaletteSearch.rowLimit).map { PaletteRow(template: $0) }
    }
}
