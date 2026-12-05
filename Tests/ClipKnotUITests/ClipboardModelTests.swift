import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct ClipboardModelTests {
    @MainActor private struct Fixture {
        let database: Database
        let store: ContentStore
        let model: ClipboardModel
        let directory: URL

        let notes: NoteStore
        let pasteboard: NSPasteboard

        init(
            loadImage: @escaping @Sendable (Int64) throws -> PasteboardImage? = { _ in nil },
            loadFlavours: @escaping @Sendable (Int64) throws -> [String: Data] = { _ in [:] }
        ) throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("ClipboardModelTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            database = try Database(
                path: directory.appendingPathComponent("db").path,
                key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = ContentStore(database: database)
            notes = NoteStore(database: database)
            pasteboard = NSPasteboard(
                name: NSPasteboard.Name("clipboard-test-\(UUID().uuidString)"))
            model = ClipboardModel(
                database: database,
                services: ClipboardServices(
                    notes: notes, loadImage: loadImage, loadFlavours: loadFlavours,
                    copyWriter: OwnCopyWriter(pasteboard: pasteboard)),
                thumbnails: ThumbnailCache())
        }

        /// One copy per text, a minute apart, starting `daysAgo` days before now.
        @discardableResult
        func copy(_ texts: [String], daysAgo: Double = 0) throws -> [RecordedCopy] {
            let start = Date().addingTimeInterval(-daysAgo * 86_400 - 3_600)
            return try texts.enumerated().map { index, text in
                try store.record(
                    text: text, copiedAt: start.addingTimeInterval(Double(index) * 60),
                    context: CopyContext())
            }
        }

        /// `count` copies yesterday around noon, a second apart, so all of them share one day.
        /// The oldest one is a repository link.
        func copyOneDay(_ count: Int) throws {
            let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-12 * 3_600)
            for index in 0..<count {
                try store.record(
                    text: index == 0
                        ? "https://github.com/groue/GRDB.swift" : "entry number \(index)",
                    copiedAt: noon.addingTimeInterval(Double(index)), context: CopyContext())
            }
        }

    }

    // MARK: - Day filter and grouping

    @Test func openingListsEverythingAndOffersTheDaysOfTheSessions() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins", "zwei"], daysAgo: 0)
        try fixture.copy(["drei"], daysAgo: 3)
        fixture.model.open()
        #expect(fixture.model.dayFilter == nil)
        #expect(fixture.model.rows.map(\.row.title).sorted() == ["drei", "eins", "zwei"])
        #expect(fixture.model.dayChoices.count == 2)
        // Newest day first.
        #expect(fixture.model.dayChoices[0].day > fixture.model.dayChoices[1].day)
    }

    @Test func theListIsGroupedByDayNewestFirst() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins", "zwei"], daysAgo: 0)
        try fixture.copy(["drei"], daysAgo: 3)
        fixture.model.open()
        let groups = fixture.model.groups
        #expect(groups.count == 2)
        #expect(groups.map { $0.rows.count } == [2, 1])
        #expect(try #require(groups[0].day) > #require(groups[1].day))
        #expect(groups.flatMap(\.rows) == fixture.model.rows)
    }

    @Test func aSearchListsItsHitsInOneGroupWithoutDayHeaders() throws {
        let fixture = try Fixture()
        try fixture.copy(["alpha eins"], daysAgo: 0)
        try fixture.copy(["alpha drei"], daysAgo: 3)
        fixture.model.open()
        fixture.model.setQuery("alpha")
        #expect(fixture.model.groups.count == 1)
        #expect(fixture.model.groups[0].day == nil)
        #expect(fixture.model.groups[0].rows.count == 2)
    }

    @Test func aDayFilterShowsOnlyThatDayAndSaysSoInTheHeader() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"], daysAgo: 0)
        try fixture.copy(["drei"], daysAgo: 3)
        fixture.model.open()
        let oldest = try #require(fixture.model.dayChoices.last)
        fixture.model.setDayFilter(oldest.day)
        #expect(fixture.model.dayFilter == oldest.day)
        #expect(fixture.model.rows.map(\.row.title) == ["drei"])
        #expect(fixture.model.header.hasSuffix("1 Session"))
        fixture.model.setDayFilter(nil)
        #expect(fixture.model.rows.count == 2)
        #expect(fixture.model.header.isEmpty)
    }

    @Test func theDayFilterCombinesWithTheSearch() throws {
        let fixture = try Fixture()
        try fixture.copy(["alpha eins", "beta zwei"], daysAgo: 0)
        try fixture.copy(["alpha drei"], daysAgo: 3)
        fixture.model.open()
        fixture.model.setDayFilter(try #require(fixture.model.dayChoices.first).day)
        fixture.model.setQuery("alpha")
        #expect(fixture.model.rows.map(\.row.title) == ["alpha eins"])
    }

    @Test func theChosenDayStaysThroughARefreshAndIsDroppedWhenItIsGone() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"], daysAgo: 0)
        try fixture.copy(["drei"], daysAgo: 3)
        fixture.model.open()
        let oldest = try #require(fixture.model.dayChoices.last)
        fixture.model.setDayFilter(oldest.day)
        fixture.model.refreshKeepingView()
        #expect(fixture.model.dayFilter == oldest.day)
        // An entity that no session has leaves no day to filter by.
        fixture.model.setEntityFilter(EntityFilter(kind: "person", value: "Niemand"))
        #expect(fixture.model.dayFilter == nil)
        #expect(fixture.model.dayChoices.isEmpty)
    }

    @Test func everyDayWithASessionIsOfferedHoweverOldItIs() throws {
        let fixture = try Fixture()
        try fixture.copy(["jetzt"], daysAgo: 0)
        try fixture.copy(["uralt"], daysAgo: 2_000)
        fixture.model.open()
        #expect(fixture.model.dayChoices.count == 2)
        let oldest = try #require(fixture.model.dayChoices.last)
        fixture.model.setDayFilter(oldest.day)
        #expect(fixture.model.rows.map(\.row.title) == ["uralt"])
    }

    @Test func daysAreGroupedByMonthInOrder() throws {
        let calendar = Calendar.current
        let may = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 20)))
        let mayEarly = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 5, day: 2)))
        let april = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 30)))
        let months = MonthOfDays.group(
            [
                DayChoice(day: may, sessionCount: 1), DayChoice(day: mayEarly, sessionCount: 2),
                DayChoice(day: april, sessionCount: 3),
            ], calendar: calendar)
        #expect(months.map { $0.days.count } == [2, 1])
        #expect(months[0].month > months[1].month)
        #expect(MonthOfDays.group([]).isEmpty)
    }

    @Test func aDayThatReturnsLaterStartsANewGroupInsteadOfMovingRowsUp() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"], daysAgo: 0)
        try fixture.copy(["zwei"], daysAgo: 2)
        fixture.model.open()
        let rows = fixture.model.rows
        #expect(rows.count == 2)
        let groups = EntryGroup.byDay([rows[0], rows[1], rows[0]])
        #expect(groups.map { $0.rows.count } == [1, 1, 1])
        #expect(EntryGroup.byDay([]).isEmpty)
        #expect(EntryGroup.ungrouped([]).isEmpty)
    }

    // MARK: - Search

    @Test func theSearchLooksInTheSelectionOrEverywhere() throws {
        let fixture = try Fixture()
        try fixture.copy(["alpha eins", "beta zwei"], daysAgo: 0)
        try fixture.copy(["alpha drei"], daysAgo: 3)
        fixture.model.open()
        fixture.model.setQuery("alpha")
        #expect(fixture.model.rows.count == 2)
        fixture.model.setQuery("")
        #expect(fixture.model.rows.count == 3)
    }

    @Test func aQueryWithoutHitsLeavesAnEmptyListAndAMessage() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.setQuery("gibtesnicht")
        #expect(fixture.model.rows.isEmpty)
        #expect(fixture.model.emptyDetailText == "Keine Einträge.")
    }

    @Test func openingClearsTheSearch() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.setQuery("eins")
        fixture.model.open()
        #expect(fixture.model.query.isEmpty)
    }

    // MARK: - Entries and detail

    @Test func selectingARowShowsTheEntryAndItsInfo() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo Welt"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let detail = try #require(fixture.model.detail)
        #expect(ClipboardModel.displayedText(of: detail) == "Hallo Welt")
        #expect(EntryInfo(entry: detail).facts.first == "1× kopiert")
    }

    // MARK: - Previews

    private func pngData(width: Int, height: Int) throws -> Data {
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    @Test func colourAndImageRowsCarryAPreview() throws {
        let fixture = try Fixture()
        try fixture.copy(["#ff8800", "plain"])
        let data = try pngData(width: 40, height: 20)
        try fixture.store.recordImage(PasteboardImage(data: data, format: .png))
        fixture.model.open()
        let previews = fixture.model.rows.map(\.row.preview)
        #expect(previews.contains(.image))
        #expect(previews.contains { $0.colorHex == "#FF8800" })
        #expect(previews.filter { $0 == .none }.count == 1)
        let colour = try #require(fixture.model.rows.first { $0.row.preview.colorHex != nil })
        #expect(colour.row.sizeLabel == "#FF8800")
    }

    @Test func theDetailOfAColourAndAnImageHasAPreview() throws {
        let fixture = try Fixture()
        try fixture.copy(["#ff8800"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(fixture.model.detail?.preview.colorHex == "#FF8800")
    }

    // MARK: - Saving an entry as a note

    @Test func aTextEntryBecomesAClosedNoteWithItsText() throws {
        let fixture = try Fixture()
        try fixture.copy(["Einkaufsliste\nMilch"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        var created = 0
        fixture.model.onNoteCreated = { created += 1 }
        #expect(fixture.model.saveAsNote())
        let note = try #require(try fixture.notes.all().first)
        #expect(!note.isOpen)
        let text = NSAttributedString(rtf: note.rtf, documentAttributes: nil)?.string
        #expect(text == "Einkaufsliste\nMilch")
        #expect(created == 1)
        #expect(fixture.model.header.contains("Als Notiz gespeichert."))
    }

    @Test func anImageEntryIsNotSavedAsANote() throws {
        let image = PasteboardImage(data: try pngData(width: 4, height: 4), format: .png)
        let fixture = try Fixture(loadImage: { _ in image })
        try fixture.store.recordImage(image)
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(!fixture.model.detailActionState.canSaveAsNote)
        #expect(!fixture.model.saveAsNote())
        #expect(try fixture.notes.all().isEmpty)
    }

    @Test func noNoteIsMadeWhileTheNotesModuleIsOff() throws {
        let fixture = try Fixture()
        try fixture.copy(["text"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        fixture.model.notesEnabled = false
        #expect(!fixture.model.saveAsNote())
        #expect(try fixture.notes.all().isEmpty)
    }

    @Test func aSecretIsNeverSavedAsANote() {
        let secret = EntryActionState(
            hasEntry: true, isPinned: false, isStarred: false, isImage: false, isSecret: true,
            showsSecretActions: true, memberships: [])
        #expect(!secret.canSaveAsNote)
        #expect(!EntryActionState.none.canSaveAsNote)
    }

    @Test func aTooLargeEntryIsRefusedWithAMessage() throws {
        let fixture = try Fixture()
        try fixture.copy([String(repeating: "x", count: NoteStore.maximumRTFBytes + 1)])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(!fixture.model.saveAsNote())
        #expect(fixture.model.header.contains("zu gross"))
        #expect(try fixture.notes.all().isEmpty)
    }

    // MARK: - Saving an image as a file

    @Test func anImageEntryIsSavedAsAFileInItsOwnFormat() throws {
        let data = try pngData(width: 40, height: 20)
        let image = PasteboardImage(data: data, format: .png)
        let fixture = try Fixture(loadImage: { _ in image })
        try fixture.store.recordImage(image)
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(fixture.model.canSaveImage)
        #expect(fixture.model.suggestedImageFileName() == "Bild.png")
        let target = fixture.directory.appendingPathComponent("saved.png")
        #expect(fixture.model.saveImage(to: target))
        #expect(try Data(contentsOf: target) == data)
    }

    @Test func aTiffImageGetsATiffFileName() throws {
        let image = PasteboardImage(data: Data([1, 2, 3]), format: .tiff)
        let fixture = try Fixture(loadImage: { _ in image })
        try fixture.store.recordImage(image)
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(fixture.model.suggestedImageFileName() == "Bild.tiff")
    }

    @Test func aTextEntryHasNoImageToSave() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(!fixture.model.canSaveImage)
        #expect(fixture.model.suggestedImageFileName() == nil)
        let target = fixture.directory.appendingPathComponent("none.png")
        #expect(!fixture.model.saveImage(to: target))
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func aFailedSaveSaysSoInTheHeader() throws {
        let image = PasteboardImage(data: Data([1]), format: .png)
        let fixture = try Fixture(loadImage: { _ in image })
        try fixture.store.recordImage(image)
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let missing = fixture.directory.appendingPathComponent("no/such/dir/x.png")
        #expect(!fixture.model.saveImage(to: missing))
        #expect(fixture.model.header.contains("nicht gespeichert"))
    }

    // MARK: - Double click

    @Test func doubleClickingATextRowCopiesItWithItsFormatting() throws {
        let html = Data("<b>eins</b>".utf8)
        let fixture = try Fixture(loadFlavours: { _ in ["public.html": html] })
        try fixture.copy(["eins", "zwei"])
        fixture.model.open()
        let first = try #require(fixture.model.rows.first { $0.row.title == "eins" })
        let second = try #require(fixture.model.rows.first { $0.row.title == "zwei" })
        fixture.model.selectRow(second.id)

        #expect(fixture.model.copyRow(first.id))

        #expect(fixture.pasteboard.string(forType: .string) == "eins")
        #expect(fixture.pasteboard.data(forType: .html) == html)
        #expect(
            fixture.pasteboard.types?.contains(.init(OwnCopyWriter.markerType)) == true)
        #expect(fixture.model.selectedRowID == first.id)
    }

    @Test func doubleClickingAnImageRowCopiesTheImage() throws {
        let data = try pngData(width: 4, height: 4)
        let image = PasteboardImage(data: data, format: .png)
        let fixture = try Fixture(loadImage: { _ in image })
        try fixture.store.recordImage(image)
        fixture.model.open()

        #expect(fixture.model.copyRow(try #require(fixture.model.rows.first).id))

        #expect(fixture.pasteboard.data(forType: .png) == data)
    }

    @Test func doubleClickingASecretRowCopiesNothing() throws {
        let fixture = try Fixture()
        try fixture.copy(["vorher"], daysAgo: 1)
        try fixture.store.record(
            text: "[Secret]", copiedAt: Date().addingTimeInterval(-60), context: CopyContext(),
            kind: .secret)
        fixture.model.open()
        let plain = try #require(fixture.model.rows.first { !$0.row.isSecret })
        let secret = try #require(fixture.model.rows.first { $0.row.isSecret })
        fixture.model.selectRow(plain.id)
        let before = fixture.pasteboard.changeCount

        #expect(!fixture.model.copyRow(secret.id))

        #expect(fixture.pasteboard.changeCount == before)
    }

    @Test func doubleClickingADayHeaderDoesNothing() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        let row = try #require(fixture.model.rows.first)
        fixture.model.selectRow(row.id)
        let header = try #require(
            ClipboardTableItem.items(from: fixture.model.groups).first { $0.entry == nil })
        let before = fixture.pasteboard.changeCount

        #expect(!fixture.model.copyRow(header.id))

        #expect(fixture.pasteboard.changeCount == before)
        #expect(fixture.model.selectedRowID == row.id)
        #expect(fixture.model.detail != nil)
    }

    // MARK: - Copy confirmation

    @Test func copyingReportsTheKindOfTheEntry() throws {
        let fixture = try Fixture()
        try fixture.store.record(text: "https://example.com", kind: .url)
        fixture.model.open()
        var copied: [CopiedItem] = []
        fixture.model.onCopied = { copied.append($0) }
        let row = try #require(fixture.model.rows.first)

        #expect(fixture.model.copyRow(row.id))
        #expect(fixture.model.copySelected())

        #expect(copied == [.entry(.url), .entry(.url)])
    }

    @Test func copyingAnImageReportsAnImage() throws {
        let image = PasteboardImage(data: try pngData(width: 4, height: 4), format: .png)
        let fixture = try Fixture(loadImage: { _ in image })
        try fixture.store.recordImage(image)
        fixture.model.open()
        var copied: [CopiedItem] = []
        fixture.model.onCopied = { copied.append($0) }

        #expect(fixture.model.copyRow(try #require(fixture.model.rows.first).id))

        #expect(copied == [.entry(.image)])
    }

    @Test func nothingIsReportedWhenNothingIsCopied() throws {
        let fixture = try Fixture(loadImage: { _ in nil })
        try fixture.store.record(text: "[Secret]", context: CopyContext(), kind: .secret)
        try fixture.store.recordImage(PasteboardImage(data: Data([1]), format: .png))
        fixture.model.open()
        var copied: [CopiedItem] = []
        fixture.model.onCopied = { copied.append($0) }

        for row in fixture.model.rows {
            #expect(!fixture.model.copyRow(row.id))
        }

        #expect(fixture.model.rows.count == 2)
        #expect(copied.isEmpty)
    }

    // MARK: - Actions on a row

    @Test func theActionsOfARowFollowTheRowAndNotTheSelection() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins", "zwei"])
        fixture.model.open()
        let first = try #require(fixture.model.rows.first { $0.row.title == "eins" })
        let second = try #require(fixture.model.rows.first { $0.row.title == "zwei" })
        fixture.model.selectRow(first.id)
        fixture.model.togglePinned()
        fixture.model.selectRow(second.id)

        let pinned = try #require(fixture.model.actionState(forRow: first.id))
        let plain = try #require(fixture.model.actionState(forRow: second.id))
        #expect(pinned.isPinned)
        #expect(!plain.isPinned)
        #expect(fixture.model.selectedRowID == second.id)
        #expect(fixture.model.actionState(forRow: 9_999) == nil)
    }

    @Test func theActionStateOfARowKnowsItsPasteboardsAndItsKind() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        let image = PasteboardImage(data: Data([1, 2]), format: .png)
        try fixture.store.recordImage(image)
        fixture.model.open()
        let text = try #require(fixture.model.rows.first { $0.row.title == "eins" })
        let picture = try #require(fixture.model.rows.first { $0.row.preview == .image })
        #expect(fixture.model.actionState(forRow: picture.id)?.isImage == true)
        #expect(fixture.model.actionState(forRow: text.id)?.isImage == false)
        #expect(fixture.model.actionState(forRow: text.id)?.memberships.isEmpty == true)
    }

    @Test func theDetailActionStateIsEmptyWithoutAnEntry() throws {
        let fixture = try Fixture()
        fixture.model.open()
        #expect(!fixture.model.detailActionState.hasEntry)
    }

    @Test func aThumbnailComesFromTheStoredImageAndTheSizeColumnShowsItsPixels() async throws {
        let data = try pngData(width: 40, height: 20)
        let image = PasteboardImage(data: data, format: .png)
        let fixture = try Fixture(loadImage: { _ in image })
        let id = try fixture.store.recordImage(image).contentID
        let thumbnail = try #require(await fixture.model.thumbnail(contentID: id, maxPixel: 16))
        #expect(thumbnail.originalSize == PixelSize(width: 40, height: 20))
        #expect(thumbnail.image.width == 16)
        fixture.model.open()
        let row = try #require(fixture.model.rows.first?.row)
        #expect(
            ClipboardModel.sizeLabel(of: row, imageSize: thumbnail.originalSize) == "40 × 20 px")
        #expect(ClipboardModel.sizeLabel(of: row, imageSize: nil) == nil)
    }

    @Test func noThumbnailWhenTheImageCannotBeRead() async throws {
        let fixture = try Fixture()
        #expect(await fixture.model.thumbnail(contentID: 99, maxPixel: 16) == nil)
    }

    @Test func theInfoLeadsWithThePixelSizeOfAnImage() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let detail = try #require(fixture.model.detail)
        let info = EntryInfo(entry: detail, imageSize: PixelSize(width: 640, height: 480))
        #expect(info.facts.prefix(2) == ["Grösse: 640 × 480 px", "1× kopiert"])
    }

    @Test func theInfoKeepsDateAppAndPlaceOfAnOccurrenceApart() throws {
        let fixture = try Fixture()
        _ = try fixture.store.record(
            text: "Hallo", copiedAt: Date().addingTimeInterval(-60),
            context: CopyContext(
                appName: "Safari", windowTitle: "Docs", url: "https://example.com"))
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let info = try #require(fixture.model.info(imageSize: nil))
        let occurrence = try #require(info.occurrences.first)
        #expect(occurrence.app == "Safari")
        #expect(occurrence.place == "Docs · https://example.com")
        #expect(!occurrence.date.isEmpty)
        #expect(info.olderOccurrences == 0)
        #expect(info.facts == ["1× kopiert"])
    }

    @Test func theInfoOmitsAppAndPlaceWhenUnknown() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let occurrence = try #require(fixture.model.info(imageSize: nil)?.occurrences.first)
        #expect(occurrence.app == nil)
        #expect(occurrence.place == nil)
    }

    @Test func theInfoNamesTheSessionOfTheEntry() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let info = try #require(fixture.model.info(imageSize: nil))
        #expect(info.sessionChange == "Erster Eintrag")
        #expect(info.hasSessionSection)
    }

    @Test func theInfoListsEveryOccurrenceWithItsOwnPlace() throws {
        let fixture = try Fixture()
        let base = Date().addingTimeInterval(-600)
        let contexts = [
            CopyContext(appName: "Safari", windowTitle: nil, url: "https://a.b"),
            CopyContext(appName: "Xcode", windowTitle: "Main.swift", url: nil),
            CopyContext(appName: nil, windowTitle: nil, url: nil),
        ]
        for (index, context) in contexts.enumerated() {
            _ = try fixture.store.record(
                text: "Hallo", copiedAt: base.addingTimeInterval(Double(index) * 60),
                context: context)
        }
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let info = try #require(fixture.model.info(imageSize: nil))
        #expect(info.facts == ["3× kopiert"])
        #expect(info.occurrences.count == 3)
        #expect(Set(info.occurrences.map(\.place)) == ["https://a.b", "Main.swift", nil])
        #expect(Set(info.occurrences.map(\.app)) == ["Safari", "Xcode", nil])
    }

    @Test func theInfoListsRecognisedEntitiesAndTheScore() throws {
        let fixture = try Fixture()
        try fixture.copy(["Siehe https://example.com/doku"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let detail = try #require(fixture.model.detail)
        let info = try #require(fixture.model.info(imageSize: nil))
        #expect(!info.entities.isEmpty)
        #expect(
            info.entities.map(\.value) == detail.entities.map(\.value))
        #expect(
            info.entities.map(\.kind)
                == detail.entities.map { ClipboardFormat.entityKindName($0.kind) })
        let score = try #require(detail.score)
        #expect(info.scoreLines == ClipboardFormat().scoreLines(score))
        #expect(info.sections.contains(.entities))
        #expect(info.sections.contains(.score))
    }

    @Test func theInfoJoinsWindowTitleAndUrlAsThePlace() throws {
        let fixture = try Fixture()
        let cases: [(String, String?, String?, String?)] = [
            ("nur Titel", "Docs", nil, "Docs"),
            ("nur URL", nil, "https://a.b", "https://a.b"),
            ("beides", "Docs", "https://a.b", "Docs · https://a.b"),
        ]
        for (index, entry) in cases.enumerated() {
            _ = try fixture.store.record(
                text: entry.0, copiedAt: Date().addingTimeInterval(Double(-600 + index * 60)),
                context: CopyContext(appName: nil, windowTitle: entry.1, url: entry.2))
        }
        fixture.model.open()
        for entry in cases {
            let row = try #require(fixture.model.rows.first { $0.row.title.hasPrefix(entry.0) })
            fixture.model.selectRow(row.id)
            #expect(fixture.model.info(imageSize: nil)?.occurrences.first?.place == entry.3)
        }
    }

    @Test func theTopicOfTheSessionReachesTheInfo() throws {
        let fixture = try Fixture()
        try clusteredTopics(fixture)
        fixture.model.open()
        let row = try #require(fixture.model.rows.first { $0.row.title.contains("swift actor") })
        fixture.model.selectRow(row.id)
        let info = try #require(fixture.model.info(imageSize: nil))
        let topic = try #require(info.topic)
        #expect(topic.label.contains("swift"))
        #expect(!topic.isManual)
        #expect(!topic.reason.isEmpty)
    }

    @Test func aSessionThatCannotBeFoundLeavesTheInfoWithoutSessionSection() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo"])
        try fixture.database.write { try $0.execute("DELETE FROM sessions") }
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let info = try #require(fixture.model.info(imageSize: nil))
        #expect(!info.hasSessionSection)
        #expect(!info.sections.contains(.session))
    }

    @Test func aFailingTopicReadLeavesTheInfoWithoutSessionSection() throws {
        let fixture = try Fixture()
        try fixture.copy(["Hallo"])
        try fixture.database.write { try $0.execute("DROP TABLE topics") }
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        let info = try #require(fixture.model.info(imageSize: nil))
        #expect(!info.hasSessionSection)
        #expect(info.occurrences.count == 1)
    }

    @Test func aTopicReasonSplitsIntoTextAndSimilarity() {
        let topic = EntryInfo.topic(
            label: "Swift",
            reason: "gleiches Repo clipknot; gemeinsame Begriffe: a, b (Ähnlichkeit 83 %)",
            isManual: false)
        #expect(topic.reason == "gleiches Repo clipknot; gemeinsame Begriffe: a, b")
        #expect(topic.similarity == "83 %")
        #expect(!topic.isManual)
    }

    @Test func aTopicReasonWithoutSimilarityStaysWhole() {
        let topic = EntryInfo.topic(label: "Swift", reason: "von Hand", isManual: true)
        #expect(topic.reason == "von Hand")
        #expect(topic.similarity == nil)
        #expect(topic.isManual)
    }

    @Test func theSameTextCopiedTwiceGivesOneRowWithItsLastCopyDay() throws {
        let fixture = try Fixture()
        try fixture.copy(["doppelt"], daysAgo: 3)
        try fixture.copy(["doppelt"], daysAgo: 0)
        fixture.model.open()
        #expect(fixture.model.rows.count == 1)
        #expect(fixture.model.groups.count == 1)
    }

    @Test func clearingTheRowSelectionClearsTheDetail() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        fixture.model.selectRow(nil)
        #expect(fixture.model.detail == nil)
        #expect(fixture.model.emptyDetailText == "Eintrag auswählen.")
    }

    @Test func rowsCarryTheEntityOfTheirContent() throws {
        let fixture = try Fixture()
        try fixture.copy(["https://github.com/groue/GRDB.swift", "just words"])
        fixture.model.open()
        let byTitle = Dictionary(
            uniqueKeysWithValues: fixture.model.rows.map { ($0.row.title, $0.row) })
        #expect(byTitle["https://github.com/groue/GRDB.swift"]?.entity?.kindName == "Repo")
        #expect(byTitle["just words"]?.entity == nil)
        #expect(byTitle["just words"]?.sizeLabel == "10 Zeichen")
    }

    @Test func eachDayHeaderComesBeforeTheEntriesOfItsDayInTheTable() throws {
        let fixture = try Fixture()
        try fixture.copy(["heute eins", "heute zwei"])
        try fixture.copy(["vorgestern"], daysAgo: 2)
        fixture.model.open()
        let items = ClipboardTableItem.items(from: fixture.model.groups)
        #expect(items.map(\.id) == [-1, 0, 1, -2, 2])
        #expect(items.compactMap(\.entry).map(\.id) == [0, 1, 2])
    }

    @Test func aSearchShowsNoDayHeadersInTheTable() throws {
        let fixture = try Fixture()
        try fixture.copy(["alpha eins", "alpha zwei"])
        fixture.model.setQuery("alpha")
        let items = ClipboardTableItem.items(from: fixture.model.groups)
        #expect(items.allSatisfy { $0.id >= 0 })
        #expect(items.count == 2)
    }

    @Test func theLineUnderTheTitleHasTheSizeAndTheMarks() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        fixture.model.togglePinned()
        fixture.model.toggleStarred()
        let row = try #require(fixture.model.rows.first?.row)
        #expect(
            ClipboardModel.detailLine(of: row, imageSize: nil)
                == "4 Zeichen · angeheftet · markiert")
    }

    @Test func anImageLineShowsItsTypeUntilThePixelSizeIsKnown() throws {
        let fixture = try Fixture()
        let data = try pngData(width: 40, height: 20)
        try fixture.store.recordImage(PasteboardImage(data: data, format: .png))
        fixture.model.open()
        let row = try #require(fixture.model.rows.first?.row)
        #expect(ClipboardModel.detailLine(of: row, imageSize: nil) == row.typeName)
        #expect(
            ClipboardModel.detailLine(of: row, imageSize: PixelSize(width: 40, height: 20))
                == "40 × 20 px")
    }

    @Test func noRowsMeansNoTableItems() {
        #expect(ClipboardTableItem.items(from: []).isEmpty)
    }

    @Test func aThumbnailSizeIsKeptForTheSizeColumn() throws {
        let fixture = try Fixture()
        fixture.model.setPixelSize(PixelSize(width: 40, height: 20), for: 9)
        #expect(fixture.model.imagePixelSizes[9] == PixelSize(width: 40, height: 20))
        fixture.model.setPixelSize(nil, for: 9)
        #expect(fixture.model.imagePixelSizes[9] == nil)
    }

    // MARK: - Actions

    @Test func pinningAndStarringUpdateTheRowAndTheDetail() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        fixture.model.togglePinned()
        #expect(fixture.model.detail?.isPinned == true)
        #expect(fixture.model.rows.first?.row.isPinned == true)
        fixture.model.toggleStarred()
        #expect(fixture.model.detail?.isStarred == true)
        fixture.model.togglePinned()
        #expect(fixture.model.detail?.isPinned == false)
    }

    @Test func deletingRemovesTheEntryAndUndoBringsItBack() throws {
        let fixture = try Fixture()
        try fixture.copy(["bleibt", "geht"])
        fixture.model.open()
        let doomed = try #require(fixture.model.rows.first { $0.row.title == "geht" })
        fixture.model.selectRow(doomed.id)
        fixture.model.deleteSelected()
        #expect(fixture.model.rows.map(\.row.title) == ["bleibt"])
        #expect(fixture.model.detail == nil)
        #expect(fixture.model.lastDeletedID != nil)
        fixture.model.undoDelete()
        #expect(fixture.model.lastDeletedID == nil)
        #expect(fixture.model.rows.map(\.row.title).sorted() == ["bleibt", "geht"])
    }

    @Test func selectingAnotherEntryForgetsTheUndo() throws {
        let fixture = try Fixture()
        try fixture.copy(["a", "b"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows[0].id)
        fixture.model.deleteSelected()
        fixture.model.selectRow(fixture.model.rows[0].id)
        #expect(fixture.model.lastDeletedID == nil)
    }

    @Test func exportWritesAMarkdownFileForTheFilteredDay() async throws {
        let fixture = try Fixture()
        try fixture.copy(["Inhalt zum Export"])
        fixture.model.open()
        #expect(!fixture.model.canExport)
        fixture.model.setDayFilter(try #require(fixture.model.dayChoices.first).day)
        #expect(fixture.model.canExport)
        let target = fixture.directory.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        var exported: URL?
        fixture.model.onExported = { exported = $0 }
        fixture.model.export(to: target)
        for _ in 0..<100 where fixture.model.isExporting {
            try await Task.sleep(for: .milliseconds(50))
        }
        let url = try #require(exported)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("Inhalt zum Export"))
        #expect(fixture.model.header.contains("Exportiert:"))
    }

    @Test func exportIsOnlyOfferedForAFilteredDayOrTopic() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        #expect(!fixture.model.canExport)
    }

    @Test func snippetNotesNameTheOutcome() {
        #expect(ClipboardModel.snippetNoteText(.stored(1)) == "Als Snippet gespeichert.")
        #expect(ClipboardModel.snippetNoteText(.tooLarge).contains("zu gross"))
        #expect(ClipboardModel.snippetNoteText(.needsLanguage).isEmpty)
    }

    @Test func secretFailuresGetAReadableMessage() {
        #expect(ClipboardModel.secretFailureText(BitwardenError.locked).contains("gesperrt"))
        #expect(ClipboardModel.secretFailureText(BitwardenError.offline).contains("Verbindung"))
        #expect(ClipboardModel.secretFailureText(ParkingError.notFound).contains("nicht mehr"))
        #expect(ClipboardModel.secretFailureText(CancellationError()) == "Aktion fehlgeschlagen.")
    }

    // MARK: - Pasteboards

    @Test func creatingAPasteboardForTheEntryAddsItAndFiltersByIt() throws {
        let fixture = try Fixture()
        try fixture.copy(["drin", "draussen"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first { $0.row.title == "drin" }?.id)
        #expect(fixture.model.createPasteboardForSelected(name: "Meine") == nil)
        let board = try #require(fixture.model.pasteboardChoices.first)
        #expect(fixture.model.pasteboardMemberships == [board.id])
        fixture.model.setPasteboardFilter(id: board.id)
        #expect(fixture.model.rows.map(\.row.title) == ["drin"])
        fixture.model.setPasteboardFilter(id: nil)
        #expect(fixture.model.rows.count == 2)
    }

    @Test func aPasteboardNameThatIsTakenOrEmptyIsRefusedWithAReason() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(fixture.model.createPasteboardForSelected(name: "Doppelt") == nil)
        #expect(
            fixture.model.createPasteboardForSelected(name: "Doppelt")
                == "Ein Pasteboard mit diesem Namen gibt es schon.")
        #expect(
            fixture.model.createPasteboardForSelected(name: "  ")
                == "Der Name darf nicht leer sein.")
    }

    @Test func togglingAPasteboardAddsAndRemovesTheEntry() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        _ = fixture.model.createPasteboardForSelected(name: "Box")
        let board = try #require(fixture.model.pasteboardChoices.first)
        fixture.model.togglePasteboard(board)
        #expect(fixture.model.pasteboardMemberships.isEmpty)
        fixture.model.togglePasteboard(board)
        #expect(fixture.model.pasteboardMemberships == [board.id])
    }

    @Test func aPasteboardFilterThatNoLongerExistsIsDropped() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        _ = fixture.model.createPasteboardForSelected(name: "Weg")
        let board = try #require(fixture.model.pasteboardChoices.first)
        fixture.model.setPasteboardFilter(id: board.id)
        try PasteboardStore(database: fixture.database).delete(id: board.id)
        fixture.model.reloadPasteboardChoices()
        #expect(fixture.model.pasteboardFilterID == nil)
    }

    // MARK: - Keeping up with changes

    @Test func aNewCopyShowsUpOnTheNextRefresh() throws {
        let fixture = try Fixture()
        try fixture.copy(["alt"])
        fixture.model.open()
        #expect(!fixture.model.refreshIfChanged())
        try fixture.copy(["neu"])
        #expect(fixture.model.refreshIfChanged())
        #expect(fixture.model.rows.map(\.row.title).contains("neu"))
        #expect(!fixture.model.refreshIfChanged())
    }

    @Test func aRefreshKeepsTheSelectedEntry() throws {
        let fixture = try Fixture()
        try fixture.copy(["alt"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        try fixture.copy(["neu"])
        #expect(fixture.model.refreshIfChanged())
        #expect(fixture.model.detail.map(ClipboardModel.displayedText) == "alt")
    }

    @Test func aRefreshWaitsWhileASearchIsActive() throws {
        let fixture = try Fixture()
        try fixture.copy(["alt"])
        fixture.model.open()
        fixture.model.setQuery("alt")
        try fixture.copy(["neu"])
        #expect(!fixture.model.refreshIfChanged())
        fixture.model.setQuery("")
        #expect(fixture.model.refreshIfChanged())
    }

    // MARK: - Modes and filters

    @Test func anEntityFilterThatDoesNotMatchEmptiesTheDayChoices() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.setEntityFilter(EntityFilter(kind: "person", value: "Niemand"))
        #expect(fixture.model.dayChoices.isEmpty)
        fixture.model.setEntityFilter(nil)
        #expect(fixture.model.dayChoices.count == 1)
    }

    private let apiRepo = EntityFilter(kind: "repo", value: "github.com/acme/api")

    @Test func anEntityFilterNarrowsTheRowsAndNilRestoresThem() throws {
        let fixture = try Fixture()
        try fixture.copy(["https://github.com/acme/api/pull/1", "plain note"])
        fixture.model.open()
        fixture.model.setEntityFilter(apiRepo)
        #expect(fixture.model.rows.map(\.row.title) == ["https://github.com/acme/api/pull/1"])
        fixture.model.setEntityFilter(nil)
        #expect(fixture.model.rows.count == 2)
    }

    @Test func theSearchAndTheDayFilterLookInsideTheEntity() throws {
        let fixture = try Fixture()
        try fixture.copy(["https://github.com/acme/api/pull/1", "pull the plug"], daysAgo: 0)
        try fixture.copy(["https://github.com/acme/api/issues/2"], daysAgo: 3)
        fixture.model.open()
        fixture.model.setEntityFilter(apiRepo)
        #expect(fixture.model.rows.count == 2)
        for query in ["pull", "pu"] {
            fixture.model.setQuery(query)
            #expect(fixture.model.rows.map(\.row.title) == ["https://github.com/acme/api/pull/1"])
        }
        fixture.model.setQuery("")
        fixture.model.setDayFilter(try #require(fixture.model.dayChoices.last).day)
        #expect(fixture.model.rows.map(\.row.title) == ["https://github.com/acme/api/issues/2"])
    }

    @Test func theEntityFilterCombinesWithTheTopicAndThePasteboard() throws {
        let fixture = try Fixture()
        try clusteredTopics(fixture)
        fixture.model.open()
        let kube = try #require(
            fixture.model.topicFilterChoices.first { $0.keywords.contains("kubernetes") })
        let second = try #require(
            fixture.model.rows.first { $0.row.title == "swift actor second" })
        fixture.model.selectRow(second.id)
        #expect(fixture.model.createPasteboardForSelected(name: "Ohne Entität") == nil)
        let board = try #require(fixture.model.pasteboardChoices.first)
        let swift = EntityFilter(kind: "domain", value: "docs.swift.org")

        fixture.model.setEntityFilter(swift)
        fixture.model.setPasteboardFilter(id: board.id)
        #expect(fixture.model.rows.isEmpty)

        fixture.model.setPasteboardFilter(id: nil)
        fixture.model.setEntityFilter(nil)
        fixture.model.setTopicFilter(id: kube.id)
        #expect(fixture.model.rows.count == 1)
        // Choosing an entity from outside the topic drops the topic, which is no longer offered.
        fixture.model.setEntityFilter(swift)
        #expect(fixture.model.topicFilterID == nil)
        #expect(
            fixture.model.rows.map(\.row.title) == [
                "https://docs.swift.org/actors swift actor isolation"
            ])
        fixture.model.setTopicFilter(id: fixture.model.topicFilterChoices.first?.id)
        #expect(fixture.model.rows.count == 1)
    }

    @Test func furtherPagesStayInsideTheEntity() throws {
        let fixture = try Fixture()
        try fixture.copy(
            (0..<250).flatMap { ["https://github.com/acme/api/pull/\($0)", "other \($0)"] },
            daysAgo: 1)
        fixture.model.open()
        fixture.model.setEntityFilter(apiRepo)
        #expect(fixture.model.rows.count == 200)
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 250)
        #expect(fixture.model.rows.allSatisfy { $0.row.title.contains("acme/api") })
    }

    /// Two sessions on different topics, four hours apart; the first holds "swift" and "actor".
    private func clusteredTopics(_ fixture: Fixture) throws {
        try fixture.copy(
            ["https://docs.swift.org/actors swift actor isolation", "swift actor second"],
            daysAgo: 1)
        try fixture.store.record(
            text: "https://kubernetes.io/ingress kubernetes ingress controller",
            copiedAt: Date().addingTimeInterval(-3_600), context: CopyContext())
        try TopicService(database: fixture.database).cluster(
            now: Date().addingTimeInterval(30 * 86_400))
    }

    @Test func aTopicFilterNarrowsTheEntriesAndCombinesWithPasteboardAndSearch() throws {
        let fixture = try Fixture()
        try clusteredTopics(fixture)
        fixture.model.open()
        #expect(fixture.model.topicFilterChoices.count == 2)
        let swift = try #require(
            fixture.model.topicFilterChoices.first {
                $0.sessionCount == 1 && $0.label.contains("swift")
            }
                ?? fixture.model.topicFilterChoices.first)
        fixture.model.setTopicFilter(id: swift.id)
        let inTopic = fixture.model.rows.map(\.row.title)
        #expect(!inTopic.isEmpty && inTopic.count < 3)
        fixture.model.setQuery("second")
        #expect(fixture.model.rows.count <= inTopic.count)
        fixture.model.setQuery("")
        // A pasteboard that holds no entry of the topic leaves nothing.
        let other = try #require(fixture.model.rows.first)
        fixture.model.selectRow(other.id)
        #expect(fixture.model.createPasteboardForSelected(name: "Leer") == nil)
        let board = try #require(fixture.model.pasteboardChoices.first)
        fixture.model.setPasteboardFilter(id: board.id)
        #expect(fixture.model.rows.count == 1)
        fixture.model.setTopicFilter(id: nil)
        #expect(fixture.model.rows.count == 1)
        fixture.model.setPasteboardFilter(id: nil)
        #expect(fixture.model.rows.count == 3)
    }

    @Test func theTopicFilterNamesItsTopicInTheHeaderAndCombinesWithTheDay() throws {
        let fixture = try Fixture()
        try clusteredTopics(fixture)
        fixture.model.open()
        let first = try #require(fixture.model.topicFilterChoices.first)
        fixture.model.setTopicFilter(id: first.id)
        #expect(fixture.model.header.contains(first.label))
        let topicOnly = fixture.model.rows.count
        #expect(fixture.model.canExport)
        // The topic of an older day plus a day without it leaves nothing.
        let today = try #require(fixture.model.dayChoices.first)
        fixture.model.setDayFilter(today.day)
        #expect(fixture.model.rows.count <= topicOnly)
        #expect(fixture.model.header.contains(first.label))
        #expect(fixture.model.header.contains("Session"))
        // A day and a topic together have no single scope to export.
        #expect(!fixture.model.canExport)
        fixture.model.setTopicFilter(id: nil)
        #expect(fixture.model.canExport)
    }

    @Test func aMergedTopicDropsItsFilterAndTheSessionActionsStayReachable() throws {
        let fixture = try Fixture()
        try clusteredTopics(fixture)
        fixture.model.open()
        let rows = fixture.model.rows
        let swiftRow = try #require(rows.first { $0.row.title.contains("swift") })
        fixture.model.selectRow(swiftRow.id)
        let sessionID = try #require(fixture.model.detailSessionID)
        let topicID = try #require(fixture.model.detailTopicID)
        #expect(fixture.model.shownTopic()?.id == topicID)
        let choices = try #require(fixture.model.topicChoices(excluding: [topicID]))
        let target = try #require(choices.first)
        fixture.model.setTopicFilter(id: topicID)
        fixture.model.mergeTopic(topicID, into: target.id)
        #expect(fixture.model.topicFilterID == nil)
        #expect(!fixture.model.topicFilterChoices.contains { $0.id == topicID })
        // The entry now belongs to the topic it was merged into.
        fixture.model.selectRow(
            try #require(fixture.model.rows.first { $0.row.title.contains("swift") }).id)
        #expect(fixture.model.detailTopicID == target.id)
        #expect(fixture.model.detailSessionID == sessionID)
    }

    @Test func anEntryWithoutATopicSaysSoWhenItsTopicIsAsked() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        fixture.model.selectRow(fixture.model.rows.first?.id)
        #expect(fixture.model.shownTopic() == nil)
        #expect(fixture.model.header.contains("keinem Thema"))
    }

    @Test func anEntityFilterNarrowsTheTopicChoicesAndDropsAnAbsentTopic() throws {
        let fixture = try Fixture()
        try clusteredTopics(fixture)
        fixture.model.open()
        let kube = try #require(
            fixture.model.topicFilterChoices.first { $0.keywords.contains("kubernetes") })
        fixture.model.setTopicFilter(id: kube.id)
        fixture.model.setEntityFilter(EntityFilter(kind: "domain", value: "docs.swift.org"))
        #expect(fixture.model.topicFilterChoices.count == 1)
        #expect(fixture.model.topicFilterID == nil)
    }

    @Test func topicChoicesAreMissingWhenThereIsNoOtherTopic() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins"])
        fixture.model.open()
        #expect(fixture.model.topicChoices(excluding: []) == nil)
        #expect(fixture.model.header.contains("Es gibt kein anderes Thema."))
    }

    @Test func reselectingAnEntryHighlightsItsRowAgain() throws {
        let fixture = try Fixture()
        try fixture.copy(["eins", "zwei"])
        fixture.model.open()
        let target = try #require(fixture.model.rows.first { $0.row.title == "zwei" })
        fixture.model.reselect(contentID: target.row.contentID)
        #expect(fixture.model.selectedRowID == target.id)
        #expect(fixture.model.detail?.contentID == target.row.contentID)
        fixture.model.reselect(contentID: -1)
        #expect(fixture.model.selectedRowID == target.id)
    }

    // MARK: - Paging

    @Test func theFirstPageHoldsTwoHundredEntriesAndTheNextOnesFollowOnScrolling() throws {
        let fixture = try Fixture()
        try fixture.copy((0..<450).map { "entry number \($0)" }, daysAgo: 1)
        fixture.model.open()
        #expect(fixture.model.rows.count == 200)
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 400)
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 450)
        // Nothing is left: asking again changes nothing.
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 450)
        #expect(Set(fixture.model.rows.map(\.row.contentID)).count == 450)
    }

    @Test func aSearchPagesLikeTheOverview() throws {
        let fixture = try Fixture()
        try fixture.copy((0..<250).map { "needle \($0)" } + ["other"], daysAgo: 1)
        fixture.model.open()
        fixture.model.setQuery("needle")
        #expect(fixture.model.rows.count == 200)
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 250)
        #expect(fixture.model.rows.allSatisfy { $0.row.title.hasPrefix("needle") })
    }

    @Test func loadingMoreKeepsTheSelectedRow() throws {
        let fixture = try Fixture()
        try fixture.copy((0..<300).map { "entry number \($0)" }, daysAgo: 1)
        fixture.model.open()
        let selected = try #require(fixture.model.rows.first)
        fixture.model.selectRow(selected.id)
        fixture.model.loadMoreEntries()
        #expect(fixture.model.selectedRowID == selected.id)
        #expect(fixture.model.detail?.contentID == selected.row.contentID)
    }

    @Test func aShortListIsNotAskedForMore() throws {
        let fixture = try Fixture()
        try fixture.copy(["one", "two"], daysAgo: 1)
        fixture.model.open()
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 2)
    }

    // MARK: - Refreshing a list of several pages

    @Test func aRefreshKeepsTheLoadedPagesAndTheSelectionBeyondTheFirstPage() throws {
        let fixture = try Fixture()
        try fixture.copyOneDay(450)
        fixture.model.open()
        fixture.model.loadMoreEntries()
        fixture.model.loadMoreEntries()
        let selected = try #require(fixture.model.rows.dropFirst(300).first)
        fixture.model.selectRow(selected.id)
        let detail = try #require(fixture.model.detail)

        try fixture.copy(["fresh"])
        #expect(fixture.model.refreshIfChanged())

        #expect(fixture.model.rows.count == 451)
        #expect(fixture.model.searchRowLimit == 600)
        #expect(fixture.model.entriesExhausted)
        #expect(fixture.model.selectedRowID == selected.id + 1)
        #expect(fixture.model.selectedRow?.row.contentID == selected.row.contentID)
        #expect(fixture.model.detail?.contentID == detail.contentID)
        #expect(fixture.model.detail?.text == detail.text)
        // Rows past the first page still carry their entity.
        #expect(fixture.model.rows.last?.row.entity?.kindName == "Repo")
    }

    @Test func aSelectionThatSlidesPastTheLoadedPagesStaysAndPagingGoesOn() throws {
        let fixture = try Fixture()
        try fixture.copyOneDay(450)
        fixture.model.open()
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 400)
        let selected = try #require(fixture.model.rows.last)
        fixture.model.selectRow(selected.id)

        try fixture.copy(["fresh"])
        #expect(fixture.model.refreshIfChanged())

        #expect(fixture.model.selectedRowID == selected.id + 1)
        #expect(fixture.model.selectedRow?.row.contentID == selected.row.contentID)
        #expect(fixture.model.detail?.contentID == selected.row.contentID)
        fixture.model.loadMoreEntries()
        #expect(fixture.model.entriesExhausted)
        #expect(fixture.model.rows.map(\.id) == Array(0..<451))
        #expect(Set(fixture.model.rows.map(\.row.contentID)).count == 451)
    }

    @Test func refreshingASearchKeepsTheLoadedHitsAndTheSelection() throws {
        let fixture = try Fixture()
        try fixture.copyOneDay(250)
        fixture.model.open()
        fixture.model.setQuery("entry")
        fixture.model.loadMoreEntries()
        #expect(fixture.model.rows.count == 249)
        let before = fixture.model.rows
        let selected = try #require(before.dropFirst(220).first)
        fixture.model.selectRow(selected.id)

        fixture.model.refreshKeepingView()

        #expect(fixture.model.rows == before)
        #expect(fixture.model.selectedRowID == selected.id)
        #expect(fixture.model.detail?.contentID == selected.row.contentID)
    }

    @Test func aNewSearchOrFilterStartsAtTheFirstPageAfterARefresh() throws {
        let fixture = try Fixture()
        try fixture.copyOneDay(450)
        fixture.model.open()
        let day = try #require(fixture.model.dayChoices.first).day
        let reloads: [() -> Void] = [
            { fixture.model.setQuery("entry") },
            { fixture.model.setDayFilter(day) },
            { fixture.model.open() },
        ]
        for reload in reloads {
            fixture.model.loadMoreEntries()
            fixture.model.refreshKeepingView()
            #expect(fixture.model.rows.count == 400)
            reload()
            #expect(fixture.model.rows.count == 200)
            #expect(fixture.model.searchRowLimit == 200)
            #expect(!fixture.model.entriesExhausted)
        }
    }

    @Test func aSelectedEntryDeletedElsewhereClearsTheSelectionAndKeepsThePages() throws {
        let fixture = try Fixture()
        try fixture.copyOneDay(450)
        fixture.model.open()
        fixture.model.loadMoreEntries()
        let selected = try #require(fixture.model.rows.dropFirst(300).first)
        fixture.model.selectRow(selected.id)

        #expect(
            try ItemActions(database: fixture.database).delete(contentID: selected.row.contentID))
        #expect(fixture.model.refreshIfChanged())

        #expect(fixture.model.rows.count == 400)
        #expect(fixture.model.searchRowLimit == 400)
        #expect(!fixture.model.entriesExhausted)
        #expect(!fixture.model.rows.contains { $0.row.contentID == selected.row.contentID })
        #expect(fixture.model.selectedRowID == nil)
        #expect(fixture.model.detail == nil)
    }
}
