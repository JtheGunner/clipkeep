import ClipKnotWire
import Foundation
import Testing

@testable import ClipKnotCore

/// Records what the handler writes to the clipboard instead of touching the system pasteboard.
final class RecordingScriptClipboard: ScriptClipboard, @unchecked Sendable {
    private let lock = NSLock()
    private var texts: [String] = []
    private let succeeds: Bool

    init(succeeds: Bool = true) {
        self.succeeds = succeeds
    }

    var writes: [String] { lock.withLock { texts } }

    func write(_ text: String) -> Bool {
        lock.withLock { texts.append(text) }
        return succeeds
    }
}

/// Records what the handler reports as copied.
final class RecordingCopies: @unchecked Sendable {
    private let lock = NSLock()
    private var received: [CopiedItem] = []

    var items: [CopiedItem] { lock.withLock { received } }

    func add(_ item: CopiedItem) {
        lock.withLock { received.append(item) }
    }
}

/// Records the secrets the pipeline hands over instead of parking them.
final class RecordingSecretSink: SecretSink, @unchecked Sendable {
    private let lock = NSLock()
    private var received: [String] = []

    var texts: [String] { lock.withLock { received } }

    func handle(secret text: String, context: CopyContext, copiedAt: Date) {
        lock.withLock { received.append(text) }
    }
}

@Suite struct ScriptCommandHandlerWriteTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let clipboard: RecordingScriptClipboard
        let sink = RecordingSecretSink()
        let copies = RecordingCopies()
        let handler: ScriptCommandHandler

        init(
            filters: [CustomFilter] = [], paused: Bool = false,
            clipboard: RecordingScriptClipboard = RecordingScriptClipboard()
        ) throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            self.clipboard = clipboard
            let copies = copies
            handler = ScriptCommandHandler(
                database: database, search: SearchService(database: database),
                filters: { filters },
                pipeline: CapturePipeline(
                    store: store, secretSink: sink, control: CaptureControl(paused: paused)),
                clipboard: clipboard, onCopied: { copies.add($0) })
        }
    }

    private var secret: String { "sk-ant-api03-" + String(repeating: "aB3dE6gH9k", count: 8) }

    private func encoded(_ reply: ScriptReply) throws -> String {
        String(decoding: try ScriptFraming.encode(reply), as: UTF8.self)
    }

    @Test func addStoresNewEntry() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let reply = fixture.handler.handle(.add(text: "hello from a script"))

        guard case .added(let id, let isDuplicate) = reply else {
            Issue.record("Expected added, got \(reply)")
            return
        }
        #expect(!isDuplicate)
        let stored = try ScriptEntryReader(database: fixture.database).text(forID: id)
        #expect(stored?.text == "hello from a script")
    }

    @Test func addReportsDuplicate() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let first = fixture.handler.handle(.add(text: "same text"))
        let second = fixture.handler.handle(.add(text: "same text"))

        guard case .added(let firstID, false) = first, case .added(let secondID, true) = second
        else {
            Issue.record("Expected a new then a duplicate, got \(first) and \(second)")
            return
        }
        #expect(firstID == secondID)
    }

    @Test func addParksSecretWithoutEchoingIt() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let reply = fixture.handler.handle(.add(text: secret))

        #expect(reply == .notStored(reason: "secret"))
        #expect(!(try encoded(reply)).contains(secret))
        #expect(fixture.sink.texts == [secret])
        let rows = try fixture.database.read { connection in
            try connection.query("SELECT text FROM contents") { $0.text(0) }
        }
        #expect(!rows.contains { $0.contains(secret) })
    }

    @Test func addRespectsPause() throws {
        let fixture = try Fixture(paused: true)
        defer { fixture.temp.remove() }

        #expect(fixture.handler.handle(.add(text: "while paused")) == .notStored(reason: "paused"))
    }

    @Test func addRejectsEmptyAndOversizedText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let oversized = String(repeating: "a", count: ScriptLimits.maximumTextBytes + 1)

        #expect(fixture.handler.handle(.add(text: "")) == .failure(.invalidArgument))
        #expect(fixture.handler.handle(.add(text: oversized)) == .failure(.tooLarge))
    }

    @Test func addNeverWritesToClipboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        _ = fixture.handler.handle(.add(text: "stays off the pasteboard"))
        _ = fixture.handler.handle(.add(text: secret))

        #expect(fixture.clipboard.writes.isEmpty)
    }

    @Test func copyWritesPlainText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "copy me").contentID

        #expect(fixture.handler.handle(.copy(id: id, filter: nil)) == .copied)
        #expect(fixture.clipboard.writes == ["copy me"])
    }

    @Test func copyAppliesFilter() throws {
        let fixture = try Fixture(filters: [CustomFilter(name: "bang", steps: [.suffix("!")])])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        #expect(fixture.handler.handle(.copy(id: id, filter: "bang")) == .copied)
        #expect(fixture.clipboard.writes == ["hello!"])
    }

    @Test func copyUnknownFilterWritesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        #expect(
            fixture.handler.handle(.copy(id: id, filter: "missing")) == .failure(.invalidArgument))
        #expect(fixture.clipboard.writes.isEmpty)
    }

    @Test func copyRefusesSecretAndImage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let placeholder = "Secret parked in the Keychain"
        let secretID = try fixture.store.record(text: placeholder, kind: .secret).contentID
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4])
        let image = try #require(PasteboardImage(detecting: png))
        let imageID = try fixture.store.recordImage(image).contentID

        #expect(fixture.handler.handle(.copy(id: secretID, filter: nil)) == .failure(.secret))
        #expect(
            fixture.handler.handle(.copy(id: imageID, filter: nil)) == .failure(.invalidArgument))
        #expect(fixture.clipboard.writes.isEmpty)
    }

    @Test func copyUnknownIDIsNotFound() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        #expect(fixture.handler.handle(.copy(id: 9_999, filter: nil)) == .failure(.notFound))
        #expect(fixture.handler.handle(.copy(id: 0, filter: nil)) == .failure(.invalidArgument))
    }

    @Test func copyFailureIsInvalidArgument() throws {
        let fixture = try Fixture(clipboard: RecordingScriptClipboard(succeeds: false))
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "cannot be written").contentID

        #expect(fixture.handler.handle(.copy(id: id, filter: nil)) == .failure(.invalidArgument))
    }

    @Test func aCopyIsReportedWithTheKindOfTheEntryOnly() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "https://example.com", kind: .url).contentID

        _ = fixture.handler.handle(.copy(id: id, filter: nil))

        #expect(fixture.copies.items == [.entry(.url)])
    }

    @Test func readingAndAddingReportNoCopy() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "only read").contentID

        _ = fixture.handler.handle(.get(id: id, filter: nil))
        _ = fixture.handler.handle(.add(text: "only added"))
        _ = fixture.handler.handle(.search(query: "only", kind: nil, limit: 5))

        #expect(fixture.copies.items.isEmpty)
    }

    @Test func aRefusedCopyIsNotReported() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let secretID = try fixture.store.record(text: "parked", kind: .secret).contentID

        _ = fixture.handler.handle(.copy(id: secretID, filter: nil))
        _ = fixture.handler.handle(.copy(id: 9_999, filter: nil))

        #expect(fixture.copies.items.isEmpty)
    }

    @Test func aFailedPasteboardWriteIsNotReported() throws {
        let fixture = try Fixture(clipboard: RecordingScriptClipboard(succeeds: false))
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "cannot be written").contentID

        _ = fixture.handler.handle(.copy(id: id, filter: nil))

        #expect(fixture.copies.items.isEmpty)
    }
}
