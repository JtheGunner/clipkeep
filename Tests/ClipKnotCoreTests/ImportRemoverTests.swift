import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ImportRemoverTests {
    private let end = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let importer: TextImporter
        let remover: ImportRemover

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            importer = TextImporter(database: database, secretSink: nil)
            remover = ImportRemover(database: database)
        }

        func visibleTexts() throws -> [String] {
            try database.read {
                try $0.query("SELECT text FROM contents WHERE deleted_at IS NULL ORDER BY id") {
                    $0.text(0)
                }
            }
        }

        func count(_ table: String) throws -> Int64 {
            try database.read {
                try $0.query("SELECT count(*) FROM \(table)") { $0.int(0) }.first ?? 0
            }
        }
    }

    @Test func noImportsMeansAnEmptyList() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        #expect(try fixture.remover.imports().isEmpty)
    }

    @Test func listsEachImportedFileWithItsEntryCount() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(
            text: "a one\n---\na two\n---\na three", source: "a.txt", endingAt: end)
        _ = try fixture.importer.run(
            text: "b one", source: "b.txt", endingAt: end.addingTimeInterval(86_400))

        let imports = try fixture.remover.imports()

        #expect(imports.map(\.source) == ["b.txt", "a.txt"])
        #expect(imports.map(\.entryCount) == [1, 3])
    }

    @Test func removingAnImportHidesItsEntriesOnly() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(
            text: "a one\n---\na two", source: "a.txt", endingAt: end)
        _ = try fixture.importer.run(text: "b one", source: "b.txt", endingAt: end)

        let removed = try fixture.remover.remove(source: "a.txt")

        #expect(removed.count == 2)
        #expect(try fixture.visibleTexts() == ["b one"])
        #expect(try fixture.remover.imports().map(\.source) == ["b.txt"])
    }

    @Test func anEntryThatExistedBeforeTheImportStays() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = ContentStore(database: fixture.database)
        _ = try store.record(
            text: "shared note", copiedAt: end.addingTimeInterval(-86_400), context: CopyContext())
        _ = try fixture.importer.run(
            text: "shared note\n---\nonly in file", source: "a.txt", endingAt: end)

        let removed = try fixture.remover.remove(source: "a.txt")

        #expect(removed.count == 1)
        #expect(try fixture.visibleTexts() == ["shared note"])
    }

    @Test(arguments: [
        CopyContext(),
        CopyContext(appBundleID: "com.example.editor"),
        CopyContext(windowTitle: "a.txt"),
        CopyContext(appBundleID: TextImporter.importBundleID),
    ])
    func anEntryCopiedAfterTheImportStays(context: CopyContext) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(
            text: "shared note\n---\nonly in file", source: "a.txt", endingAt: end)
        _ = try ContentStore(database: fixture.database).record(
            text: "shared note", copiedAt: end.addingTimeInterval(60), context: context)

        #expect(try fixture.remover.imports().map(\.entryCount) == [1])
        let removed = try fixture.remover.remove(source: "a.txt")

        #expect(removed.count == 1)
        #expect(try fixture.visibleTexts() == ["shared note"])
    }

    @Test func removingTwiceDoesNothingTheSecondTime() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(text: "a one", source: "a.txt", endingAt: end)
        _ = try fixture.remover.remove(source: "a.txt")

        #expect(try fixture.remover.remove(source: "a.txt").isEmpty)
    }

    @Test func restoringBringsTheEntriesBack() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(
            text: "a one\n---\na two", source: "a.txt", endingAt: end)
        let removed = try fixture.remover.remove(source: "a.txt")

        try fixture.remover.restore(removed)

        #expect(try fixture.visibleTexts() == ["a one", "a two"])
        #expect(try fixture.remover.imports().map(\.entryCount) == [2])
    }

    @Test func importingARemovedFileAgainBringsItsEntriesBack() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let text = "a one\n---\na two\n---\na one"
        _ = try fixture.importer.run(text: text, source: "a.txt", endingAt: end)
        _ = try fixture.remover.remove(source: "a.txt")

        let preview = try fixture.importer.preview(text: text)
        #expect(preview.alreadyStoredCount == 1)
        #expect(try fixture.visibleTexts().isEmpty)
        let report = try fixture.importer.run(text: text, source: "a.txt", endingAt: end)

        #expect(report.imported == 2)
        #expect(report.duplicates == 1)
        #expect(try fixture.visibleTexts() == ["a one", "a two"])
        #expect(try fixture.remover.imports().map(\.entryCount) == [2])
        #expect(try fixture.count("copy_events") == 2)
        #expect(try fixture.count("feedback_events") == 0)
        let sessions = try SessionService(database: fixture.database).sessions()
        #expect(sessions.map(\.eventCount) == [1, 1])
    }

    @Test func importingUnderAnotherNameRestoresWithoutANewCopy() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(text: "a one", source: "a.txt", endingAt: end)
        _ = try fixture.remover.remove(source: "a.txt")

        let report = try fixture.importer.run(text: "a one", source: "b.txt", endingAt: end)

        #expect(report.imported == 1)
        #expect(try fixture.visibleTexts() == ["a one"])
        #expect(try fixture.remover.imports().map(\.source) == ["a.txt"])
        #expect(try fixture.count("copy_events") == 1)
    }

    @Test func importingAgainRestoresAnIndividuallyDeletedEntry() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copy = try ContentStore(database: fixture.database).record(
            text: "live note", copiedAt: end, context: CopyContext())
        try ItemActions(database: fixture.database).delete(contentID: copy.contentID, now: end)

        let report = try fixture.importer.run(text: "live note", source: "a.txt", endingAt: end)

        #expect(report.imported == 1)
        #expect(try fixture.visibleTexts() == ["live note"])
        #expect(try fixture.count("copy_events") == 1)
        // The one event is the deletion; restoring by import is no feedback.
        #expect(try fixture.count("feedback_events") == 1)
    }

    @Test func importingAfterThePurgeRecordsTheEntriesAnew() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.importer.run(text: "a one", source: "a.txt", endingAt: end)
        try fixture.remover.remove(source: "a.txt", now: end)
        try ItemActions(database: fixture.database).purgeDeleted(olderThanDays: 0, now: end)

        let report = try fixture.importer.run(text: "a one", source: "b.txt", endingAt: end)

        #expect(report.imported == 1)
        #expect(try fixture.visibleTexts() == ["a one"])
        #expect(try fixture.remover.imports().map(\.source) == ["b.txt"])
    }

    @Test func aLiveCopyIsNeverPartOfAnImport() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = ContentStore(database: fixture.database)
        _ = try store.record(text: "live copy", copiedAt: end, context: CopyContext())

        #expect(try fixture.remover.imports().isEmpty)
        #expect(try fixture.remover.remove(source: "live copy").isEmpty)
        #expect(try fixture.visibleTexts() == ["live copy"])
    }
}
