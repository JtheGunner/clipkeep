import AppKit
import Foundation
import Testing

@testable import ClipKnotCore

private struct RecognitionFailure: Error {}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value { lock.withLock { stored } }

    func withValue(_ change: (inout Value) -> Void) { lock.withLock { change(&stored) } }
}

private final class StubRecognizer: TextRecognizing, @unchecked Sendable {
    private let lock = NSLock()
    private var recognized = 0
    var lines: [String]
    var error: Error?
    /// Runs while the recognition is "in progress", to change the world under the indexer.
    var onRecognize: (() -> Void)?

    init(lines: [String] = []) { self.lines = lines }

    var calls: Int { lock.withLock { recognized } }

    func recognizeLines(in image: PasteboardImage) throws -> [String] {
        lock.withLock { recognized += 1 }
        onRecognize?()
        if let error { throw error }
        return lines
    }
}

@Suite struct ImageTextGuardTests {
    private let guardrail = ImageTextGuard()

    @Test func plainTextIsAllowedInReadingOrder() {
        let verdict = guardrail.evaluate(lines: ["Invoice 4711", "Total due 129.50 CHF"])

        #expect(verdict == .allowed("Invoice 4711\nTotal due 129.50 CHF"))
    }

    @Test func nothingRecognisedIsAllowedAsEmptyText() {
        #expect(guardrail.evaluate(lines: []) == .allowed(""))
        #expect(guardrail.evaluate(lines: ["  ", ""]) == .allowed(""))
    }

    @Test func numbersAndShortCodesAreNotMistakenForSecrets() {
        let lines = ["Order A1B2 shipped", "Tracking 123456789", "Meeting at 10:30, room 4b"]

        #expect(guardrail.evaluate(lines: lines) == .allowed(lines.joined(separator: "\n")))
    }

    @Test func aSecretOnOneLineWithholdsTheText() {
        let lines = ["Deploy notes", "key: sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWX"]

        #expect(guardrail.evaluate(lines: lines) == .withheld)
    }

    @Test func aSecretSplitAcrossTwoLinesIsWithheld() {
        let lines = ["sk-ant-api03-ABCDEFGHIJ", "KLMNOPQRST12345"]

        #expect(guardrail.evaluate(lines: lines) == .withheld)
    }

    @Test func aSecretWithASpaceInsideIsWithheld() {
        #expect(guardrail.evaluate(lines: ["sk-ant-api03-ABCDEFGHIJ KLMNOPQRST12345"]) == .withheld)
    }

    @Test func aSecretWithDashLookAlikesIsWithheld() {
        #expect(guardrail.evaluate(lines: ["sk–ant–api03–ABCDEFGHIJKLMNOPQRST12345"]) == .withheld)
    }

    @Test func aPasswordLabelWithADistantValueIsWithheld() {
        let lines = ["Password", "Name", "Email", "Hunter2Hunter2"]

        #expect(guardrail.evaluate(lines: lines) == .withheld)
    }

    @Test func aLongMixedTokenIsWithheld() {
        #expect(guardrail.evaluate(lines: ["a1B2c3D4e5F6g7H8i9J0k1L2"]) == .withheld)
    }

    @Test func aMatchingIgnoreRuleWithholdsTheText() {
        let guardrail = ImageTextGuard(matchesIgnoreRule: { $0.contains("internal") })

        #expect(guardrail.evaluate(lines: ["internal roadmap"]) == .withheld)
        #expect(guardrail.evaluate(lines: ["public roadmap"]) == .allowed("public roadmap"))
    }
}

@Suite struct ImageTextControlTests {
    @Test func recognitionIsOnUnlessSwitchedOffAndTheChoiceIsKept() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        let control = try ImageTextControl(settings: settings)
        #expect(control.isEnabled)

        try control.setEnabled(false)

        #expect(!control.isEnabled)
        #expect(try !ImageTextControl(settings: settings).isEnabled)
    }

    @Test func everyChangeStartsANewGeneration() {
        let control = ImageTextControl()
        let first = control.generation

        try? control.setEnabled(false)

        #expect(control.generation != first)
    }

    @Test func aCorruptSettingThrows() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("maybe", for: "ocr.enabled")

        #expect(throws: CaptureControlError.self) { try ImageTextControl(settings: settings) }
    }
}

@Suite struct ImageTextIndexerTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let recognizer: StubRecognizer
        let control: ImageTextControl
        let indexer: ImageTextIndexer

        init(
            lines: [String] = ["Invoice 4711", "Total due 129.50 CHF"],
            matchesIgnoreRule: @escaping @Sendable (String) -> Bool = { _ in false }
        ) throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            recognizer = StubRecognizer(lines: lines)
            control = ImageTextControl()
            indexer = ImageTextIndexer(
                database: database, recognizer: recognizer, control: control,
                textGuard: ImageTextGuard(matchesIgnoreRule: matchesIgnoreRule))
        }

        func record(seed: UInt8 = 1) throws -> Int64 {
            let header: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
            let image = PasteboardImage(
                data: Data(header + [UInt8](repeating: seed, count: 64)), format: .png)
            return try store.recordImage(image, copiedAt: Date()).contentID
        }

        func search(_ text: String) throws -> [SearchHit] {
            try SearchService(database: database).search(text, filter: SearchFilter())
        }

        func detail(_ id: Int64) throws -> EntryDetail? {
            try ClipboardBrowser(database: database).detail(contentID: id)
        }
    }

    @Test func recognisedTextBecomesSearchableAndIsMarkedAsFromTheImage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()

        let state = try fixture.indexer.index(contentID: id)

        #expect(state == .done)
        let hits = try fixture.search("invoice")
        #expect(hits.map(\.contentID) == [id])
        #expect(hits.first?.hasImageText == true)
        #expect(try fixture.detail(id)?.imageText == "Invoice 4711\nTotal due 129.50 CHF")
        #expect(PaletteRow(hit: try #require(hits.first)).subtitle.contains("Text aus Bild"))
    }

    @Test func theLabelStaysSearchableAfterRecognition() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.indexer.index(contentID: id)

        #expect(try fixture.search("bild png").map(\.contentID) == [id])
        #expect(try fixture.detail(id)?.text.hasPrefix("Bild PNG") == true)
    }

    @Test func aSecretInTheImageStoresNothingAndIsNotSearchable() throws {
        let fixture = try Fixture(lines: ["token", "sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWX"])
        defer { fixture.temp.remove() }
        let id = try fixture.record()

        let state = try fixture.indexer.index(contentID: id)

        #expect(state == .withheld)
        #expect(try fixture.search("ABCDEFGHIJKLMNOP").isEmpty)
        #expect(try fixture.search("token").isEmpty)
        let detail = try #require(try fixture.detail(id))
        #expect(detail.imageText == nil)
        #expect(detail.imageTextWithheld)
    }

    @Test func anIgnoreRuleOfTheUserWithholdsTheText() throws {
        let fixture = try Fixture(
            lines: ["internal roadmap"], matchesIgnoreRule: { $0.contains("internal") })
        defer { fixture.temp.remove() }
        let id = try fixture.record()

        #expect(try fixture.indexer.index(contentID: id) == .withheld)
        #expect(try fixture.search("roadmap").isEmpty)
    }

    @Test func anImageIsRecognisedOnlyOnce() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()

        try fixture.indexer.index(contentID: id)
        let second = try fixture.indexer.index(contentID: id)

        #expect(second == nil)
        #expect(fixture.recognizer.calls == 1)
    }

    @Test func nothingHappensWhileRecognitionIsOff() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.control.setEnabled(false)

        #expect(try fixture.indexer.index(contentID: id) == nil)
        #expect(try fixture.indexer.indexPending() == 0)
        #expect(fixture.recognizer.calls == 0)
    }

    @Test func aFailingRecognitionIsRetriedAFewTimesThenGivenUp() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        fixture.recognizer.error = RecognitionFailure()
        let id = try fixture.record()

        for _ in 0..<(ImageTextIndexer.maximumAttempts + 2) {
            _ = try fixture.indexer.indexPending()
        }

        #expect(fixture.recognizer.calls == ImageTextIndexer.maximumAttempts)
        #expect(try fixture.search("invoice").isEmpty)
        // A later success on the same image is still possible after a reset, not before.
        fixture.recognizer.error = nil
        #expect(try fixture.indexer.index(contentID: id) == nil)
    }

    @Test func storedBytesThatAreNoImageAreGivenUpAndTheBackfillEnds() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.database.write {
            try $0.execute(
                "UPDATE contents SET image_data = ? WHERE id = ?",
                [.blob(Data("not an image".utf8)), .int(id)])
        }
        let worker = ImageTextWorker(indexer: fixture.indexer, batchSize: 2)

        worker.startBackfill(after: .zero)
        worker.waitUntilIdle()

        #expect(fixture.recognizer.calls == 0)
        #expect(try fixture.indexer.indexPending() == 0)
    }

    @Test func theAttemptIsCountedBeforeRecognitionStarts() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        let attemptsDuringRecognition = Locked<Int64?>(nil)
        fixture.recognizer.onRecognize = {
            attemptsDuringRecognition.withValue {
                $0 = try? fixture.database.read {
                    try $0.query(
                        "SELECT image_text_attempts FROM contents WHERE id = ?", [.int(id)]
                    ) { $0.int(0) }.first
                }
            }
        }

        try fixture.indexer.index(contentID: id)

        #expect(attemptsDuringRecognition.value == 1)
    }

    @Test func aCrashDuringRecognitionStillUsesUpTheAttempts() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.database.write {
            try $0.execute(
                "UPDATE contents SET image_text_state = 3, image_text_attempts = ? WHERE id = ?",
                [.int(Int64(ImageTextIndexer.maximumAttempts)), .int(id)])
        }

        #expect(try fixture.indexer.index(contentID: id) == nil)
        #expect(fixture.recognizer.calls == 0)
    }

    @Test func textLeftBehindWhileRecognitionIsOffIsClearedAtTheNextStart() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.indexer.index(contentID: id)
        try fixture.control.setEnabled(false)

        try fixture.indexer.clearIfDisabled()

        #expect(try fixture.search("invoice").isEmpty)
        #expect(try fixture.detail(id)?.imageText == nil)
    }

    @Test func aReusedIDNeverReceivesTheTextOfTheDeletedImage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record(seed: 1)
        var replacement: Int64?
        fixture.recognizer.onRecognize = {
            try? fixture.database.write {
                try $0.execute("DELETE FROM contents WHERE id = ?", [.int(id)])
            }
            replacement = try? fixture.record(seed: 2)
        }

        try fixture.indexer.index(contentID: id)

        #expect(replacement == id)
        #expect(try fixture.search("invoice").isEmpty)
        #expect(try fixture.detail(id)?.imageText == nil)
    }

    @Test func switchingOffClearsTheStoredTextAndSwitchingOnBringsItBack() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.indexer.index(contentID: id)
        #expect(try fixture.search("invoice").count == 1)

        try fixture.indexer.setEnabled(false)

        #expect(try fixture.search("invoice").isEmpty)
        #expect(try fixture.detail(id)?.imageText == nil)
        #expect(try fixture.search("bild png").map(\.contentID) == [id])

        try fixture.indexer.setEnabled(true)
        try fixture.indexer.indexPending()

        #expect(try fixture.search("invoice").map(\.contentID) == [id])
    }

    @Test func switchingOffDuringRecognitionDiscardsTheResult() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        fixture.recognizer.onRecognize = { try? fixture.indexer.setEnabled(false) }

        #expect(try fixture.indexer.index(contentID: id) == nil)

        #expect(try fixture.search("invoice").isEmpty)
        #expect(try fixture.detail(id)?.imageText == nil)
    }

    @Test func pendingImagesAreProcessedAndDeletedOnesAreSkipped() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let kept = try fixture.record(seed: 1)
        let removed = try fixture.record(seed: 2)
        try fixture.database.write {
            try $0.execute(
                "UPDATE contents SET deleted_at = 1 WHERE id = ?", [.int(removed)])
        }

        #expect(try fixture.indexer.indexPending() == 1)
        #expect(fixture.recognizer.calls == 1)
        #expect(try fixture.search("invoice").map(\.contentID) == [kept])
    }

    @Test func deletingTheImageRemovesItsTextFromTheIndex() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        try fixture.indexer.index(contentID: id)

        try fixture.database.write {
            try $0.execute("DELETE FROM contents WHERE id = ?", [.int(id)])
        }

        #expect(try fixture.search("invoice").isEmpty)
    }

    @Test func textEntriesAreNeverRecognised() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "plain note").contentID

        #expect(try fixture.indexer.index(contentID: id) == nil)
        #expect(try fixture.indexer.indexPending() == 0)
        #expect(fixture.recognizer.calls == 0)
    }

    @Test func imagesStoredBeforeTheMigrationAreRecognisedAfterIt() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        try Migrator(migrations: Schema.migrations.filter { $0.version < 20 }).migrate(database)
        try database.write {
            try $0.execute(
                """
                INSERT INTO contents (hash, normalized_hash, text, search_text, kind, first_seen_at,
                    last_copied_at, simhash, image_data)
                VALUES ('h', 'h', 'Bild PNG, 1 KB (h)', 'bild png, 1 kb (h)', 'image', 0, 0, 0, ?)
                """,
                [.blob(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]))])
        }
        try Schema.migrator.migrate(database)
        let recognizer = StubRecognizer(lines: ["Quarterly report"])
        let indexer = ImageTextIndexer(
            database: database, recognizer: recognizer, control: ImageTextControl())

        #expect(try indexer.indexPending() == 1)
        #expect(
            try SearchService(database: database).search("quarterly", filter: SearchFilter())
                .count == 1)
    }

    @Test func theWorkerRecognisesScheduledImagesInTheBackground() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record()
        let worker = ImageTextWorker(indexer: fixture.indexer)

        worker.schedule(contentID: id)
        worker.waitUntilIdle()

        #expect(try fixture.search("invoice").map(\.contentID) == [id])
    }

    @Test func theBackfillWorksThroughAllPendingImages() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for seed in 1...5 { _ = try fixture.record(seed: UInt8(seed)) }
        let worker = ImageTextWorker(indexer: fixture.indexer, batchSize: 2)

        worker.startBackfill(after: .zero)
        worker.waitUntilIdle()

        #expect(fixture.recognizer.calls == 5)
    }
}

@Suite struct ImageTextPipelineTests {
    @Test func anImageCaptureFiresTheImageHookAndATextCaptureDoesNot() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = ContentStore(database: try temp.open())
        let recorded = Locked<[RecordedCopy]>([])
        let pipeline = CapturePipeline(
            store: store, onImageRecorded: { copy in recorded.withValue { $0.append(copy) } })
        let header: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let image = PasteboardImage(
            data: Data(header + [UInt8](repeating: 3, count: 32)), format: .png)
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        _ = try pipeline.process(
            PasteboardSnapshot(changeCount: 1, types: ["public.png"], image: image),
            source: CopyContext(), at: now)
        _ = try pipeline.process(
            PasteboardSnapshot(
                changeCount: 2, types: ["public.utf8-plain-text"], text: "hello world"),
            source: CopyContext(), at: now)

        #expect(recorded.value.count == 1)
    }
}

@Suite struct VisionTextRecognizerTests {
    /// A large, clean line of text on a white background, encoded as PNG.
    private func renderedPNG(_ text: String) throws -> PasteboardImage {
        let size = NSSize(width: 900, height: 220)
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSString(string: text).draw(
            at: NSPoint(x: 30, y: 70),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 96, weight: .bold),
                .foregroundColor: NSColor.black,
            ])
        NSGraphicsContext.restoreGraphicsState()
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        return PasteboardImage(data: data, format: .png)
    }

    @Test func aLargeCleanWordIsRead() throws {
        let image = try renderedPNG("Invoice 4711")

        let lines = try VisionTextRecognizer().recognizeLines(in: image)

        #expect(lines.joined(separator: " ").contains("4711"))
    }

    @Test func anImageOverThePixelBudgetIsRefusedWithoutBeingRead() throws {
        let image = try renderedPNG("Invoice 4711")

        #expect(throws: (any Error).self) {
            try VisionTextRecognizer(maximumPixels: 1_000).recognizeLines(in: image)
        }
    }

    @Test func bytesThatAreNoImageThrow() {
        #expect(throws: (any Error).self) {
            try VisionTextRecognizer().recognizeLines(
                in: PasteboardImage(data: Data("not an image".utf8), format: .png))
        }
    }
}
