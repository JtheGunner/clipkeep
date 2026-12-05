import AppKit
import Foundation
import Testing

@testable import ClipKnotCore

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value { lock.withLock { stored } }

    func withValue(_ change: (inout Value) -> Void) { lock.withLock { change(&stored) } }
}

private let anthropicKey = "sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWX"

private func html(_ body: String) -> [String: Data] {
    ["public.html": Data("<html><body>\(body)</body></html>".utf8)]
}

private func rtf(_ body: String) -> [String: Data] {
    ["public.rtf": Data(("{\\rtf1\\ansi " + body + "}").utf8)]
}

@Suite struct FlavourVettingTests {
    private let vetting = FlavourVetting()

    @Test func ordinaryRichTextIsKept() {
        let flavours = html("<p>Hello <b>world</b></p>").merging(rtf("Hello \\b world\\b0")) {
            a, _ in a
        }

        #expect(vetting.accepted(flavours) == flavours)
    }

    @Test func aGoogleDocsStyleMarkupIsNotMistakenForASecret() {
        let flavours = html(
            "<b id=\"docs-internal-guid-1a2b3c4d-7fff-1234-abcd-0123456789ab\" style=\"font-weight:normal;\"><span style=\"font-size:11pt;font-family:Arial,sans-serif;color:#000000\">Quarterly notes</span></b>"
        )

        #expect(vetting.accepted(flavours) == flavours)
    }

    @Test(arguments: [
        "<p>\(anthropicKey)</p>",
        "<div style=\"display:none\">\(anthropicKey)</div>",
        "<!-- \(anthropicKey) -->",
        "<a href=\"https://example.com/?k=\(anthropicKey)\">link</a>",
        "<p>sk-ant-api03-ABCDEFGHIJ<span>KLMNOPQRSTUVWX</span></p>",
        "<p>sk-ant-api03-ABCDEFGHIJ<b></b>KLMNOPQRSTUVWX</p>",
        "<p>ghp&lowbar;abcdefghijklmnopqrstuvwxyz0123456789</p>",
        "<p>ghp&#95;abcdefghijklmnopqrstuvwxyz0123456789</p>",
        "<p>ghp&#x5F;abcdefghijklmnopqrstuvwxyz0123456789</p>",
        "<a href=\"x?t=&#115;&#107;-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWX\">a</a>",
        "<table><tr><td>name</td><td>AKIAABCDEFGHIJKLMNOP</td></tr></table>",
    ])
    func aSecretAnywhereInHTMLDropsTheFlavour(body: String) {
        #expect(vetting.accepted(html(body)).isEmpty)
    }

    @Test(arguments: [
        "<p>&lt;Zq8vN2mXk4Lp9RtWb7YcD3fGh6JsA1eU&gt;</p>",
        "<p>hi</p><!-- Zq8vN2mXk4Lp9RtWb7YcD3fGh6JsA1eU -->",
        "<p>ghp&#95abcdefghijklmnopqrstuvwxyz0123456789</p>",
    ])
    func aTokenHiddenByEntityOrderOrACommentDropsTheFlavour(body: String) {
        #expect(vetting.accepted(html(body)).isEmpty)
    }

    @Test func anRTFUnicodeEscapeWithoutAFallbackCharacterIsDecodedInFull() {
        let body = "\\uc0 ghp\\u95abcdefghijklmnopqrstuvwxyz0123456789"

        #expect(vetting.accepted(rtf(body)).isEmpty)
    }

    @Test(arguments: ["9223372036854775807", "99999999999999999999", "-5"])
    func aHugeOrNegativeRTFFallbackLengthNeitherCrashesNorHidesTheSecret(length: String) {
        let body = "\\uc\(length) \\u65?ghp_abcdefghijklmnopqrstuvwxyz0123456789"

        // Reaching the assertion at all matters: an overflow would trap the process.
        #expect(vetting.accepted(rtf(body)).isEmpty)
    }

    @Test(arguments: ["-70000", "-2147483648", "-65537", "1114112", "55296", "2147483647"])
    func anOutOfRangeRTFUnicodeValueNeitherCrashesNorHidesTheSecret(value: String) {
        let body = "\\u\(value)?ghp_abcdefghijklmnopqrstuvwxyz0123456789"

        #expect(vetting.accepted(rtf(body)).isEmpty)
    }

    @Test(arguments: [
        String(repeating: "<", count: 999_000),
        String(repeating: "<!--", count: 249_000),
        String(repeating: "&#", count: 499_000),
        String(repeating: "<a ", count: 333_000),
        String(repeating: "-----BEGIN PRIVATE KEY-----", count: 37_000),
        String(repeating: "-----BEGIN RSA PRIVATE KEY----- ", count: 31_000),
        String(repeating: "<p>-----BEGIN PRIVATE KEY-----</p>", count: 29_000),
        String(repeating: "-----BEGIN PRIVATE KEY BLOCK-----", count: 30_000),
    ])
    func hostileHTMLOfTheSizeLimitIsVettedQuickly(body: String) {
        let clock = ContinuousClock()

        let elapsed = clock.measure { _ = vetting.accepted(["public.html": Data(body.utf8)]) }

        #expect(elapsed < .seconds(PerformanceBudget.limit(5)))
    }

    @Test(arguments: [
        String(repeating: "{", count: 999_000),
        String(repeating: "\\", count: 499_000),
        String(repeating: "\\u1", count: 249_000),
    ])
    func hostileRTFOfTheSizeLimitIsVettedQuickly(body: String) {
        let clock = ContinuousClock()

        let elapsed = clock.measure { _ = vetting.accepted(["public.rtf": Data(body.utf8)]) }

        #expect(elapsed < .seconds(PerformanceBudget.limit(5)))
    }

    @Test func theBraceDepthCountsRealBracesOnly() {
        #expect(MarkupText.braceDepth(ofRTF: "{{{}}}") == 3)
        #expect(MarkupText.braceDepth(ofRTF: "\\{\\{\\{") == 0)
        #expect(MarkupText.braceDepth(ofRTF: "\\\\{") == 1)
        #expect(MarkupText.braceDepth(ofRTF: "}}{") == 1)
    }

    @Test func nestingAtTheLimitIsKeptAndOneBeyondIsDropped() {
        func nested(_ depth: Int) -> [String: Data] {
            [
                "public.rtf": Data(
                    (String(repeating: "{", count: depth) + "hi"
                        + String(repeating: "}", count: depth)).utf8)
            ]
        }

        #expect(!vetting.accepted(nested(RichFlavour.maximumRTFDepth)).isEmpty)
        #expect(vetting.accepted(nested(RichFlavour.maximumRTFDepth + 1)).isEmpty)
    }

    @Test func deeplyNestedRTFIsDropped() {
        let nested =
            String(repeating: "{", count: 2_000) + "hi" + String(repeating: "}", count: 2_000)

        #expect(vetting.accepted(rtf(nested)).isEmpty)
    }

    @Test func removingTagsKeepsTheTextAndTreatsAnUnclosedTagAsText() {
        #expect(MarkupText.removingTags("a<b>c</b>d", separator: "") == "acd")
        #expect(MarkupText.removingTags("a<b>c</b>d", separator: " ") == "a c d")
        #expect(MarkupText.removingTags("x < y and z", separator: "") == "x < y and z")
        #expect(MarkupText.commentBodies("a<!-- one -->b<!--two-->c") == " one \ntwo")
        #expect(MarkupText.commentBodies("a<!-- never closed") == "")
    }

    @Test func aBase64DataURIDropsTheFlavour() {
        let flavours = html("<a href=\"data:text/plain;base64,c2VjcmV0\">x</a>")

        #expect(vetting.accepted(flavours).isEmpty)
    }

    @Test(arguments: [
        "key \(anthropicKey)",
        "ghp\\'5fabcdefghijklmnopqrstuvwxyz0123456789",
        "ghp\\u95?abcdefghijklmnopqrstuvwxyz0123456789",
        "ghp_abcdefghijklmnopqrstu\nvwxyz0123456789",
        "{\\v ghp_abcdefghijklmnopqrstuvwxyz0123456789}",
    ])
    func aSecretAnywhereInRTFDropsTheFlavour(body: String) {
        #expect(vetting.accepted(rtf(body)).isEmpty)
    }

    @Test func anEmbeddedRTFObjectDropsTheFlavour() {
        #expect(vetting.accepted(rtf("text {\\*\\objdata 0105000002000000}")).isEmpty)
    }

    @Test func aSecretDropsBothFlavoursNotOnlyTheOneItIsIn() {
        let flavours = html("<p>\(anthropicKey)</p>").merging(rtf("clean")) { a, _ in a }

        #expect(vetting.accepted(flavours).isEmpty)
    }

    @Test func bytesThatAreNoUTF8TextDropTheFlavour() {
        let utf16 = ["public.html": "<p>hi</p>".data(using: .utf16)!]
        let withNul = ["public.rtf": Data("{\\rtf1 hi\u{0}}".utf8)]

        #expect(vetting.accepted(utf16).isEmpty)
        #expect(vetting.accepted(withNul).isEmpty)
    }

    @Test func aFlavourOverTheSizeLimitIsDroppedAndTheOtherKept() {
        let big = ["public.html": Data(repeating: 0x61, count: RichFlavour.maximumBytes + 1)]
        let small = rtf("hello")

        #expect(vetting.accepted(big.merging(small) { a, _ in a }) == small)
    }

    @Test func typesOutsideTheWhitelistAreIgnored() {
        let flavours = ["public.tiff": Data("x".utf8), "public.html": Data("<p>a</p>".utf8)]

        #expect(Set(vetting.accepted(flavours).keys) == ["public.html"])
    }

    @Test func anIgnoreRuleOfTheUserDropsTheFlavourEvenInsideAnAttribute() {
        let vetting = FlavourVetting(matchesIgnoreRule: { $0.contains("intranet.example") })

        #expect(vetting.accepted(html("<a href=\"https://intranet.example/x\">go</a>")).isEmpty)
        #expect(!vetting.accepted(html("<a href=\"https://example.org/x\">go</a>")).isEmpty)
    }
}

@Suite struct FlavourStoreTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let flavours: FlavourStore

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            flavours = FlavourStore(database: database)
        }

        func record(_ text: String, with flavours: [String: Data]) throws -> Int64 {
            try store.record(
                text: text,
                inTransaction: { connection, copy in
                    try FlavourStore.replace(
                        contentID: copy.contentID, with: flavours, in: connection)
                }
            ).contentID
        }
    }

    private let bold = html("<b>hi</b>")

    @Test func flavoursComeBackAsStored() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let id = try fixture.record("hi", with: bold.merging(rtf("hi")) { a, _ in a })

        #expect(try fixture.flavours.flavours(contentID: id).count == 2)
        #expect(try fixture.flavours.flavours(contentID: id)["public.html"] == bold["public.html"])
    }

    @Test func aRecopyReplacesTheFlavoursAndAPlainRecopyClearsThem() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record("hi", with: bold)

        _ = try fixture.record("hi", with: rtf("hi"))
        #expect(Set(try fixture.flavours.flavours(contentID: id).keys) == ["public.rtf"])

        _ = try fixture.record("hi", with: [:])
        #expect(try fixture.flavours.flavours(contentID: id).isEmpty)
    }

    @Test func imageAndSecretEntriesNeverGetFlavours() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let header: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let image = PasteboardImage(data: Data(header + [1, 2, 3]), format: .png)
        let imageID = try fixture.store.recordImage(image).contentID
        let secretID = try fixture.store.record(text: "label", kind: .secret).contentID

        try fixture.database.write { connection in
            try FlavourStore.replace(contentID: imageID, with: bold, in: connection)
            try FlavourStore.replace(contentID: secretID, with: bold, in: connection)
        }

        #expect(try fixture.flavours.flavours(contentID: imageID).isEmpty)
        #expect(try fixture.flavours.flavours(contentID: secretID).isEmpty)
    }

    @Test func deletingTheEntryRemovesItsFlavours() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record("hi", with: bold)

        try fixture.database.write {
            try $0.execute("DELETE FROM contents WHERE id = ?", [.int(id)])
        }

        #expect(try fixture.flavours.flavours(contentID: id).isEmpty)
        #expect(try fixture.flavours.totalBytes() == 0)
    }

    @Test func theOverallLimitRemovesTheOldestFlavoursFirstAndKeepsTheText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let old = try fixture.record(
            "old", with: ["public.html": Data(repeating: 0x61, count: 600)])
        try fixture.database.write {
            try $0.execute("UPDATE contents SET last_copied_at = 1 WHERE id = ?", [.int(old)])
        }
        let new = try fixture.record(
            "new", with: ["public.html": Data(repeating: 0x62, count: 600)])

        try fixture.database.write { try FlavourStore.prune(maximumBytes: 1_000, in: $0) }

        #expect(try fixture.flavours.flavours(contentID: old).isEmpty)
        #expect(try fixture.flavours.flavours(contentID: new).count == 1)
        #expect(try fixture.store.occurrenceCount(contentID: old) == 1)
    }

    @Test func theDetailNamesTheFlavoursOfAnEntry() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record("hi", with: bold.merging(rtf("hi")) { a, _ in a })

        let detail = try #require(
            try ClipboardBrowser(database: fixture.database).detail(contentID: id))

        #expect(detail.flavourTypes == ["public.html", "public.rtf"])
    }
}

@Suite struct FlavourCaptureTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func pipeline(_ store: ContentStore) -> CapturePipeline {
        CapturePipeline(store: store)
    }

    private func snapshot(
        _ text: String, flavours: [String: Data], count: Int = 1, filePaths: [String] = []
    ) -> PasteboardSnapshot {
        PasteboardSnapshot(
            changeCount: count, types: ["public.utf8-plain-text"], text: text,
            filePaths: filePaths, flavours: flavours)
    }

    @Test func aRichCopyStoresTheFlavoursNextToTheText() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let flavours = html("<b>hello</b>")

        let outcome = try pipeline(store).process(
            snapshot("hello", flavours: flavours), source: CopyContext(), at: now)

        guard case .recorded(let copy) = outcome else {
            Issue.record("not recorded")
            return
        }
        #expect(
            try FlavourStore(database: database).flavours(contentID: copy.contentID) == flavours)
    }

    @Test func aSecretInTheMarkupKeepsTheTextButNoFlavours() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)

        let outcome = try pipeline(store).process(
            snapshot(
                "hello", flavours: html("<b>hello</b><i style=\"display:none\">\(anthropicKey)</i>")
            ),
            source: CopyContext(), at: now)

        guard case .recorded(let copy) = outcome else {
            Issue.record("not recorded")
            return
        }
        #expect(try FlavourStore(database: database).flavours(contentID: copy.contentID).isEmpty)
        #expect(try store.occurrenceCount(contentID: copy.contentID) == 1)
    }

    @Test func aFinderCopyThatReplacesTheTextGetsNoFlavours() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)

        let outcome = try pipeline(store).process(
            snapshot(
                "report.pdf", flavours: html("<b>report.pdf</b>"), filePaths: ["/tmp/report.pdf"]),
            source: CopyContext(), at: now)

        guard case .recorded(let copy) = outcome else {
            Issue.record("not recorded")
            return
        }
        #expect(try FlavourStore(database: database).flavours(contentID: copy.contentID).isEmpty)
    }

    @Test func copyingTheSameTextAsPlainTextClearsTheOldFlavours() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let pipeline = pipeline(store)
        _ = try pipeline.process(
            snapshot("hello", flavours: html("<b>hello</b>")), source: CopyContext(), at: now)

        let outcome = try pipeline.process(
            snapshot("hello", flavours: [:], count: 2), source: CopyContext(), at: now + 5)

        guard case .recorded(let copy) = outcome else {
            Issue.record("not recorded")
            return
        }
        #expect(try FlavourStore(database: database).flavours(contentID: copy.contentID).isEmpty)
    }
}

@MainActor
@Suite struct RichPasteTests {
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("li.wuermli.clipknot.test.\(UUID().uuidString)"))
    }

    @Test func aRichCopyOffersEveryFlavourAndTheMarkerInOneStep() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let flavours = html("<b>hi</b>").merging(rtf("hi")) { a, _ in a }

        let copied = OwnCopyWriter(pasteboard: pasteboard).copy("hi", flavours: flavours)

        let types = Set(pasteboard.types?.map(\.rawValue) ?? [])
        #expect(copied)
        #expect(
            types.isSuperset(of: [
                "public.utf8-plain-text", "public.html", "public.rtf", OwnCopyWriter.markerType,
            ]))
        #expect(pasteboard.string(forType: .string) == "hi")
        #expect(pasteboard.data(forType: .html) == flavours["public.html"])
    }

    @Test func aPlainCopyStaysPlain() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }

        OwnCopyWriter(pasteboard: pasteboard).copy("hi")

        #expect(pasteboard.data(forType: .html) == nil)
    }

    @Test func aRichPasteWaitsTwiceAsLongBeforeTheClipboardIsRestored() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let waits = Locked<[Duration]>([])
        let coordinator = PasteCoordinator(
            writer: OwnCopyWriter(pasteboard: pasteboard), system: AlwaysReadyPasteSystem(),
            restoreDelay: .milliseconds(100),
            sleep: { duration in waits.withValue { $0.append(duration) } })
        let target = PasteTarget(processID: 1, bundleID: nil)

        await coordinator.paste(.text("a"), into: target, restorePrevious: true)
        await coordinator.paste(
            .richText("a", html("<b>a</b>")), into: target, restorePrevious: true)

        #expect(waits.value == [.milliseconds(100), .milliseconds(200)])
    }

    @Test func richTextIsPastedWithItsFlavours() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let coordinator = PasteCoordinator(
            writer: OwnCopyWriter(pasteboard: pasteboard), system: AlwaysReadyPasteSystem(),
            sleep: { _ in })

        let outcome = await coordinator.paste(
            .richText("hi", html("<b>hi</b>")), into: PasteTarget(processID: 1, bundleID: nil),
            restorePrevious: false)

        #expect(outcome == .pasted)
        #expect(pasteboard.data(forType: .html) != nil)
    }
}

@MainActor
private final class AlwaysReadyPasteSystem: PasteSystem {
    var isAccessibilityGranted = true
    func activate(_ target: PasteTarget) async -> Bool { true }
    func sendPaste() {}
}
