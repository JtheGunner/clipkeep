import Foundation

/// Writes an export as CSV: one file per module in a folder, UTF-8 with a byte order mark so
/// spreadsheets read umlauts right. A cell that starts with a character a spreadsheet would run
/// as a formula gets a leading apostrophe.
enum CSVWriter {
    static func write(_ document: ExportDocument, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try file(
            "clipboard.csv", folder,
            header: ["copied_at", "kind", "text", "app", "window", "url"],
            rows: document.clipboard.flatMap { entry in
                entry.copies.map { copy in
                    [
                        iso(copy.copiedAt), entry.kind, entry.text, copy.appName ?? "",
                        copy.windowTitle ?? "", copy.url ?? "",
                    ]
                }
            })
        try file(
            "snippets.csv", folder,
            header: [
                "language", "topic", "comment", "variant", "copy_count", "created_at",
                "last_copied_at",
            ],
            rows: document.snippets.flatMap { snippet in
                snippet.variants.map { variant in
                    [
                        snippet.language, snippet.topic ?? "", snippet.comment ?? "", variant.text,
                        String(variant.copyCount), iso(variant.createdAt),
                        iso(variant.lastCopiedAt),
                    ]
                }
            })
        try file(
            "notes.csv", folder, header: ["created_at", "updated_at", "color", "text"],
            rows: document.notes.map {
                [iso($0.createdAt), iso($0.updatedAt), String($0.color), $0.text]
            })
        let textByHash = Dictionary(
            document.clipboard.map { ($0.hash, $0.text) }, uniquingKeysWith: { first, _ in first })
        try file(
            "pasteboards.csv", folder, header: ["pasteboard", "shortcut", "added_at", "text"],
            rows: document.pasteboards.flatMap { board in
                board.entries.map {
                    [board.name, $0.shortcut ?? "", iso($0.addedAt), textByHash[$0.hash] ?? ""]
                }
            })
        try file(
            "templates.csv", folder, header: ["name", "body", "created_at", "updated_at"],
            rows: document.templates.map {
                [$0.name, $0.body, iso($0.createdAt), iso($0.updatedAt)]
            })
    }

    private static func file(
        _ name: String, _ folder: URL, header: [String], rows: [[String]]
    ) throws {
        var text = line(header)
        for row in rows { text += line(row) }
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(text.utf8))
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    private static func line(_ cells: [String]) -> String {
        cells.map(escape).joined(separator: ",") + "\r\n"
    }

    static func escape(_ cell: String) -> String {
        var value = cell
        if let first = value.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) {
            value = "'" + value
        }
        // Scalars, not Characters: "\r\n" or a quote with a combining mark is one Character.
        guard value.unicodeScalars.contains(where: ",\"\n\r".unicodeScalars.contains)
        else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\""
    }

    private static func iso(_ date: Date) -> String {
        date.formatted(.iso8601)
    }
}
