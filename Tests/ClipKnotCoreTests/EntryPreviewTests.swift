import AppKit
import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct EntryPreviewTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func hit(text: String, kind: String) -> SearchHit {
        SearchHit(
            contentID: 7, text: text, kind: kind, lastCopiedAt: now, occurrenceCount: 1,
            lastAppName: nil, lastWindowTitle: nil, lastURL: nil)
    }

    private func pngData(width: Int, height: Int) throws -> Data {
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    // MARK: - Colours

    @Test(arguments: [
        ("#FF8800", "#FF8800"), ("#f80", "#FF8800"), ("#ff880080", "#FF880080"),
        ("#f808", "#FF880088"), ("  #0a0b0c \n", "#0A0B0C"),
        ("rgb(255, 136, 0)", "#FF8800"), ("rgb(255 136 0)", "#FF8800"),
        ("rgba(255, 136, 0, 1)", "#FF8800"), ("rgb(100%, 0%, 0%)", "#FF0000"),
        ("hsl(0, 100%, 50%)", "#FF0000"), ("hsl(120deg 100% 50%)", "#00FF00"),
        ("hsla(240, 100%, 50%, 0.5)", "#0000FF80"),
    ])
    func colourTextBecomesAHexValue(text: String, hex: String) throws {
        #expect(try #require(ColorSwatch(parsing: text)).hex == hex)
    }

    @Test(arguments: [
        "", "#", "#12", "#12345", "#GGGGGG", "red", "rgb(1,2)", "rgb(a,b,c)", "hsl()",
    ])
    func textThatIsNoColourHasNoSwatch(text: String) {
        #expect(ColorSwatch(parsing: text) == nil)
    }

    @Test func outOfRangeChannelsAreClamped() throws {
        let swatch = try #require(ColorSwatch(parsing: "rgb(300, -5, 0)"))
        #expect(swatch.hex == "#FF0000")
    }

    // MARK: - Rows

    @Test func aColourRowShowsTheSwatchAndTheHexValue() throws {
        let row = PaletteRow(hit: hit(text: "rgb(255, 136, 0)", kind: "color"), now: now)
        #expect(row.preview == .color(try #require(ColorSwatch(parsing: "#FF8800"))))
        #expect(row.subtitle.contains("Farbe · #FF8800"))
        let clipboard = ClipboardRow(
            hit: hit(text: "#f80", kind: "color"), format: ClipboardFormat(now: now))
        #expect(clipboard.preview.colorHex == "#FF8800")
        #expect(clipboard.subtitle.contains("#FF8800"))
    }

    @Test func anImageRowAsksForAThumbnail() {
        #expect(PaletteRow(hit: hit(text: "Bild PNG", kind: "image"), now: now).preview == .image)
        #expect(
            ClipboardRow(
                hit: hit(text: "Bild PNG", kind: "image"), format: ClipboardFormat(now: now)
            )
            .preview == .image)
    }

    @Test func otherEntriesHaveNoPreview() {
        #expect(PaletteRow(hit: hit(text: "hello", kind: "text"), now: now).preview == .none)
        #expect(EntryPreview(kind: "color", text: "not a colour") == .none)
        #expect(EntryPreview(kind: "unknown", text: "#fff") == .none)
    }

    @Test func aSuggestedRowKeepsItsPreview() {
        let row = PaletteRow(hit: hit(text: "#fff", kind: "color"), now: now)
        #expect(row.suggested(because: []).preview == row.preview)
    }

    @Test func clipboardRowKeepsItsPreviewAfterPinning() {
        let row = ClipboardRow(
            hit: hit(text: "#fff", kind: "color"), format: ClipboardFormat(now: now))
        #expect(row.with(isPinned: true, isStarred: false).preview == row.preview)
    }

    // MARK: - Thumbnails

    @Test func theThumbnailKeepsTheOriginalPixelSizeAndIsScaledDown() throws {
        let data = try pngData(width: 400, height: 200)
        let thumbnail = try #require(ImageThumbnailer.thumbnail(of: data, maxPixel: 100))
        #expect(thumbnail.originalSize == PixelSize(width: 400, height: 200))
        #expect(thumbnail.originalSize.label == "400 × 200 px")
        #expect(thumbnail.image.width == 100)
        #expect(thumbnail.image.height == 50)
    }

    @Test func aSmallImageIsNotEnlarged() throws {
        let data = try pngData(width: 20, height: 10)
        let thumbnail = try #require(ImageThumbnailer.thumbnail(of: data, maxPixel: 100))
        #expect(thumbnail.image.width == 20)
    }

    @Test func bytesThatAreNoImageGiveNothing() {
        let data = Data([1, 2, 3, 4])
        #expect(ImageThumbnailer.pixelSize(of: data) == nil)
        #expect(ImageThumbnailer.thumbnail(of: data, maxPixel: 50) == nil)
    }

    @Test func theCacheLoadsAnImageOnceAndServesItAgain() async throws {
        let data = try pngData(width: 64, height: 64)
        let cache = ThumbnailCache()
        let loads = LoadCounter()
        #expect(cache.cached(contentID: 1, maxPixel: 32) == nil)
        let first = await cache.thumbnail(contentID: 1, maxPixel: 32) {
            loads.increment()
            return data
        }
        let second = await cache.thumbnail(contentID: 1, maxPixel: 32) {
            loads.increment()
            return data
        }
        #expect(first != nil)
        #expect(second != nil)
        #expect(loads.value == 1)
        #expect(cache.cached(contentID: 1, maxPixel: 32) != nil)
    }

    @Test func theCacheGivesNothingWhenTheImageCannotBeRead() async {
        let cache = ThumbnailCache()
        let missing = await cache.thumbnail(contentID: 2, maxPixel: 32) { nil }
        let broken = await cache.thumbnail(contentID: 3, maxPixel: 32) { Data([9, 9]) }
        #expect(missing == nil)
        #expect(broken == nil)
    }

    @Test func theCacheForgetsTheOldestThumbnailAtCapacity() async throws {
        let data = try pngData(width: 8, height: 8)
        let cache = ThumbnailCache(capacity: 2)
        for id in 1...3 as ClosedRange<Int64> {
            _ = await cache.thumbnail(contentID: id, maxPixel: 8) { data }
        }
        #expect(cache.cached(contentID: 1, maxPixel: 8) == nil)
        #expect(cache.cached(contentID: 3, maxPixel: 8) != nil)
    }
}

private final class LoadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
