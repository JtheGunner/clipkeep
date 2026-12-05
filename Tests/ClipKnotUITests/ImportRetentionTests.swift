import Foundation
import Testing

@testable import ClipKnotCore
@testable import ClipKnotUI

/// The warning before an import writes entries that the retention would delete.
@MainActor
@Suite struct ImportRetentionTests {
    private final class CountingSink: SecretSink, @unchecked Sendable {
        var handled = 0
        func handle(secret text: String, context: CopyContext, copiedAt: Date) { handled += 1 }
    }

    // Built at runtime so no secret-shaped literal sits in the source.
    private let token = "gh" + "p_" + String(repeating: "aB3dE6gH9j", count: 4)
    private let oldNotes = "2020-03-01\n\nold entry one\n\nold entry two"

    @MainActor private struct Fixture {
        let directory: URL
        let database: Database
        let sink = CountingSink()

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("ImportRetentionTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            database = try Database(
                path: directory.appendingPathComponent("db").path,
                key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
        }

        /// Rows in every table an import writes to.
        var storedRows: Int {
            (try? database.read { connection in
                try connection.query(
                    """
                    SELECT (SELECT count(*) FROM contents) + (SELECT count(*) FROM copy_events)
                        + (SELECT count(*) FROM snippets) + (SELECT count(*) FROM notes)
                        + (SELECT count(*) FROM templates) + (SELECT count(*) FROM pasteboards)
                    """
                ) { Int($0.int(0)) }.first
            }) ?? -1
        }

        func drop(_ table: String) throws {
            try database.write { try $0.execute("DROP TABLE \(table)") }
        }

        // MARK: Text

        func importModel(_ retention: ClipboardRetention) -> ImportModel {
            ImportModel(
                importer: TextImporter(database: database, secretSink: sink),
                remover: ImportRemover(database: database), retention: retention)
        }

        func load(_ text: String, into model: ImportModel) async throws {
            let url = directory.appendingPathComponent("alt.txt")
            try text.write(to: url, atomically: true, encoding: .utf8)
            model.load(url)
            await model.currentTask?.value
            await model.currentTask?.value
        }

        /// Starts the import and waits for the count and, if it follows at once, the import.
        func start(_ model: ImportModel) async {
            model.startImport()
            await model.currentTask?.value
            await model.currentTask?.value
        }

        // MARK: Backup

        func transferModel(_ retention: ClipboardRetention) -> DataTransferModel {
            DataTransferModel(database: database, retention: retention)
        }

        /// A backup with one clipboard entry copied at `copiedAt` and one of every other kind.
        func backup(copiedAt: Date) throws -> URL {
            let text = "entry from the backup"
            let hash = ContentHashing.canonicalHash(text)
            let document = ExportDocument(
                exportedAt: Date(), withheldSecrets: 0,
                clipboard: [
                    ExportDocument.Entry(
                        hash: hash, text: text, kind: "text", pinned: false, starred: false,
                        copies: [ExportDocument.Copy(copiedAt: copiedAt)])
                ],
                snippets: [
                    ExportDocument.Snippet(
                        language: "sql", origin: "manual", createdAt: copiedAt,
                        variants: [
                            ExportDocument.Variant(
                                text: "SELECT * FROM users WHERE id = 1", origin: "manual",
                                createdAt: copiedAt, lastCopiedAt: copiedAt, copyCount: 1)
                        ])
                ],
                notes: [
                    ExportDocument.Note(
                        text: "note", color: 0, isOpen: false, x: 0, y: 0, width: 200,
                        height: 200, createdAt: copiedAt, updatedAt: copiedAt)
                ],
                pasteboards: [
                    ExportDocument.Pasteboard(name: "Arbeit", createdAt: copiedAt, entries: [])
                ],
                templates: [
                    ExportDocument.Template(
                        name: "Gruss", body: "Hallo", createdAt: copiedAt, updatedAt: copiedAt)
                ])
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            let url = directory.appendingPathComponent("test.clipknot-backup")
            try encoder.encode(document).write(to: url)
            return url
        }

        func importBackup(_ url: URL, into model: DataTransferModel) async {
            model.importBackup(url)
            await model.currentTask?.value
        }
    }

    private let longAgo = Date(timeIntervalSince1970: 1_580_000_000)

    // MARK: - Prompt

    @Test func thePromptNamesNumberPeriodConsequenceAndTheWayToKeep() {
        let prompt = ImportRetentionPrompt(period: .days90, affected: 12)
        #expect(prompt.title == "Trotz Aufbewahrung von 90 Tagen importieren?")
        #expect(prompt.message.hasPrefix("12 Einträge sind älter als 90 Tage"))
        #expect(prompt.message.contains("innerhalb etwa einer Stunde"))
        #expect(prompt.message.contains("unwiderruflich gelöscht"))
        #expect(prompt.message.contains("«Für immer»"))
        #expect(
            ImportRetentionPrompt(period: .days30, affected: 1).message
                .hasPrefix("1 Eintrag ist älter als 30 Tage"))
    }

    // MARK: - Text import

    @Test func foreverImportsTextAtOnce() async throws {
        let fixture = try Fixture()
        let model = fixture.importModel(ClipboardRetention())
        try await fixture.load(oldNotes, into: model)
        model.startImport()
        #expect(model.phase == .importing)
        await model.currentTask?.value
        #expect(model.summary.contains("2 importiert"))
    }

    @Test func textWithNothingExpiringImportsWithoutAsking() async throws {
        let fixture = try Fixture()
        let model = fixture.importModel(ClipboardRetention(period: .days30))
        try await fixture.load("fresh entry one\n\nfresh entry two", into: model)
        await fixture.start(model)
        #expect(model.retentionPrompt == nil)
        #expect(model.phase == .finished)
        #expect(model.summary.contains("2 importiert"))
    }

    @Test func expiringTextAsksBeforeAnythingIsWritten() async throws {
        let fixture = try Fixture()
        // A period confirmed earlier does not silence the warning.
        let retention = ClipboardRetention()
        try retention.confirm(.days30)
        let model = fixture.importModel(retention)
        try await fixture.load("\(oldNotes)\n\nexport TOKEN=\(token)", into: model)
        model.startImport()
        #expect(model.phase == .confirming)
        model.startImport()
        model.setMode(.everyLine)
        await model.currentTask?.value
        #expect(model.retentionPrompt == ImportRetentionPrompt(period: .days30, affected: 2))
        #expect(model.phase == .confirming)
        #expect(model.mode == .automatic)
        #expect(fixture.storedRows == 0)
        #expect(fixture.sink.handled == 0)
    }

    @Test func cancellingKeepsTheFileAndThePreview() async throws {
        let fixture = try Fixture()
        let model = fixture.importModel(ClipboardRetention(period: .days30))
        try await fixture.load(oldNotes, into: model)
        let summary = model.summary
        let sample = model.sample
        await fixture.start(model)
        model.cancelExpiringImport()
        #expect(model.retentionPrompt == nil)
        #expect(model.phase == .ready)
        #expect(model.fileName == "alt.txt")
        #expect(model.summary == summary)
        #expect(model.sample == sample)
        #expect(model.canImport)
        model.confirmExpiringImport()
        #expect(model.phase == .ready)
        #expect(fixture.storedRows == 0)
        await fixture.start(model)
        #expect(model.retentionPrompt?.affected == 2)
    }

    @Test func confirmingImportsTheText() async throws {
        let fixture = try Fixture()
        let model = fixture.importModel(ClipboardRetention(period: .days365))
        try await fixture.load(oldNotes, into: model)
        await fixture.start(model)
        model.confirmExpiringImport()
        #expect(model.retentionPrompt == nil)
        #expect(model.phase == .importing)
        await model.currentTask?.value
        #expect(model.phase == .finished)
        #expect(model.summary.contains("2 importiert"))
    }

    @Test func leavingWhileTextIsCountedDropsTheImport() async throws {
        let fixture = try Fixture()
        let model = fixture.importModel(ClipboardRetention(period: .days30))
        try await fixture.load(oldNotes, into: model)
        model.startImport()
        model.reset()
        await model.currentTask?.value
        #expect(model.phase == .idle)
        #expect(model.retentionPrompt == nil)
        #expect(fixture.storedRows == 0)
    }

    @Test func aFailedCountDoesNotImportTheText() async throws {
        let fixture = try Fixture()
        let model = fixture.importModel(ClipboardRetention(period: .days30))
        try await fixture.load(oldNotes, into: model)
        try fixture.drop("copy_events")
        await fixture.start(model)
        #expect(model.phase == .ready)
        #expect(model.retentionPrompt == nil)
        #expect(model.retentionError == ImportRetentionPrompt.countFailedMessage)
        #expect(
            try fixture.database.read {
                try $0.query("SELECT count(*) FROM contents") { Int($0.int(0)) }
            } == [0])
        model.reset()
        #expect(model.retentionError.isEmpty)
    }

    // MARK: - Backup import

    @Test func foreverImportsABackupAtOnce() async throws {
        let fixture = try Fixture()
        let model = fixture.transferModel(ClipboardRetention())
        await fixture.importBackup(try fixture.backup(copiedAt: longAgo), into: model)
        #expect(model.retentionPrompt == nil)
        #expect(!model.isWorking)
        #expect(model.note.hasPrefix("Importiert: 1 Zwischenablage"))
    }

    @Test func aBackupWithNothingExpiringImportsWithoutAsking() async throws {
        let fixture = try Fixture()
        let model = fixture.transferModel(ClipboardRetention(period: .days30))
        await fixture.importBackup(try fixture.backup(copiedAt: Date()), into: model)
        #expect(model.retentionPrompt == nil)
        #expect(!model.isWorking)
        #expect(model.note.hasPrefix("Importiert: 1 Zwischenablage"))
    }

    @Test func anExpiringBackupAsksBeforeAnythingIsWritten() async throws {
        let fixture = try Fixture()
        let model = fixture.transferModel(ClipboardRetention(period: .days90))
        let url = try fixture.backup(copiedAt: longAgo)
        await fixture.importBackup(url, into: model)
        #expect(model.retentionPrompt == ImportRetentionPrompt(period: .days90, affected: 1))
        #expect(model.isWorking)
        #expect(fixture.storedRows == 0)
        model.importBackup(url)
        #expect(model.retentionPrompt != nil)
    }

    @Test func cancellingABackupFreesTheModelAndDropsTheDocument() async throws {
        let fixture = try Fixture()
        let model = fixture.transferModel(ClipboardRetention(period: .days90))
        await fixture.importBackup(try fixture.backup(copiedAt: longAgo), into: model)
        model.cancelExpiringImport()
        #expect(model.retentionPrompt == nil)
        #expect(!model.isWorking)
        #expect(model.note == "Import abgebrochen. Nichts wurde importiert.")
        model.confirmExpiringImport()
        await model.currentTask?.value
        #expect(!model.isWorking)
        #expect(fixture.storedRows == 0)
    }

    @Test func confirmingImportsTheDocumentAlreadyRead() async throws {
        let fixture = try Fixture()
        let model = fixture.transferModel(ClipboardRetention(period: .days30))
        let url = try fixture.backup(copiedAt: longAgo)
        await fixture.importBackup(url, into: model)
        try FileManager.default.removeItem(at: url)
        model.confirmExpiringImport()
        #expect(model.retentionPrompt == nil)
        #expect(model.isWorking)
        await model.currentTask?.value
        #expect(!model.isWorking)
        #expect(!model.noteIsError)
        #expect(model.note.hasPrefix("Importiert: 1 Zwischenablage"))
    }

    @Test func aFailedCountDoesNotImportTheBackup() async throws {
        let fixture = try Fixture()
        let model = fixture.transferModel(ClipboardRetention(period: .days30))
        try fixture.drop("copy_events")
        await fixture.importBackup(try fixture.backup(copiedAt: longAgo), into: model)
        #expect(model.retentionPrompt == nil)
        #expect(!model.isWorking)
        #expect(model.noteIsError)
        #expect(model.note == ImportRetentionPrompt.countFailedMessage)
        #expect(
            try fixture.database.read {
                try $0.query("SELECT count(*) FROM templates") { Int($0.int(0)) }
            } == [0])
    }

    // MARK: - Wiring

    @Test func theAppServicesHandTheRetentionToBothImports() async throws {
        let fixture = try Fixture()
        let services = AppServices(
            database: fixture.database,
            importer: TextImporter(database: fixture.database, secretSink: nil),
            settings: SettingsServices(retention: ClipboardRetention(period: .days30)))
        try await fixture.load(oldNotes, into: services.importer)
        await fixture.start(services.importer)
        #expect(services.importer.retentionPrompt?.affected == 2)
        await fixture.importBackup(
            try fixture.backup(copiedAt: longAgo), into: services.transfer)
        #expect(services.transfer.retentionPrompt?.affected == 1)
    }
}
