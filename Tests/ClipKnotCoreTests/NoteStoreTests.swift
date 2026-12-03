import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct NoteStoreTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: NoteStore

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = NoteStore(database: database)
        }
    }

    private func rtf(_ text: String) -> Data {
        Data("{\\rtf1\\ansi \(text)}".utf8)
    }

    @Test func aNoteSurvivesReopeningTheDatabase() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let frame = NoteFrame(x: 10, y: 20, width: 300, height: 200)
        do {
            let store = NoteStore(database: try temp.open())
            _ = try store.create(color: .blue, rtf: rtf("Milch"), frame: frame, now: base)
        }
        let notes = try NoteStore(database: try temp.open()).all()
        #expect(notes.count == 1)
        #expect(notes[0].color == .blue)
        #expect(notes[0].rtf == rtf("Milch"))
        #expect(notes[0].frame == frame)
        #expect(notes[0].isOpen)
        #expect(notes[0].createdAt == base)
    }

    @Test func theDatabaseFileDoesNotShowTheNoteText() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        _ = try NoteStore(database: try temp.open()).create(rtf: rtf("GeheimerNotizText"))
        let bytes = try Data(contentsOf: URL(fileURLWithPath: temp.path))
        #expect(bytes.range(of: Data("GeheimerNotizText".utf8)) == nil)
    }

    @Test func updatesChangeOnlyTheirOwnField() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let store = fixture.store
        let note = try store.create(rtf: rtf("a"), now: base)
        let later = base.addingTimeInterval(60)
        try store.setContent(id: note.id, rtf: rtf("b"), now: later)
        try store.setColor(id: note.id, .pink, now: later)
        try store.setFrame(id: note.id, NoteFrame(x: 1, y: 2, width: 200, height: 150), now: later)
        try store.setOpen(id: note.id, false)

        let stored = try #require(try store.all().first)
        #expect(stored.rtf == rtf("b"))
        #expect(stored.color == .pink)
        #expect(stored.frame == NoteFrame(x: 1, y: 2, width: 200, height: 150))
        #expect(!stored.isOpen)
        #expect(stored.createdAt == base)
        #expect(stored.updatedAt == later)

        try store.openAll()
        #expect(try store.all().first?.isOpen == true)
    }

    @Test func deletingRemovesOnlyThatNote() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let first = try fixture.store.create()
        let second = try fixture.store.create()
        try fixture.store.delete(id: first.id)
        #expect(try fixture.store.all().map(\.id) == [second.id])
    }

    @Test func updatingAMissingNoteFails() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        #expect(throws: NoteError.notFound) { try fixture.store.setColor(id: 99, .green) }
    }

    @Test func tooLargeContentIsRefused() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let huge = Data(count: NoteStore.maximumRTFBytes + 1)
        #expect(throws: NoteError.tooLarge) { try fixture.store.create(rtf: huge) }
        let note = try fixture.store.create()
        #expect(throws: NoteError.tooLarge) {
            try fixture.store.setContent(id: note.id, rtf: huge)
        }
        #expect(try fixture.store.all().first?.rtf == Data())
    }

    @Test func aDamagedColourFallsBackWithoutLosingTheRest() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let note = try fixture.store.create(color: .green, rtf: rtf("keep"))
        try fixture.database.write {
            try $0.execute("UPDATE notes SET color = 42 WHERE id = ?", [.int(note.id)])
        }
        let stored = try #require(try fixture.store.all().first)
        #expect(stored.color == .yellow)
        #expect(stored.rtf == rtf("keep"))
    }

    @Test func aNonFiniteFrameIsStoredAsTheStandard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let broken = NoteFrame(x: .nan, y: 5, width: .infinity, height: 150)
        let note = try fixture.store.create(frame: broken)
        try fixture.store.setFrame(id: note.id, broken)
        let frame = try #require(try fixture.store.all().first).frame
        #expect(frame.x == NoteFrame.standard.x)
        #expect(frame.y == 5)
        #expect(frame.width == NoteFrame.standard.width)
        #expect(frame.height == 150)
    }

    @Test func notesAreInvisibleToTheClipboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let content = ContentStore(database: fixture.database)
        _ = try content.record(text: "Clipboard entry", copiedAt: base)
        _ = try fixture.store.create(rtf: rtf("Clipboard entry"))

        let counts = try fixture.database.read { connection in
            try ["contents", "copy_events", "snippets"].map { table in
                try connection.query("SELECT COUNT(*) FROM \(table)") { $0.int(0) }[0]
            }
        }
        #expect(counts == [1, 1, 0])
    }

    @Test func maintenanceLeavesNotesAlone() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let note = try fixture.store.create(rtf: rtf("stay"), now: base)
        let report = MaintenanceService(database: fixture.database).run(
            now: base.addingTimeInterval(400 * 86_400))
        #expect(report.failures.isEmpty)
        #expect(try fixture.store.all().map(\.id) == [note.id])
    }
}

@Suite struct NotePendingChangesTests {
    @Test func aNewTrackerHasNothingToWrite() {
        #expect(NotePendingChanges().isEmpty)
    }

    @Test func changesAreKeptUntilTheyAreSaved() {
        var pending = NotePendingChanges()
        pending.contentChanged()
        pending.frameChanged()
        #expect(pending.content && pending.frame && !pending.isEmpty)
        pending.contentSaved()
        #expect(!pending.content && pending.frame)
        pending.frameSaved()
        #expect(pending.isEmpty)
    }

    /// The window writes only what the tracker flags, so an unreadable RTF that was merely
    /// viewed stays exactly as stored.
    @Test func storedContentStaysIdenticalWithoutAFlaggedChange() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = NoteStore(database: try temp.open())
        let garbage = Data([0x00, 0xFF, 0x7B, 0x5C])
        let note = try store.create(rtf: garbage)
        let pending = NotePendingChanges()
        if pending.content { try store.setContent(id: note.id, rtf: Data()) }
        #expect(try store.all().first?.rtf == garbage)
    }
}

@Suite struct NoteColorTests {
    @Test func thereAreFiveColoursWithDistinctStoredValues() {
        #expect(NoteColor.allCases.count == 5)
        #expect(Set(NoteColor.allCases.map(\.rawValue)) == [0, 1, 2, 3, 4])
    }

    @Test func storedValuesOutsideTheRangeFallBackToYellow() {
        #expect(NoteColor(storedValue: 3) == .pink)
        #expect(NoteColor(storedValue: -1) == .yellow)
        #expect(NoteColor(storedValue: 5) == .yellow)
        #expect(NoteColor(storedValue: Int64.max) == .yellow)
    }

    @Test func storedValuesInTheCustomRangeKeepTheirNumber() {
        #expect(NoteColor(storedValue: 1000).rawValue == 1000)
        #expect(NoteColor(storedValue: 1999).isCustom)
        #expect(NoteColor(storedValue: 2000) == .yellow)
        #expect(NoteColor(storedValue: 999) == .yellow)
        #expect(!NoteColor.pink.isCustom)
    }

    @Test func builtInColoursHaveANameAndCustomOnesNone() {
        #expect(NoteColor.allCases.allSatisfy { !$0.builtInName.isEmpty })
        #expect(NoteColor(rawValue: 1000).builtInName.isEmpty)
    }
}

@Suite struct NoteFrameTests {
    private let screen = NoteFrame(x: 0, y: 0, width: 1_440, height: 900)

    @Test func aFrameOnTheScreenIsKept() {
        let frame = NoteFrame(x: 200, y: 300, width: 260, height: 220)
        #expect(frame.sanitised(screens: [screen]) == frame)
    }

    @Test func nonFiniteFieldsFallBackOneByOne() {
        let frame = NoteFrame(x: .nan, y: 300, width: 260, height: .infinity)
        let result = frame.sanitised(screens: [screen])
        #expect(result.x == NoteFrame.standard.x)
        #expect(result.y == 300)
        #expect(result.width == 260)
        #expect(result.height == NoteFrame.standard.height)
    }

    @Test func sizeStaysWithinLimits() {
        let tiny = NoteFrame(x: 100, y: 100, width: 1, height: -5).sanitised(screens: [screen])
        #expect(tiny.width == NoteFrame.minimumWidth)
        #expect(tiny.height == NoteFrame.minimumHeight)
        let huge = NoteFrame(x: 0, y: 0, width: 9_000, height: 9_000).sanitised(screens: [screen])
        #expect(huge.width <= screen.width)
        #expect(huge.height <= screen.height)
    }

    @Test func aNoteOnAMissingDisplayMovesOntoTheFirstScreen() {
        let frame = NoteFrame(x: 5_000, y: 200, width: 260, height: 220)
        let result = frame.sanitised(screens: [screen])
        #expect(result.x >= screen.x)
        #expect(result.x + result.width <= screen.x + screen.width)
        #expect(result.y >= screen.y)
        #expect(result.y + result.height <= screen.y + screen.height)
    }

    @Test func aNoteOnASecondScreenStaysThere() {
        let second = NoteFrame(x: 1_440, y: 0, width: 1_920, height: 1_080)
        let frame = NoteFrame(x: 1_800, y: 300, width: 260, height: 220)
        #expect(frame.sanitised(screens: [screen, second]) == frame)
    }

    @Test func aNoteHardlyOnTheScreenIsPulledBack() {
        let frame = NoteFrame(x: 1_430, y: 300, width: 260, height: 220)
        let result = frame.sanitised(screens: [screen])
        #expect(result.x + result.width <= screen.width)
    }

    @Test func withoutScreensOnlyTheNumbersAreRepaired() {
        let frame = NoteFrame(x: 5_000, y: 200, width: 260, height: 220)
        #expect(frame.sanitised(screens: []) == frame)
    }
}

@Suite struct NoteTextTests {
    @Test func tickTogglesChecklistLinesOnly() {
        #expect(NoteText.togglingTick("☐ Milch") == "☑ Milch")
        #expect(NoteText.togglingTick("☑ Milch") == "☐ Milch")
        #expect(NoteText.togglingTick("Milch") == "Milch")
    }

    @Test func switchingMakesChecklistsAndBack() {
        let made = NoteText.switchingChecklist(["a", "☑ b"])
        #expect(made == ["☐ a", "☑ b"])
        #expect(NoteText.switchingChecklist(made) == ["a", "b"])
        #expect(NoteText.switchingChecklist([]) == [])
    }

    @Test func bulletsSwitchOnAndOff() {
        let made = NoteText.switchingBullets(["a", "• b"])
        #expect(made == ["• a", "• b"])
        #expect(NoteText.switchingBullets(made) == ["a", "b"])
    }

    @Test func returnContinuesOrEndsAList() {
        #expect(NoteText.continuation(afterLine: "plain") == .none)
        #expect(NoteText.continuation(afterLine: "• a") == .marker("• "))
        #expect(NoteText.continuation(afterLine: "☐ a") == .marker("☐ "))
        #expect(NoteText.continuation(afterLine: "☑ a") == .marker("☐ "))
        #expect(NoteText.continuation(afterLine: "☐ ") == .endList)
        #expect(NoteText.continuation(afterLine: "• ") == .endList)
    }

    @Test func tableBlockHasHeadingsAndEmptyRows() {
        #expect(NoteText.tableBlock(rows: 3, columns: 2) == "Spalte 1\tSpalte 2\n\t\n\t\n")
    }

    @Test func tableBlockClampsItsSize() {
        #expect(NoteText.tableBlock(rows: 0, columns: 0) == "Spalte 1\n")
        #expect(NoteText.tableBlock(rows: 1, columns: 99).split(separator: "\t").count == 12)
    }
}
