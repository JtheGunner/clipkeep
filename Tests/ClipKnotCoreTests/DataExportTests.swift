import AppKit
import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct DataExportTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let output: URL

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            output = temp.directory.appendingPathComponent("out")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        }

        /// A second, empty database next to the first, for the import.
        func emptyTarget() throws -> Database {
            let other = try TemporaryDatabase()
            return try other.open()
        }

        func fill() throws {
            let store = ContentStore(database: database, sessions: nil)
            let base = Date(timeIntervalSince1970: 1_700_000_000)
            let first = try store.record(
                text: "ssh-keygen -t ed25519", copiedAt: base,
                context: CopyContext(appBundleID: "a.b", appName: "Terminal", windowTitle: "w"))
            _ = try store.record(text: "ssh-keygen -t ed25519", copiedAt: base + 60)
            let second = try store.record(text: "Hello, \"world\"\nline two", copiedAt: base + 120)
            let header: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
            _ = try store.recordImage(
                PasteboardImage(
                    data: Data(header + [UInt8](repeating: 7, count: 100)), format: .png),
                copiedAt: base + 180)
            try database.write {
                try $0.execute(
                    "UPDATE contents SET starred = 1 WHERE id = ?", [.int(second.contentID)])
            }

            let snippets = SnippetStore(database: database)
            _ = try snippets.add(
                text: "SELECT * FROM users WHERE id = 1", language: .sql, origin: .manual,
                appName: "DB", at: base)
            _ = try snippets.add(
                text: "SELECT * FROM users WHERE id = 2", language: .sql, origin: .auto,
                appName: nil, at: base + 5)

            let rtf = try #require(
                NSAttributedString(string: "Sticky text").rtf(
                    from: NSRange(location: 0, length: 11), documentAttributes: [:]))
            _ = try NoteStore(database: database).create(
                color: .green, rtf: rtf, now: base)

            let boards = PasteboardStore(database: database)
            let board = try boards.create(name: "Arbeit", now: base)
            try boards.add(contentID: first.contentID, to: board.id, now: base)
            try boards.setShortcut("ssh", contentID: first.contentID, in: board.id)

            _ = try TemplateStore(database: database).add(
                name: "Gruss", body: "Hallo {{name}}", at: base)
        }
    }

    @Test func aBackupRoundTripsIntoAnEmptyDatabase() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.fill()
        let result = try DataExporter(database: fixture.database)
            .export(.backup, to: fixture.output)
        #expect(result.url.pathExtension == "clipknot-backup")

        let target = try fixture.emptyTarget()
        let report = try BackupImporter(database: target).run(BackupImporter.read(result.url))
        #expect(report.clipboardEntries == 3)
        #expect(report.snippets == 1)
        #expect(report.notes == 1)
        #expect(report.pasteboards == 1)
        #expect(report.templates == 1)

        let again = try DataExporter(database: target).document(includesBinary: true)
        let original = try DataExporter(database: fixture.database).document(includesBinary: true)
        #expect(again.clipboard.map(\.hash) == original.clipboard.map(\.hash))
        #expect(
            again.clipboard.map { $0.copies.count } == original.clipboard.map { $0.copies.count })
        #expect(again.clipboard.map(\.starred) == original.clipboard.map(\.starred))
        #expect(
            again.clipboard.compactMap(\.imageData) == original.clipboard.compactMap(\.imageData))
        #expect(
            again.snippets.first?.variants.map(\.text)
                == original.snippets.first?.variants.map(\.text))
        #expect(again.notes.map(\.text) == ["Sticky text"])
        #expect(again.pasteboards.first?.entries.first?.shortcut == "ssh")
        #expect(again.templates.map(\.body) == ["Hallo {{name}}"])
    }

    @Test func aBackupOverTheImportLimitIsWrittenAndFlagged() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.fill()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func export(_ variant: ExportVariant, limit: Int) throws -> ExportResult {
            try DataExporter(database: fixture.database, maximumBackupBytes: limit)
                .export(variant, to: fixture.output, now: now)
        }
        let unlimited = try DataExporter(database: fixture.database)
            .export(.backup, to: fixture.output, now: now)
        #expect(!unlimited.exceedsImportLimit)
        let size = try Data(contentsOf: unlimited.url).count

        #expect(try !export(.backup, limit: size).exceedsImportLimit)
        let over = try export(.backup, limit: size - 1)
        #expect(over.exceedsImportLimit)
        #expect(try Data(contentsOf: over.url).count == size)
        #expect(try !export(.json, limit: 1).exceedsImportLimit)
        #expect(try !export(.csv, limit: 1).exceedsImportLimit)
    }

    @Test func theBackupDescriptionNamesWhatItLeavesOut() {
        #expect(
            ExportVariant.backup.detail
                == "Zwischenablage, Snippets, Notizen, Pasteboards und Templates in einer Datei, "
                + "mit Bildern und formatierten Notizen. Die Formatierung (RTF, HTML) kopierter "
                + "Texte ist nicht enthalten.")
    }

    @Test func aNoteWithACustomColourIsExportedAsYellow() throws {
        let fixture = try Fixture()
        let store = NoteStore(database: fixture.database)
        _ = try store.create(color: NoteColor(rawValue: 1000))
        _ = try store.create(color: .green)

        let colours = try DataExporter(database: fixture.database).document(includesBinary: false)
            .notes.map(\.color)

        #expect(Set(colours) == [NoteColor.yellow.rawValue, NoteColor.green.rawValue])
    }

    @Test func importingTheSameBackupTwiceAddsNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.fill()
        let result = try DataExporter(database: fixture.database)
            .export(.backup, to: fixture.output)
        let target = try fixture.emptyTarget()
        let document = try BackupImporter.read(result.url)
        _ = try BackupImporter(database: target).run(document)
        let second = try BackupImporter(database: target).run(document)
        #expect(second.total == 0)
        #expect(second.skipped > 0)
    }

    @Test func secretsNeverReachTheExport() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = ContentStore(database: fixture.database, sessions: nil)
        let secret = "gh" + "p_" + "aB3dE5fG7hJ9kL1mN2pQ4rS6tU8vW0xYzAB"
        _ = try store.record(text: secret)
        let parked = try store.record(text: "[secret placeholder]", kind: .secret)
        try fixture.database.write {
            try $0.execute(
                """
                INSERT INTO parked_secrets (vault_key, kind, label, parked_at, content_id)
                VALUES ('k', 'token', 'Token', 0, ?)
                """, [.int(parked.contentID)])
        }
        _ = try store.record(text: "a normal text")
        for variant in ExportVariant.allCases {
            let result = try DataExporter(database: fixture.database)
                .export(variant, to: fixture.output)
            #expect(result.withheldSecrets == 2)
            let files =
                variant == .csv
                ? try FileManager.default.contentsOfDirectory(
                    at: result.url, includingPropertiesForKeys: nil)
                : [result.url]
            for file in files {
                let text = try String(decoding: Data(contentsOf: file), as: UTF8.self)
                #expect(!text.contains(secret))
                #expect(!text.contains("[secret placeholder]"))
            }
        }
    }

    @Test func aSecretInAnEditedBackupIsSkippedOnImport() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let secret = "gh" + "p_" + "aB3dE5fG7hJ9kL1mN2pQ4rS6tU8vW0xYzAB"
        var document = ExportDocument(
            exportedAt: Date(), withheldSecrets: 0, clipboard: [], snippets: [], notes: [],
            pasteboards: [], templates: [])
        document.clipboard = [
            ExportDocument.Entry(
                hash: ContentHashing.exactHash(secret), text: secret, kind: "text", pinned: false,
                starred: false, copies: [ExportDocument.Copy(copiedAt: Date())])
        ]
        let report = try BackupImporter(database: fixture.database).run(document)
        #expect(report.clipboardEntries == 0)
        #expect(report.skipped == 1)
    }

    @Test func deletedEntriesAreNotExported() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = ContentStore(database: fixture.database, sessions: nil)
        let kept = try store.record(text: "kept entry")
        let gone = try store.record(text: "removed entry")
        try fixture.database.write {
            try $0.execute(
                "UPDATE contents SET deleted_at = 1 WHERE id = ?", [.int(gone.contentID)])
        }
        let document = try DataExporter(database: fixture.database).document(includesBinary: false)
        #expect(document.clipboard.map(\.text) == ["kept entry"])
        _ = kept
    }

    @Test func theJSONExportIsReadableAndNotAnImportableBackup() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.fill()
        let result = try DataExporter(database: fixture.database).export(.json, to: fixture.output)
        let text = try String(contentsOf: result.url, encoding: .utf8)
        #expect(text.contains("\"clipboard\""))
        #expect(!text.contains("imageData"))
        #expect(throws: BackupImportError.notABackup) { try BackupImporter.read(result.url) }
    }

    @Test func aNewerBackupVersionIsRefused() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        var document = ExportDocument(
            exportedAt: Date(), withheldSecrets: 0, clipboard: [], snippets: [], notes: [],
            pasteboards: [], templates: [])
        document.version = ExportDocument.currentVersion + 1
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let url = fixture.output.appendingPathComponent("future.clipknot-backup")
        try encoder.encode(document).write(to: url)
        #expect(throws: BackupImportError.newerVersion(ExportDocument.currentVersion + 1)) {
            try BackupImporter.read(url)
        }
    }

    @Test func aFileThatIsNoBackupIsRefused() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let url = fixture.output.appendingPathComponent("other.json")
        try Data("{\"hello\": 1}".utf8).write(to: url)
        #expect(throws: BackupImportError.notABackup) { try BackupImporter.read(url) }
    }

    @Test func csvFilesQuoteAndGuardCells() throws {
        #expect(CSVWriter.escape("plain") == "plain")
        #expect(CSVWriter.escape("a,b") == "\"a,b\"")
        #expect(CSVWriter.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSVWriter.escape("line\nbreak") == "\"line\nbreak\"")
        #expect(CSVWriter.escape("=SUM(A1)") == "'=SUM(A1)")
        #expect(CSVWriter.escape("@cmd") == "'@cmd")
    }

    @Test func csvCellsWithACarriageReturnLineFeedAreQuoted() {
        #expect(CSVWriter.escape("a\r\nb") == "\"a\r\nb\"")
        #expect(CSVWriter.escape("a\r\n=1") == "\"a\r\n=1\"")
        #expect(CSVWriter.escape("\r\n=1") == "\"'\r\n=1\"")
        #expect(CSVWriter.escape("\r\n") == "\"'\r\n\"")
    }

    @Test func csvQuotingLooksInsideGraphemeClusters() {
        #expect(CSVWriter.escape("\u{0600},=1") == "\"\u{0600},=1\"")
        #expect(CSVWriter.escape("a,\u{0301}b") == "\"a,\u{0301}b\"")
        #expect(CSVWriter.escape("a\"\u{0301}b") == "\"a\"\"\u{0301}b\"")
        #expect(CSVWriter.escape("\u{0600}\"") == "\"\u{0600}\"\"\"")
    }

    @Test func theCSVExportWritesOneFilePerModule() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.fill()
        let result = try DataExporter(database: fixture.database).export(.csv, to: fixture.output)
        let names = try FileManager.default.contentsOfDirectory(atPath: result.url.path).sorted()
        #expect(
            names == [
                "clipboard.csv", "notes.csv", "pasteboards.csv", "snippets.csv", "templates.csv",
            ])
        let clipboard = try String(
            contentsOf: result.url.appendingPathComponent("clipboard.csv"), encoding: .utf8)
        #expect(clipboard.contains("Hello, \"\"world\"\""))
    }

    @Test func aSnippetWhoseTopicHoldsASecretIsHeldBack() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let snippets = SnippetStore(database: fixture.database)
        _ = try snippets.add(text: "ls -la /a/", language: .shell, origin: .auto, appName: nil)
        _ = try snippets.add(text: "git status", language: .shell, origin: .auto, appName: nil)
        // Written around the creator, as a topic from an older or damaged database could be.
        let secret = "gh" + "p_" + "aB3dE5fG7hJ9kL1mN2pQ4rS6tU8vW0xYzAB"
        try fixture.database.write {
            try $0.execute(
                "UPDATE snippets SET topic_override = ? WHERE text = 'ls -la /a/'",
                [.text(secret)])
        }

        let document = try DataExporter(database: fixture.database)
            .document(includesBinary: false)

        #expect(document.withheldSecrets == 1)
        #expect(document.snippets.map { $0.variants.map(\.text) } == [["git status"]])
    }

    @Test func theSnippetCSVCarriesTheTopicColumn() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let snippets = SnippetStore(database: fixture.database)
        _ = try snippets.add(text: "docker ps", language: .shell, origin: .auto, appName: nil)
        let chosen = try #require(try snippets.list(limit: 5).first { $0.text == "docker ps" }).id
        _ = try snippets.add(text: "git status", language: .shell, origin: .auto, appName: nil)
        _ = try SnippetCreator(store: snippets).setTopic(id: chosen, topic: "Deployment")

        let result = try DataExporter(database: fixture.database).export(.csv, to: fixture.output)

        let csv = try String(
            contentsOf: result.url.appendingPathComponent("snippets.csv"), encoding: .utf8)
        let lines = csv.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            .split(whereSeparator: \.isNewline).map(String.init)
        #expect(lines.first?.hasPrefix("language,topic,comment,variant") == true)
        #expect(lines.contains { $0.hasPrefix("shell,deployment,,docker ps,") })
        #expect(lines.contains { $0.hasPrefix("shell,,,git status,") })
    }

    @Test func aTextDeclaredNotASecretIsExportedAndImported() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let flagged = "gh" + "p_" + "aB3dE5fG7hJ9kL1mN2pQ4rS6tU8vW0xYzAB"
        let store = ContentStore(database: fixture.database, sessions: nil)
        let recorded = try store.record(text: flagged)
        let boards = PasteboardStore(database: fixture.database)
        let board = try boards.create(name: "Keys")
        try boards.add(contentID: recorded.contentID, to: board.id)

        let isException: @Sendable (String) -> Bool = { $0 == flagged }
        let exporter = DataExporter(database: fixture.database, isException: isException)
        let result = try exporter.export(.backup, to: fixture.output)
        #expect(result.withheldSecrets == 0)

        let target = try fixture.emptyTarget()
        let report = try BackupImporter(database: target, isException: isException)
            .run(BackupImporter.read(result.url))
        #expect(report.clipboardEntries == 1)
        #expect(report.pasteboards == 1)
        let again = try DataExporter(database: target, isException: isException)
            .document(includesBinary: false)
        #expect(again.pasteboards.first?.entries.count == 1)
    }

    // MARK: - Snippet statistics

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func variant(
        _ text: String, copyCount: Int, createdAt: Date, lastCopiedAt: Date
    ) -> ExportDocument.Variant {
        ExportDocument.Variant(
            text: text, origin: "auto", createdAt: createdAt, lastCopiedAt: lastCopiedAt,
            copyCount: copyCount)
    }

    private func document(snippetVariants: [ExportDocument.Variant]) -> ExportDocument {
        ExportDocument(
            exportedAt: base, withheldSecrets: 0, clipboard: [],
            snippets: [
                ExportDocument.Snippet(
                    language: "sql", origin: "auto", createdAt: base, variants: snippetVariants)
            ], notes: [], pasteboards: [], templates: [])
    }

    private func statistics(of database: Database) throws -> [String] {
        let store = SnippetStore(database: database)
        return try store.list(limit: 100).flatMap { snippet in
            ["snippet \(snippet.copyCount) \(snippet.lastCopiedAt.timeIntervalSince1970)"]
                + (try store.variants(of: snippet.id).map {
                    "\($0.text) \($0.copyCount) \($0.lastCopiedAt.timeIntervalSince1970)"
                })
        }
    }

    @Test func snippetStatisticsSurviveABackupRoundTrip() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = SnippetStore(database: fixture.database)
        let first = "SELECT * FROM users WHERE id = 1"
        let second = "SELECT * FROM users WHERE id = 2"
        for offset in [0.0, 10, 20] {
            _ = try store.add(
                text: first, language: .sql, origin: .auto, appName: nil, at: base + offset)
        }
        for offset in [5.0, 30] {
            _ = try store.add(
                text: second, language: .sql, origin: .auto, appName: nil, at: base + offset)
        }
        let expected = [
            "snippet 5 \((base + 30).timeIntervalSince1970)",
            "\(second) 2 \((base + 30).timeIntervalSince1970)",
            "\(first) 3 \((base + 20).timeIntervalSince1970)",
        ]
        #expect(try statistics(of: fixture.database) == expected)
        let result = try DataExporter(database: fixture.database)
            .export(.backup, to: fixture.output)

        let target = try fixture.emptyTarget()
        let importer = BackupImporter(database: target)
        _ = try importer.run(BackupImporter.read(result.url))
        #expect(try statistics(of: target) == expected)

        let again = try importer.run(BackupImporter.read(result.url))
        #expect(again.total == 0)
        #expect(try statistics(of: target) == expected)
    }

    @Test func onlyVariantsTheImportCreatesTakeTheStatisticsOfTheFile() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let existing = "SELECT * FROM users WHERE id = 1"
        let added = "SELECT * FROM users WHERE id = 2"
        _ = try SnippetStore(database: fixture.database).add(
            text: existing, language: .sql, origin: .auto, appName: nil, at: base)

        let backup = document(snippetVariants: [
            variant(existing, copyCount: 9, createdAt: base, lastCopiedAt: base + 90),
            variant(added, copyCount: 4, createdAt: base, lastCopiedAt: base + 40),
        ])
        let importer = BackupImporter(database: fixture.database)
        _ = try importer.run(backup)
        let expected = [
            "snippet 5 \((base + 40).timeIntervalSince1970)",
            "\(added) 4 \((base + 40).timeIntervalSince1970)",
            "\(existing) 1 \(base.timeIntervalSince1970)",
        ]
        #expect(try statistics(of: fixture.database) == expected)
        _ = try importer.run(backup)
        #expect(try statistics(of: fixture.database) == expected)
    }

    @Test func fileVariantsWithTheSameCanonicalTextAddUpTheirStatistics() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let backup = document(snippetVariants: [
            variant("SELECT 1\r\nFROM t", copyCount: 2, createdAt: base, lastCopiedAt: base + 50),
            variant("SELECT 1\nFROM t", copyCount: 3, createdAt: base, lastCopiedAt: base + 20),
        ])
        let importer = BackupImporter(database: fixture.database)
        _ = try importer.run(backup)
        let expected = [
            "snippet 5 \((base + 50).timeIntervalSince1970)",
            "SELECT 1\r\nFROM t 5 \((base + 50).timeIntervalSince1970)",
        ]
        #expect(try statistics(of: fixture.database) == expected)
        _ = try importer.run(backup)
        #expect(try statistics(of: fixture.database) == expected)
    }

    @Test func impossibleStatisticsOfAnEditedBackupAreClamped() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let backup = document(snippetVariants: [
            variant("SELECT 1", copyCount: Int.max, createdAt: base, lastCopiedAt: base),
            variant("SELECT 1", copyCount: Int.max, createdAt: base, lastCopiedAt: base),
            variant("SELECT 2", copyCount: Int.max, createdAt: base, lastCopiedAt: base),
            variant("SELECT 3", copyCount: -7, createdAt: base, lastCopiedAt: base - 100),
        ])
        _ = try BackupImporter(database: fixture.database).run(backup)
        let store = SnippetStore(database: fixture.database)
        let snippets = try store.list(limit: 100)
        let variants = try snippets.flatMap { try store.variants(of: $0.id) }
        let counts = Dictionary(uniqueKeysWithValues: variants.map { ($0.text, $0.copyCount) })
        #expect(counts == ["SELECT 1": 1_000_000_000, "SELECT 2": 1_000_000_000, "SELECT 3": 0])
        #expect(snippets.map(\.copyCount).reduce(0, +) == 2_000_000_000)
        #expect(variants.allSatisfy { $0.lastCopiedAt >= $0.createdAt })
    }

    // MARK: - Backups from before canonical hashes

    /// A backup as written before schema 22: hashes are those of the exact bytes.
    private func oldBackup(of text: String, copiedAt: Date) -> ExportDocument {
        let hash = ContentHashing.exactHash(text)
        return ExportDocument(
            exportedAt: copiedAt, withheldSecrets: 0,
            clipboard: [
                ExportDocument.Entry(
                    hash: hash, text: text, kind: "text", pinned: false, starred: false,
                    copies: [ExportDocument.Copy(copiedAt: copiedAt)])
            ],
            snippets: [], notes: [],
            pasteboards: [
                ExportDocument.Pasteboard(
                    name: "Arbeit", createdAt: copiedAt,
                    entries: [
                        ExportDocument.PasteboardEntry(
                            hash: hash, shortcut: "alt", addedAt: copiedAt)
                    ])
            ], templates: [])
    }

    /// CRLF line endings and a decomposed "é": both differ from the canonical form.
    static let oldTexts = ["line one\r\nline two", "Caf\u{0065}\u{0301} au lait"]

    @Test(arguments: oldTexts)
    func anOldBackupRoundTripsIntoAnEmptyDatabase(text: String) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        #expect(ContentHashing.exactHash(text) != ContentHashing.canonicalHash(text))
        let importer = BackupImporter(database: fixture.database)
        let report = try importer.run(oldBackup(of: text, copiedAt: base))
        #expect(report.clipboardEntries == 1)
        let boards = PasteboardStore(database: fixture.database)
        let board = try #require(try boards.list().first)
        #expect(board.entryCount == 1)
        #expect(try boards.entry(forShortcut: "alt")?.pasteboardID == board.id)

        let again = try importer.run(oldBackup(of: text, copiedAt: base))
        #expect(again.total == 0)
    }

    @Test(arguments: oldTexts)
    func anOldBackupOfAStoredTextAddsNoCopies(text: String) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = ContentStore(database: fixture.database, sessions: nil)
        let stored = try store.record(text: text, copiedAt: base)
        let report = try BackupImporter(database: fixture.database)
            .run(oldBackup(of: text, copiedAt: base))
        #expect(report.clipboardEntries == 0)
        #expect(report.skipped == 1)
        #expect(try store.occurrenceCount(contentID: stored.contentID) == 1)
        let boards = PasteboardStore(database: fixture.database)
        #expect(try boards.entry(forShortcut: "alt")?.contentID == stored.contentID)
    }
}
