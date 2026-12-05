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
/// file says, so an edited file cannot bring a secret in as plain text. Clipboard entries are
/// identified by the hash computed from their content, not by the one in the file, which older
/// backups made from the exact bytes. Snippet variants the import creates take their copy count
/// and last copy from the file.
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
        let storedHashes = try importClipboard(document.clipboard, into: &report)
        try importSnippets(document.snippets, into: &report)
        try importNotes(document.notes, into: &report)
        try importTemplates(document.templates, into: &report)
        try importPasteboards(document.pasteboards, storedHashes: storedHashes, into: &report)
        return report
    }

    // MARK: - Retention

    /// How many entries `run` with this document would add to what age-based cleanup with
    /// `olderThanDays` deletes at `now`. Only reads.
    public func expiringCount(
        of document: ExportDocument, olderThanDays days: Double, now: Date = Date()
    ) throws -> Int {
        var additions: [String: (newestCopy: Date, isMarked: Bool)] = [:]
        var storedHashes: [String: String] = [:]
        for entry in document.clipboard {
            guard let content = writableContent(of: entry) else { continue }
            let hash = content.hash(of: entry)
            storedHashes[entry.hash] = hash
            let newCopies = try entry.copies.filter {
                !(try isStored(hash: hash, at: $0.copiedAt))
            }
            guard let newest = newCopies.map(\.copiedAt).max() else { continue }
            let known = additions[hash]
            additions[hash] = (
                max(newest, known?.newestCopy ?? newest),
                entry.pinned || entry.starred || known?.isMarked == true
            )
        }
        let cutoff = RankingService.cutoff(olderThanDays: days, now: now)
        let ranking = RankingService(database: database)
        let boarded = try hashesJoiningPasteboards(
            document.pasteboards, storedHashes: storedHashes)
        return try additions.filter { hash, addition in
            guard !addition.isMarked, !boarded.contains(hash),
                addition.newestCopy.timeIntervalSince1970 < cutoff
            else { return false }
            guard let standing = try ranking.expiryStanding(ofHash: hash) else { return true }
            // A new copy shows a deleted entry again. A visible one stays recent or protected,
            // or was expired before the import already.
            return standing.isHidden && !standing.isProtected && standing.lastCopiedAt < cutoff
        }.count
    }

    /// The hashes of the entries in the pasteboards that `importPasteboards` can find or create.
    private func hashesJoiningPasteboards(
        _ boards: [ExportDocument.Pasteboard], storedHashes: [String: String]
    ) throws -> Set<String> {
        var names = Set(
            try PasteboardStore(database: database).list().map { SearchText.fold($0.name) })
        var hashes = Set<String>()
        for board in boards {
            if !names.contains(SearchText.fold(board.name)) {
                // An empty name, or one that is taken once trimmed, is rejected.
                guard let name = try? PasteboardStore.cleaned(board.name),
                    names.insert(SearchText.fold(name)).inserted
                else { continue }
            }
            hashes.formUnion(board.entries.map { storedHashes[$0.hash] ?? $0.hash })
        }
        return hashes
    }

    // MARK: - Clipboard

    /// What a backup entry is stored as.
    private enum WritableContent {
        case image(PasteboardImage)
        case text

        func hash(of entry: ExportDocument.Entry) -> String {
            switch self {
            case .image(let image): ContentHashing.imageHash(image.data)
            case .text: ContentHashing.canonicalHash(entry.text)
            }
        }
    }

    /// Nil for an entry that is never written: a secret, or an image entry without its bytes. A
    /// text entry whose image is missing (an export without images) is stored as the label text
    /// it carries.
    private func writableContent(of entry: ExportDocument.Entry) -> WritableContent? {
        if let image = entry.imageData.flatMap({ PasteboardImage(detecting: $0) }) {
            return .image(image)
        }
        guard !isSecret(entry.text), entry.kind != ContentKind.image.rawValue else { return nil }
        return .text
    }

    /// Returns the stored hash of every writable entry by its hash in the file.
    private func importClipboard(
        _ entries: [ExportDocument.Entry], into report: inout BackupImportReport
    ) throws -> [String: String] {
        var storedHashes: [String: String] = [:]
        let store = ContentStore(database: database, sessions: nil)
        var changed = false
        defer { if changed { _ = try? SessionService(database: database).rebuild() } }
        for entry in entries {
            guard let content = writableContent(of: entry) else {
                report.skipped += 1
                continue
            }
            let hash = content.hash(of: entry)
            storedHashes[entry.hash] = hash
            var added = false
            for copy in entry.copies where !(try isStored(hash: hash, at: copy.copiedAt)) {
                let context = CopyContext(
                    appBundleID: copy.appBundleID, appName: copy.appName,
                    windowTitle: copy.windowTitle, url: copy.url)
                switch content {
                case .image(let image):
                    try store.recordImage(image, copiedAt: copy.copiedAt, context: context)
                case .text:
                    try store.record(
                        text: entry.text, copiedAt: copy.copiedAt, context: context,
                        kind: ContentKind(rawValue: entry.kind))
                }
                added = true
            }
            if added {
                changed = true
                report.clipboardEntries += 1
                try restoreMarks(of: entry, hash: hash)
            } else {
                report.skipped += 1
            }
        }
        return storedHashes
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
    private func restoreMarks(of entry: ExportDocument.Entry, hash: String) throws {
        guard entry.pinned || entry.starred else { return }
        try database.write { connection in
            try connection.execute(
                """
                UPDATE contents SET pinned = max(pinned, ?), starred = max(starred, ?)
                WHERE hash = ?
                """, [.int(entry.pinned ? 1 : 0), .int(entry.starred ? 1 : 0), .text(hash)])
        }
    }

    // MARK: - Snippets

    /// The statistics a variant created by this import gets: those of every variant in the file
    /// that is stored as it, with the counts added and the later copy kept.
    private struct VariantStatistics {
        var copyCount = 0
        var lastCopiedAt = Date.distantPast

        mutating func add(_ variant: ExportDocument.Variant) {
            copyCount = SnippetStore.boundedCopyCount(
                copyCount + SnippetStore.boundedCopyCount(variant.copyCount))
            lastCopiedAt = max(lastCopiedAt, variant.lastCopiedAt)
        }
    }

    private func importSnippets(
        _ snippets: [ExportDocument.Snippet], into report: inout BackupImportReport
    ) throws {
        let store = SnippetStore(database: database)
        let creator = SnippetCreator(store: store, residualDetector: detector)
        // A backup made by an earlier version can carry the rest of a value behind its
        // placeholder.
        let anonymizer = SnippetAnonymizer(detector: detector)
        var created: [String: VariantStatistics] = [:]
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
                let hash = ContentHashing.canonicalHash(text)
                let isCreatedHere = try created[hash] != nil || !store.containsVariant(of: text)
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
                if isCreatedHere, outcome != .rejected {
                    var statistics = created[hash] ?? VariantStatistics()
                    statistics.add(variant)
                    created[hash] = statistics
                    try store.restoreStatistics(
                        ofVariant: text, copyCount: statistics.copyCount,
                        lastCopiedAt: statistics.lastCopiedAt)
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
        _ boards: [ExportDocument.Pasteboard], storedHashes: [String: String],
        into report: inout BackupImportReport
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
                let hash = storedHashes[entry.hash] ?? entry.hash
                guard let contentID = try contentID(forHash: hash) else { continue }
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
