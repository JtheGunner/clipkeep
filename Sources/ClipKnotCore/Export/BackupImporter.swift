import AppKit
import Foundation

public enum BackupImportError: Error, Equatable {
    /// The file is not a ClipKnot backup (also: a JSON export, which is not importable).
    case notABackup
    /// The backup comes from a newer version of ClipKnot.
    case newerVersion(Int)
    case tooLarge
}

/// What an import of a backup did.
public struct BackupImportReport: Sendable, Equatable {
    public var clipboardEntries = 0
    public var snippets = 0
    public var notes = 0
    public var pasteboards = 0
    public var templates = 0
    /// Entries in the file that were already stored, or that hold a secret and were skipped.
    public var skipped = 0

    public init() {}

    public var total: Int { clipboardEntries + snippets + notes + pasteboards + templates }
}

/// Reads a backup written by `DataExporter` and merges it into the database. Nothing is
/// overwritten and importing the same file twice adds nothing: clipboard copies are matched by
/// text and time, snippets by their variant texts, notes by creation time and text, pasteboards
/// by name and templates by name and text. A text the detector flags is skipped, whatever the
/// file says, so an edited file cannot bring a secret in as plain text.
public struct BackupImporter: Sendable {
    public static let maximumFileBytes = 1_000_000_000

    private let database: Database
    private let detector: SecretDetector
    private let isException: @Sendable (String) -> Bool

    /// - Parameter isException: whether the user declared a text "not a secret"; such a text is
    ///   imported although the detector flags it.
    public init(
        database: Database, detector: SecretDetector = SecretDetector(),
        isException: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.database = database
        self.detector = detector
        self.isException = isException
    }

    private func isSecret(_ text: String) -> Bool {
        detector.containsSecret(in: text) && !isException(text)
    }

    /// Reads and decodes a backup file.
    public static func read(_ url: URL) throws -> ExportDocument {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumFileBytes + 1) ?? Data()
        guard data.count <= maximumFileBytes else { throw BackupImportError.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let document = try? decoder.decode(ExportDocument.self, from: data),
            document.format == ExportDocument.formatName
        else { throw BackupImportError.notABackup }
        guard document.version <= ExportDocument.currentVersion else {
            throw BackupImportError.newerVersion(document.version)
        }
        return document
    }

    public func run(_ document: ExportDocument) throws -> BackupImportReport {
        var report = BackupImportReport()
        try importClipboard(document.clipboard, into: &report)
        try importSnippets(document.snippets, into: &report)
        try importNotes(document.notes, into: &report)
        try importTemplates(document.templates, into: &report)
        try importPasteboards(document.pasteboards, into: &report)
        return report
    }

    // MARK: - Clipboard

    private func importClipboard(
        _ entries: [ExportDocument.Entry], into report: inout BackupImportReport
    ) throws {
        let store = ContentStore(database: database, sessions: nil)
        var changed = false
        defer { if changed { _ = try? SessionService(database: database).rebuild() } }
        for entry in entries {
            let image = entry.imageData.flatMap { PasteboardImage(detecting: $0) }
            if image == nil, isSecret(entry.text) {
                report.skipped += 1
                continue
            }
            var added = false
            for copy in entry.copies where !(try isStored(hash: entry.hash, at: copy.copiedAt)) {
                let context = CopyContext(
                    appBundleID: copy.appBundleID, appName: copy.appName,
                    windowTitle: copy.windowTitle, url: copy.url)
                if let image {
                    try store.recordImage(image, copiedAt: copy.copiedAt, context: context)
                } else {
                    // A text entry whose image is missing (an export without images) is stored
                    // as the label text it carries; an image entry without bytes is skipped.
                    guard entry.kind != ContentKind.image.rawValue else { break }
                    try store.record(
                        text: entry.text, copiedAt: copy.copiedAt, context: context,
                        kind: ContentKind(rawValue: entry.kind))
                }
                added = true
            }
            if added {
                changed = true
                report.clipboardEntries += 1
                try restoreMarks(of: entry, image: image)
            } else {
                report.skipped += 1
            }
        }
    }

    private func isStored(hash: String, at date: Date) throws -> Bool {
        try database.read { connection in
            try !connection.query(
                """
                SELECT 1 FROM copy_events e JOIN contents c ON c.id = e.content_id
                WHERE c.hash = ? AND e.copied_at = ? LIMIT 1
                """, [.text(hash), SQLValue(date)]
            ) { _ in 1 }.isEmpty
        }
    }

    /// Pin and star of an entry that was newly stored; marks already set stay set.
    private func restoreMarks(of entry: ExportDocument.Entry, image: PasteboardImage?) throws {
        guard entry.pinned || entry.starred else { return }
        let hash =
            image.map { ContentHashing.imageHash($0.data) }
            ?? ContentHashing.canonicalHash(entry.text)
        try database.write { connection in
            try connection.execute(
                """
                UPDATE contents SET pinned = max(pinned, ?), starred = max(starred, ?)
                WHERE hash = ?
                """, [.int(entry.pinned ? 1 : 0), .int(entry.starred ? 1 : 0), .text(hash)])
        }
    }

    // MARK: - Snippets

    private func importSnippets(
        _ snippets: [ExportDocument.Snippet], into report: inout BackupImportReport
    ) throws {
        let store = SnippetStore(database: database)
        let creator = SnippetCreator(store: store, residualDetector: detector)
        // A backup made by an earlier version can carry the rest of a value behind its
        // placeholder.
        let anonymizer = SnippetAnonymizer(detector: detector)
        for snippet in snippets {
            guard let language = SnippetLanguage(rawValue: snippet.language) else {
                report.skipped += 1
                continue
            }
            var storedID: Int64?
            var added = false
            for variant in snippet.variants {
                let text = anonymizer.removingRemainders(from: variant.text)
                guard !isSecret(text) else { continue }
                let origin = SnippetOrigin(rawValue: variant.origin) ?? .manual
                let outcome = try store.add(
                    text: text, language: language, origin: origin,
                    appName: variant.appName, bumpingExisting: false, at: variant.createdAt)
                switch outcome {
                case .inserted(let id):
                    storedID = id
                    added = true
                case .bumped(let id), .unchanged(let id):
                    storedID = id
                    added = added || outcome != .unchanged(id)
                case .rejected:
                    break
                }
            }
            if let storedID, added, let comment = snippet.comment {
                _ = try creator.setComment(id: storedID, comment: comment)
            }
            // Like the comment, a topic is only applied to a snippet this import added to, and
            // never replaces one the user already chose.
            if let storedID, added, let topic = snippet.topic,
                try store.snippet(id: storedID)?.topicOverride == nil
            {
                _ = try creator.setTopic(id: storedID, topic: topic)
            }
            if added { report.snippets += 1 } else { report.skipped += 1 }
        }
    }

    // MARK: - Notes

    private func importNotes(
        _ notes: [ExportDocument.Note], into report: inout BackupImportReport
    ) throws {
        let store = NoteStore(database: database)
        let existing = try store.all().map { note in
            Self.key(
                createdAt: note.createdAt,
                text: NSAttributedString(rtf: note.rtf, documentAttributes: nil)?.string ?? "")
        }
        var known = Set(existing)
        for note in notes {
            guard known.insert(Self.key(createdAt: note.createdAt, text: note.text)).inserted
            else {
                report.skipped += 1
                continue
            }
            let rtf = note.rtf ?? Self.rtf(of: note.text)
            let created = try store.create(
                color: NoteColor(storedValue: Int64(note.color)), rtf: rtf,
                frame: NoteFrame(x: note.x, y: note.y, width: note.width, height: note.height),
                now: note.createdAt)
            // An import must not open dozens of sticky notes on the screen.
            try store.setOpen(id: created.id, false)
            report.notes += 1
        }
    }

    private static func key(createdAt: Date, text: String) -> String {
        "\(createdAt.timeIntervalSince1970)|\(text)"
    }

    private static func rtf(of text: String) -> Data {
        let attributed = NSAttributedString(string: text)
        return
            (try? attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]))
            ?? Data()
    }

    // MARK: - Templates

    private func importTemplates(
        _ templates: [ExportDocument.Template], into report: inout BackupImportReport
    ) throws {
        let store = TemplateStore(database: database)
        var known = Set(try store.list(limit: 100_000).map { "\($0.name)|\($0.body)" })
        for template in templates {
            guard known.insert("\(template.name)|\(template.body)").inserted else {
                report.skipped += 1
                continue
            }
            do {
                _ = try store.add(
                    name: template.name, body: template.body, at: template.createdAt)
                report.templates += 1
            } catch is TemplateError {
                report.skipped += 1
            }
        }
    }

    // MARK: - Pasteboards

    private func importPasteboards(
        _ boards: [ExportDocument.Pasteboard], into report: inout BackupImportReport
    ) throws {
        let store = PasteboardStore(database: database)
        for board in boards {
            let existing = try store.list().first {
                SearchText.fold($0.name) == SearchText.fold(board.name)
            }
            let target: NamedPasteboard
            if let existing {
                target = existing
            } else {
                do {
                    target = try store.create(name: board.name, now: board.createdAt)
                } catch is PasteboardError {
                    report.skipped += 1
                    continue
                }
                report.pasteboards += 1
            }
            for entry in board.entries {
                guard let contentID = try contentID(forHash: entry.hash) else { continue }
                try store.add(contentID: contentID, to: target.id, now: entry.addedAt)
                if let shortcut = entry.shortcut {
                    // A shortcut another entry holds stays with that entry.
                    try? store.setShortcut(shortcut, contentID: contentID, in: target.id)
                }
            }
        }
    }

    private func contentID(forHash hash: String) throws -> Int64? {
        try database.read { connection in
            try connection.query(
                "SELECT id FROM contents WHERE hash = ? AND deleted_at IS NULL", [.text(hash)]
            ) { $0.int(0) }.first
        }
    }
}
