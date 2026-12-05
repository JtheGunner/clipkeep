import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct ImportModelTests {
    private final class DroppingSink: SecretSink, @unchecked Sendable {
        func handle(secret text: String, context: CopyContext, copiedAt: Date) {}
    }

    @MainActor private struct Fixture {
        let directory: URL
        let database: Database
        let model: ImportModel

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("ImportModelTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            database = try Database(
                path: directory.appendingPathComponent("db").path,
                key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            model = ImportModel(
                importer: TextImporter(database: database, secretSink: DroppingSink()),
                remover: ImportRemover(database: database), retention: ClipboardRetention())
        }

        func file(_ name: String, _ text: String) throws -> URL {
            let url = directory.appendingPathComponent(name)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        /// Loads the file and waits until the preview is shown.
        func load(_ url: URL) async {
            model.load(url)
            await model.currentTask?.value
            // The preview runs as a task of its own once the file is read.
            await model.currentTask?.value
        }

        var storedCount: Int {
            (try? database.read { connection in
                try connection.query("SELECT count(*) FROM contents WHERE deleted_at IS NULL") {
                    Int($0.int(0))
                }.first
            }) ?? 0
        }
    }

    private let document =
        "erster Eintrag mit Text\n\nzweiter Eintrag mit Text\n\ndritter Eintrag hier"

    @Test func choosingAFileShowsAPreviewAndAllowsTheImport() async throws {
        let fixture = try Fixture()
        await fixture.load(try fixture.file("notizen.txt", document))
        #expect(fixture.model.phase == .ready)
        #expect(fixture.model.fileName == "notizen.txt")
        #expect(fixture.model.summary.contains("3 Einträge erkannt"))
        #expect(!fixture.model.sample.isEmpty)
        #expect(fixture.model.canImport)
    }

    @Test func aMissingFileEndsWithAReadableMessage() async throws {
        let fixture = try Fixture()
        await fixture.load(fixture.directory.appendingPathComponent("gibtesnicht.txt"))
        #expect(fixture.model.phase == .finished)
        #expect(fixture.model.summary.hasPrefix("Datei konnte nicht gelesen werden"))
        #expect(!fixture.model.canImport)
    }

    @Test func aBinaryFileIsRefused() async throws {
        let fixture = try Fixture()
        let url = fixture.directory.appendingPathComponent("binaer.bin")
        try Data([0x00, 0x01, 0x02, 0x00]).write(to: url)
        await fixture.load(url)
        #expect(fixture.model.phase == .finished)
        #expect(!fixture.model.canImport)
    }

    @Test func changingTheSplitModeRecomputesThePreview() async throws {
        let fixture = try Fixture()
        await fixture.load(try fixture.file("zeilen.txt", "eins hier\nzwei hier\ndrei hier"))
        let before = fixture.model.summary
        fixture.model.setMode(.everyLine)
        await fixture.model.currentTask?.value
        #expect(fixture.model.mode == .everyLine)
        #expect(fixture.model.summary.contains("3 Einträge erkannt"))
        #expect(fixture.model.summary != before || before.contains("3 Einträge erkannt"))
    }

    @Test func importingStoresTheEntriesAndReportsThem() async throws {
        let fixture = try Fixture()
        await fixture.load(try fixture.file("alt.txt", document))
        fixture.model.startImport()
        #expect(fixture.model.phase == .importing)
        await fixture.model.currentTask?.value
        #expect(fixture.model.phase == .finished)
        #expect(fixture.model.summary.contains("Fertig."))
        #expect(fixture.model.summary.contains("3 importiert"))
        #expect(fixture.storedCount == 3)
        #expect(fixture.model.imports.map(\.source) == ["alt.txt"])
        #expect(fixture.model.progress == 1)
    }

    @Test func theImportIsOnlyStartedFromAReadyPreview() async throws {
        let fixture = try Fixture()
        fixture.model.startImport()
        #expect(fixture.model.phase == .idle)
        #expect(fixture.storedCount == 0)
    }

    @Test func importingTheSameFileAgainAddsNothing() async throws {
        let fixture = try Fixture()
        let url = try fixture.file("doppelt.txt", document)
        await fixture.load(url)
        fixture.model.startImport()
        await fixture.model.currentTask?.value
        await fixture.load(url)
        #expect(!fixture.model.canImport)
        #expect(fixture.model.summary.contains("schon vorhanden"))
        #expect(fixture.storedCount == 3)
    }

    @Test func resettingForgetsTheFileAndReturnsToTheStart() async throws {
        let fixture = try Fixture()
        await fixture.load(try fixture.file("weg.txt", document))
        fixture.model.reset()
        #expect(fixture.model.phase == .idle)
        #expect(fixture.model.fileName.isEmpty)
        #expect(fixture.model.sample.isEmpty)
        fixture.model.startImport()
        #expect(fixture.model.phase == .idle)
    }

    @Test func aFileOfOnlyWhitespaceCannotBeImported() async throws {
        let fixture = try Fixture()
        await fixture.load(try fixture.file("leer.txt", "  \n\n   \n"))
        #expect(!fixture.model.canImport)
    }

    @Test func removingAnImportDeletesItsEntriesAndUndoBringsThemBack() async throws {
        let fixture = try Fixture()
        await fixture.load(try fixture.file("weg.txt", document))
        fixture.model.startImport()
        await fixture.model.currentTask?.value
        let item = try #require(fixture.model.imports.first)
        fixture.model.remove(item)
        #expect(fixture.model.importsNote == "3 Einträge gelöscht")
        #expect(fixture.model.imports.isEmpty)
        #expect(fixture.storedCount == 0)
        fixture.model.undoRemoval()
        #expect(fixture.model.importsNote == "3 Einträge wiederhergestellt")
        #expect(fixture.model.lastRemoved.isEmpty)
        #expect(fixture.storedCount == 3)
        #expect(fixture.model.imports.map(\.source) == ["weg.txt"])
    }

    @Test func undoWithNothingRemovedDoesNothing() throws {
        let fixture = try Fixture()
        fixture.model.undoRemoval()
        #expect(fixture.model.importsNote.isEmpty)
    }

    @Test func entryCountsAreWrittenInGerman() {
        #expect(ImportModel.entryCountText(1) == "1 Eintrag")
        #expect(ImportModel.entryCountText(2) == "2 Einträge")
    }

    @Test func leavingWhileTheFileIsStillReadForgetsItsText() async throws {
        let fixture = try Fixture()
        let url = try fixture.file("spaet.txt", document)
        fixture.model.load(url)
        fixture.model.reset()
        await fixture.model.currentTask?.value
        #expect(fixture.model.phase == .idle)
        #expect(fixture.model.fileName.isEmpty)
        #expect(fixture.model.sample.isEmpty)
        fixture.model.startImport()
        #expect(fixture.model.phase == .idle)
    }

    @Test func aFileReadThatFinishesAfterChoosingAnotherOneIsDropped() async throws {
        let fixture = try Fixture()
        fixture.model.load(try fixture.file("erste.txt", "erster Block hier"))
        fixture.model.reset()
        await fixture.load(try fixture.file("zweite.txt", document))
        #expect(fixture.model.fileName == "zweite.txt")
        #expect(fixture.model.summary.contains("3 Einträge erkannt"))
    }
}
