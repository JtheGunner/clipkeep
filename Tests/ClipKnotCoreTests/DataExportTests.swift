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
}
