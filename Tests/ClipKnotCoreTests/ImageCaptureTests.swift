import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ImageCaptureTests {
    private let editor = CopyContext(appBundleID: "com.example.preview", appName: "Preview")
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let pipeline: CapturePipeline

        init(limits: CaptureLimits = CaptureLimits()) throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            pipeline = CapturePipeline(store: store, limits: limits)
        }
    }

    private func png(_ bytes: Int, seed: UInt8 = 1) -> PasteboardImage {
        let header: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let body = [UInt8](repeating: seed, count: max(bytes - header.count, 0))
        return PasteboardImage(data: Data(header + body), format: .png)
    }

    private func snapshot(_ image: PasteboardImage, count: Int = 1, text: String? = nil)
        -> PasteboardSnapshot
    {
        PasteboardSnapshot(
            changeCount: count, types: ["public.png"], text: text, image: image)
    }

    @Test func capturesPNGAndTIFFWithAppContext() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let tiff = PasteboardImage(data: Data(repeating: 7, count: 300), format: .tiff)

        _ = try fixture.pipeline.process(snapshot(png(200)), source: editor, at: base)
        _ = try fixture.pipeline.process(snapshot(tiff, count: 2), source: editor, at: base)

        let rows = try fixture.database.read {
            try $0.query(
                """
                SELECT c.kind, c.text, e.app_bundle_id, e.app_name FROM contents c
                JOIN copy_events e ON e.content_id = c.id ORDER BY c.id
                """
            ) { ($0.text(0), $0.text(1), $0.text(2), $0.text(3)) }
        }
        #expect(rows.map(\.0) == ["image", "image"])
        #expect(rows[0].1.hasPrefix("Bild PNG, 200 B"))
        #expect(rows[1].1.hasPrefix("Bild TIFF, 300 B"))
        #expect(rows.map(\.2) == ["com.example.preview", "com.example.preview"])
        #expect(rows.map(\.3) == ["Preview", "Preview"])
    }

    @Test func storesTheBytesAndNeverInTheClear() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let image = png(4_000, seed: 0xAB)

        guard
            case .recorded(let copy) = try fixture.pipeline.process(
                snapshot(image), source: editor, at: base)
        else {
            Issue.record("expected the image to be recorded")
            return
        }

        #expect(try fixture.store.imageData(contentID: copy.contentID) == image.data)
        let raw = try Data(contentsOf: URL(fileURLWithPath: fixture.temp.path))
        #expect(raw.range(of: Data(repeating: 0xAB, count: 64)) == nil)
    }

    @Test func sameImageCountsAsDuplicate() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let image = png(500)

        let first = try fixture.pipeline.process(snapshot(image), source: editor, at: base)
        let second = try fixture.pipeline.process(
            snapshot(image, count: 2), source: editor, at: base.addingTimeInterval(5))
        let other = try fixture.pipeline.process(
            snapshot(png(500, seed: 2), count: 3), source: editor, at: base.addingTimeInterval(9))

        guard case .recorded(let a) = first, case .recorded(let b) = second,
            case .recorded(let c) = other
        else {
            Issue.record("expected three recorded copies")
            return
        }
        #expect(a.isNewContent)
        #expect(!b.isNewContent)
        #expect(a.contentID == b.contentID)
        #expect(c.contentID != a.contentID)
        #expect(try fixture.store.occurrenceCount(contentID: a.contentID) == 2)
    }

    @Test func imageTooLargeIsSkipped() throws {
        let fixture = try Fixture(limits: CaptureLimits(maximumImageBytes: 1_000))

        let big = try fixture.pipeline.process(snapshot(png(1_001)), source: editor, at: base)
        let fits = try fixture.pipeline.process(
            snapshot(png(1_000), count: 2), source: editor, at: base)
        defer { fixture.temp.remove() }

        #expect(big == .skipped(.imageTooLarge))
        guard case .recorded = fits else {
            Issue.record("expected an image at the limit to be recorded")
            return
        }
        let count = try fixture.database.read {
            try $0.query("SELECT count(*) FROM contents") { $0.int(0) }.first
        }
        #expect(count == 1)
    }

    @Test func textTakesPriorityOverAnImage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        _ = try fixture.pipeline.process(
            snapshot(png(100), text: "caption text"), source: editor, at: base)

        let kinds = try fixture.database.read {
            try $0.query("SELECT kind, image_data IS NULL FROM contents") {
                ($0.text(0), $0.int(1))
            }
        }
        #expect(kinds.map(\.0) == ["text"])
        #expect(kinds.map(\.1) == [1])
    }

    @Test func pausedCaptureSkipsImages() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.pipeline.control.setPaused(true)

        let outcome = try fixture.pipeline.process(snapshot(png(100)), source: editor, at: base)

        #expect(outcome == .skipped(.paused))
    }

    @Test func imagesAreFoundByTypeAndLabelledAsImage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.pipeline.process(snapshot(png(100)), source: editor, at: base)
        _ = try fixture.store.record(text: "plain note", copiedAt: base)

        let search = SearchService(database: fixture.database)
        let images = try search.search("", filter: SearchFilter(kind: "image"))

        #expect(images.count == 1)
        #expect(PaletteRow.typeName("image") == "Bild")
        #expect(ClipboardRow.symbolName(for: "image") == "photo")
    }

    @Test func imageSizeLimitIsSavedAndClamped() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        let limits = try CaptureLimits(settings: settings)
        #expect(limits.maximumImageBytes == CaptureConfiguration.defaultMaximumImageBytes)

        try limits.setMaximumImageBytes(5_000_000)
        #expect(try CaptureLimits(settings: settings).maximumImageBytes == 5_000_000)

        try limits.setMaximumImageBytes(0)
        #expect(limits.maximumImageBytes == 1)
    }
}
