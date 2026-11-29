import AppKit
import Testing

@testable import ClipKnotCore

@MainActor
private final class RecordingPasteSystem: PasteSystem {
    var isAccessibilityGranted = true
    private(set) var events: [String] = []
    /// Runs when the paste is posted, to look at the pasteboard at that moment.
    var onPaste: (() -> Void)?

    func activate(_ target: PasteTarget) async -> Bool {
        events.append("activate:\(target.processID)")
        return true
    }

    func sendPaste() {
        events.append("paste")
        onPaste?()
    }
}

@MainActor
@Suite struct ImagePasteTests {
    private let target = PasteTarget(processID: 42, bundleID: "com.example.editor")
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private var pngBytes: Data {
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 7, count: 32))
    }

    private var tiffBytes: Data {
        Data([0x49, 0x49, 0x2A, 0x00] + [UInt8](repeating: 9, count: 32))
    }

    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("li.wuermli.clipknot.test.\(UUID().uuidString)"))
    }

    private func coordinator(
        _ pasteboard: NSPasteboard, _ system: RecordingPasteSystem
    ) -> PasteCoordinator {
        PasteCoordinator(
            writer: OwnCopyWriter(pasteboard: pasteboard), system: system, sleep: { _ in })
    }

    // MARK: - Format detection

    @Test func aPNGSignatureIsRecognisedAsPNG() {
        let image = PasteboardImage(detecting: pngBytes)

        #expect(image == PasteboardImage(data: pngBytes, format: .png))
    }

    @Test func bothTIFFByteOrdersAreRecognisedAsTIFF() {
        let littleEndian = Data([0x49, 0x49, 0x2A, 0x00, 1, 2, 3])
        let bigEndian = Data([0x4D, 0x4D, 0x00, 0x2A, 1, 2, 3])

        #expect(PasteboardImage(detecting: littleEndian)?.format == .tiff)
        #expect(PasteboardImage(detecting: bigEndian)?.format == .tiff)
    }

    @Test func unknownOrEmptyBytesAreNoImage() {
        #expect(PasteboardImage(detecting: Data()) == nil)
        #expect(PasteboardImage(detecting: Data("not an image".utf8)) == nil)
    }

    // MARK: - Writing an image

    @Test func aCopiedPNGCarriesItsBytesAndTheOwnCopyMarker() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }

        let copied = OwnCopyWriter(pasteboard: pasteboard)
            .copyImage(PasteboardImage(data: pngBytes, format: .png))

        let types = Set(pasteboard.types?.map(\.rawValue) ?? [])
        #expect(copied)
        #expect(pasteboard.data(forType: .png) == pngBytes)
        #expect(types.contains(OwnCopyWriter.markerType))
        #expect(pasteboard.string(forType: .string) == nil)
    }

    @Test func aCopiedTIFFIsWrittenAsTIFF() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }

        OwnCopyWriter(pasteboard: pasteboard)
            .copyImage(PasteboardImage(data: tiffBytes, format: .tiff))

        #expect(pasteboard.data(forType: .tiff) == tiffBytes)
        #expect(pasteboard.data(forType: .png) == nil)
    }

    @Test func theOwnImageCopyIsNotCapturedAgain() throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        OwnCopyWriter(pasteboard: pasteboard)
            .copyImage(PasteboardImage(data: pngBytes, format: .png))
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = ContentStore(database: try temp.open())
        let pipeline = CapturePipeline(store: store)

        let snapshot = try #require(SystemPasteboard(pasteboard: pasteboard).snapshot())
        let outcome = try pipeline.process(snapshot, source: CopyContext(), at: base)

        #expect(outcome == .skipped(.ownCopy))
    }

    // MARK: - Pasting an image

    @Test func anImageIsPastedWithItsBytesAndNotItsLabel() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let system = RecordingPasteSystem()
        var bytesWhenPasting: Data?
        var textWhenPasting: String?
        system.onPaste = {
            bytesWhenPasting = pasteboard.data(forType: .png)
            textWhenPasting = pasteboard.string(forType: .string)
        }

        let outcome = await coordinator(pasteboard, system)
            .paste(
                .image(PasteboardImage(data: pngBytes, format: .png)), into: target,
                restorePrevious: false)

        #expect(outcome == .pasted)
        #expect(system.events == ["activate:42", "paste"])
        #expect(bytesWhenPasting == pngBytes)
        #expect(textWhenPasting == nil)
    }

    @Test func anImageIsOnlyCopiedWithoutAccessibility() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let system = RecordingPasteSystem()
        system.isAccessibilityGranted = false

        let outcome = await coordinator(pasteboard, system)
            .paste(
                .image(PasteboardImage(data: pngBytes, format: .png)), into: target,
                restorePrevious: false)

        #expect(outcome == .copiedOnly(.accessibilityMissing))
        #expect(pasteboard.data(forType: .png) == pngBytes)
        #expect(system.events.isEmpty)
    }

    @Test func pastingAnImageBringsThePreviousTextBack() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("before", forType: .string)

        await coordinator(pasteboard, RecordingPasteSystem())
            .paste(
                .image(PasteboardImage(data: pngBytes, format: .png)), into: target,
                restorePrevious: true)

        #expect(pasteboard.string(forType: .string) == "before")
        #expect(pasteboard.data(forType: .png) == nil)
    }

    @Test func pastingTextBringsAPreviousImageBack() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(pngBytes, forType: .png)

        await coordinator(pasteboard, RecordingPasteSystem())
            .paste("hello", into: target, restorePrevious: true)

        #expect(pasteboard.data(forType: .png) == pngBytes)
        #expect(pasteboard.string(forType: .string) == nil)
    }

    // MARK: - Loading a stored image

    @Test func aStoredImageComesBackWithItsBytesAndFormat() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = ContentStore(database: try temp.open())
        let png = try store.recordImage(
            PasteboardImage(data: pngBytes, format: .png), copiedAt: base)
        let tiff = try store.recordImage(
            PasteboardImage(data: tiffBytes, format: .tiff), copiedAt: base)

        #expect(try store.image(contentID: png.contentID)?.format == .png)
        #expect(try store.image(contentID: png.contentID)?.data == pngBytes)
        #expect(try store.image(contentID: tiff.contentID)?.format == .tiff)
    }

    @Test func aTextEntryAnAbsentIDAndUnreadableBytesAreNoImage() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = ContentStore(database: try temp.open())
        let text = try store.record(text: "plain note", copiedAt: base)
        let broken = try store.recordImage(
            PasteboardImage(data: Data("not an image".utf8), format: .png), copiedAt: base)

        #expect(try store.image(contentID: text.contentID) == nil)
        #expect(try store.image(contentID: 9_999) == nil)
        #expect(try store.image(contentID: broken.contentID) == nil)
    }

    // MARK: - The palette row

    @Test func anImageRowIsMarkedAsImageAndATextRowIsNot() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        try store.recordImage(PasteboardImage(data: pngBytes, format: .png), copiedAt: base)
        try store.record(text: "plain note", copiedAt: base)

        let rows = try PaletteSearch(database: database).rows(for: "", now: base)

        #expect(rows.count == 2)
        #expect(rows.filter(\.isImage).count == 1)
        #expect(rows.first { $0.text == "plain note" }?.isImage == false)
    }
}
