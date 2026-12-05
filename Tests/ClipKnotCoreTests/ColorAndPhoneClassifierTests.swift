import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ColorAndPhoneClassifierTests {
    @Test(arguments: [
        "#BF5AF2", "#bf5af2", "#fff", "#FFFA", "#BF5AF2CC", "rgb(191, 90, 242)",
        "rgba(191,90,242,0.5)", "RGB(191 90 242 / 50%)", "hsl(277, 87%, 65%)",
        "hsla(277deg, 87%, 65%, 0.8)", "hsl(277 87% 65%)",
    ])
    func recognizesColors(sample: String) {
        #expect(ContentClassifier.classify(sample) == .color)
    }

    @Test(arguments: [
        "#123", "#1234", "#12345", "#BF5AF", "#GGGGGG", "#BF5AF2 is purple", "BF5AF2",
        "rgb(1, 2)", "rgb(a, b, c)", "rgb(1, 2, 3) and more", "hsl()", "#BF5AF2\n#000000",
        "#1234567",
    ])
    func rejectsNonColors(sample: String) {
        #expect(ContentClassifier.classify(sample) != .color, "\(sample)")
    }

    @Test(arguments: [
        "+41 79 123 45 67", "+41791234567", "+49 30 123456", "+49 (0)30 123456",
        "+1 (555) 123-4567", "+1-555-123-4567", "+44 20 7946 0958", "0041 79 123 45 67",
        "079 123 45 67", "044 123 45 67", "030 123456", "030/123456", "0171-1234567",
        "(030) 123456", "+41.79.123.45.67", "0799115566", "0791234567", "0441234567",
        "03012345678",
    ])
    func recognizesPhoneNumbers(sample: String) {
        #expect(ContentClassifier.classify(sample) == .phone)
    }

    @Test(arguments: [
        "1234567890", "123456", "012345678", "0123456789012", "00", "2024-01-15", "01.02.2024",
        "01/02/2024",
        "1.2.3", "10.0.0.5", "127.0.0.1", "123 456 789", "1,234,567.50", "1'234'567",
        "a1b2c3d", "da39a3ee5e6b4b0d3255bfef95601890afd80709",
        "0123456789abcdef0123456789abcdef", "20240115123456", "+41", "+4179", "+41 79",
        "+1234567890123456789", "0 1 2", "Call 079 123 45 67", "079 123 45 67 ext",
        "+41 79 123--45",
        "+41 79 123 45 67\n+41 79 123 45 68", "12 34 56 78 90",
    ])
    func rejectsNonPhoneNumbers(sample: String) {
        #expect(ContentClassifier.classify(sample) != .phone, "\(sample)")
    }

    @Test func digitRunsWithoutALeadingZeroStayNumbers() {
        #expect(ContentClassifier.classify("1234567890") == .number)
        #expect(ContentClassifier.classify("012345678") == .number)
    }

    @Test func longDigitRunsAreFastToReject() {
        let sample = "+" + String(repeating: "1 ", count: 15) + "x"
        let start = Date()
        _ = ContentClassifier.classify(sample)
        #expect(Date().timeIntervalSince(start) < PerformanceBudget.limit(0.5))
    }

    @Test func newKindsAreStoredAsPlainText() {
        #expect(ContentKind.color.rawValue == "color")
        #expect(ContentKind.phone.rawValue == "phone")
        #expect(ClipboardRow.symbolName(for: "color") == "paintpalette")
        #expect(ClipboardRow.symbolName(for: "phone") == "phone")
    }
}

@Suite struct ColorAndPhoneStorageTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let search: SearchService

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            search = SearchService(database: database)
        }
    }

    @Test func storedColorsAndPhonesAreFilterableByKind() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "#BF5AF2")
        _ = try fixture.store.record(text: "+41 79 123 45 67")
        _ = try fixture.store.record(text: "#BF5AF2 palette note")

        let colors = try fixture.search.search("", filter: SearchFilter(kind: "color"))
        let phones = try fixture.search.search("", filter: SearchFilter(kind: "phone"))
        let withoutColors = try fixture.search.search(
            "", filter: SearchFilter(excludedKind: "color"))

        #expect(colors.map(\.text) == ["#BF5AF2"])
        #expect(phones.map(\.text) == ["+41 79 123 45 67"])
        #expect(!withoutColors.map(\.text).contains("#BF5AF2"))
    }

    @Test func pasteboardColorTypeMakesPlainTextAColor() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let pipeline = CapturePipeline(store: fixture.store)
        let types: Set<String> = [PasteboardSnapshot.colorType, "public.utf8-plain-text"]

        _ = try pipeline.process(
            PasteboardSnapshot(changeCount: 1, types: types, text: "Lila Akzent"),
            source: CopyContext())
        _ = try pipeline.process(
            PasteboardSnapshot(changeCount: 2, types: types, colorHex: "#BF5AF2"),
            source: CopyContext())
        _ = try pipeline.process(
            PasteboardSnapshot(changeCount: 3, types: types, text: "+41 79 123 45 67"),
            source: CopyContext())

        let kinds = try fixture.database.read {
            try $0.query("SELECT text, kind FROM contents ORDER BY id") { ($0.text(0), $0.text(1)) }
        }
        #expect(kinds.map(\.0) == ["Lila Akzent", "#BF5AF2", "+41 79 123 45 67"])
        #expect(kinds.map(\.1) == ["color", "color", "phone"])
    }

    @Test func secretsKeepPriorityOverColorType() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let pipeline = CapturePipeline(store: fixture.store)
        let secret = "ghp_" + String(repeating: "a1B2", count: 9)

        let outcome = try pipeline.process(
            PasteboardSnapshot(
                changeCount: 1, types: [PasteboardSnapshot.colorType], text: secret),
            source: CopyContext())

        guard case .skipped(.secret) = outcome else {
            Issue.record("expected the secret to be skipped, got \(outcome)")
            return
        }
    }
}
