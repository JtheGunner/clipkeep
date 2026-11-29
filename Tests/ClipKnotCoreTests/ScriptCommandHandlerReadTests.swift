import ClipKnotWire
import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ScriptCommandHandlerReadTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let handler: ScriptCommandHandler
        let clipboard = RecordingScriptClipboard()

        init(
            filters: [CustomFilter] = [],
            isException: @escaping @Sendable (String) -> Bool = { _ in false }
        ) throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            handler = ScriptCommandHandler(
                database: database, search: SearchService(database: database),
                filters: { filters }, pipeline: CapturePipeline(store: store),
                clipboard: clipboard, detector: SecretDetector(), isException: isException)
        }
    }

    private struct BrokenFilterStore: Error, CustomStringConvertible {
        var description: String { "secret-detail" }
    }

    private static let fakeSecret = "sk-ant-api03-" + String(repeating: "aB3dE6gH9k", count: 8)
    private static let placeholder = "Secret parked in the Keychain"
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func entries(_ reply: ScriptReply) -> [ScriptEntry] {
        if case .entries(let entries) = reply { return entries }
        Issue.record("Expected entries, got \(reply)")
        return []
    }

    @Test func searchReturnsPreviewsNewestFirst() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "deploy alpha", copiedAt: base)
        _ = try fixture.store.record(text: "deploy beta", copiedAt: base.addingTimeInterval(10))

        let result = entries(fixture.handler.handle(.search(query: "", kind: nil, limit: 20)))

        #expect(result.map(\.preview) == ["deploy beta", "deploy alpha"])
        #expect(result.first?.copiedAt == base.addingTimeInterval(10))
    }

    @Test func searchListsSecretsWithPlaceholderOnly() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: Self.placeholder, kind: .secret)

        let result = entries(fixture.handler.handle(.search(query: "", kind: nil, limit: 20)))

        #expect(result.count == 1)
        #expect(result.first?.kind == "secret")
        #expect(result.first?.preview == Self.placeholder)
    }

    @Test func searchClampsLimitAboveMaximum() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for index in 0..<120 {
            _ = try fixture.store.record(text: "row \(index)")
        }

        let result = entries(fixture.handler.handle(.search(query: "", kind: nil, limit: 500)))

        #expect(result.count == ScriptLimits.maximumSearchLimit)
    }

    @Test func searchClampsLimitBelowOne() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "one")
        _ = try fixture.store.record(text: "two")

        let result = entries(fixture.handler.handle(.search(query: "", kind: nil, limit: -5)))

        #expect(result.count == 1)
    }

    @Test func searchFiltersByKind() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "https://example.com/page")
        _ = try fixture.store.record(text: "plain words here")

        let result = entries(fixture.handler.handle(.search(query: "", kind: "url", limit: 20)))

        #expect(result.map(\.kind) == ["url"])
    }

    @Test func searchRejectsUnknownKind() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let reply = fixture.handler.handle(.search(query: "x", kind: "bogus", limit: 20))

        #expect(reply == .failure(.invalidArgument))
    }

    @Test(arguments: ["\"", "*", "a AND", "NEAR(", "\"unterminated", "foo OR", "-bar", "col:val"])
    func searchSurvivesFTSMetacharacters(query: String) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "some searchable text with a AND b")

        let reply = fixture.handler.handle(.search(query: query, kind: nil, limit: 20))

        guard case .entries = reply else {
            Issue.record("Query \(query) returned \(reply)")
            return
        }
    }

    @Test func getReturnsText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello world").contentID

        #expect(fixture.handler.handle(.get(id: id, filter: nil)) == .text("hello world"))
    }

    @Test func getAppliesNamedFilter() throws {
        let filter = CustomFilter(name: "shout", steps: [.suffix("!")])
        let fixture = try Fixture(filters: [filter])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        #expect(fixture.handler.handle(.get(id: id, filter: "shout")) == .text("hello!"))
    }

    @Test func getUnknownFilterIsInvalidArgument() throws {
        let filter = CustomFilter(name: "shout", steps: [.suffix("!")])
        let fixture = try Fixture(filters: [filter])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        #expect(fixture.handler.handle(.get(id: id, filter: "Shout")) == .failure(.invalidArgument))
        #expect(fixture.handler.handle(.get(id: id, filter: "nope")) == .failure(.invalidArgument))
    }

    @Test func getFilterOutputTooLargeIsTooLarge() throws {
        let filter = CustomFilter(
            name: "grow", steps: [.replace(find: "a", with: String(repeating: "b", count: 1_000))])
        let fixture = try Fixture(filters: [filter])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: String(repeating: "a", count: 5_000)).contentID

        #expect(fixture.handler.handle(.get(id: id, filter: "grow")) == .failure(.tooLarge))
    }

    @Test func getFilterLoadFailureIsInvalidArgument() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let id = try ContentStore(database: database).record(text: "hello").contentID
        let handler = ScriptCommandHandler(
            database: database, search: SearchService(database: database),
            filters: { throw BrokenFilterStore() },
            pipeline: CapturePipeline(store: ContentStore(database: database)),
            clipboard: RecordingScriptClipboard())

        #expect(handler.handle(.get(id: id, filter: "any")) == .failure(.invalidArgument))
    }

    @Test func getRefusesSecret() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: Self.placeholder, kind: .secret).contentID

        let reply = fixture.handler.handle(.get(id: id, filter: nil))

        #expect(reply == .failure(.secret))
        #expect(!"\(reply)".contains(Self.placeholder))
    }

    @Test func getRefusesImage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4])
        let image = try #require(PasteboardImage(detecting: png))
        let id = try fixture.store.recordImage(image).contentID

        #expect(fixture.handler.handle(.get(id: id, filter: nil)) == .failure(.invalidArgument))
    }

    @Test func getUnknownIDIsNotFound() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        #expect(fixture.handler.handle(.get(id: 9_999, filter: nil)) == .failure(.notFound))
    }

    @Test(arguments: [Int64(0), -1, Int64.min])
    func getNonPositiveIDIsInvalidArgument(id: Int64) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        #expect(fixture.handler.handle(.get(id: id, filter: nil)) == .failure(.invalidArgument))
    }

    @Test func getDeletedEntryIsNotFound() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "gone soon").contentID
        try fixture.database.write { connection in
            try connection.execute(
                "UPDATE contents SET deleted_at = ? WHERE id = ?", [.double(1), .int(id)])
        }

        #expect(fixture.handler.handle(.get(id: id, filter: nil)) == .failure(.notFound))
    }

    @Test func filtersListsNames() throws {
        let fixture = try Fixture(filters: [
            CustomFilter(name: "one", steps: [.suffix("1")]),
            CustomFilter(name: "two", steps: [.suffix("2")]),
        ])
        defer { fixture.temp.remove() }

        #expect(fixture.handler.handle(.filters) == .filters(["one", "two"]))
    }

    @Test func filtersLoadFailureIsInvalidArgument() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let handler = ScriptCommandHandler(
            database: database, search: SearchService(database: database),
            filters: { throw BrokenFilterStore() },
            pipeline: CapturePipeline(store: ContentStore(database: database)),
            clipboard: RecordingScriptClipboard())

        #expect(handler.handle(.filters) == .failure(.invalidArgument))
    }

    // MARK: - Detector and unknown kinds

    private func encoded(_ reply: ScriptReply) throws -> String {
        String(decoding: try ScriptFraming.encode(reply), as: UTF8.self)
    }

    @Test func getRefusesDetectorFlaggedTextOfKindText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: Self.fakeSecret, kind: .text).contentID

        let reply = fixture.handler.handle(.get(id: id, filter: nil))

        #expect(reply == .failure(.secret))
        #expect(!(try encoded(reply)).contains(Self.fakeSecret))
    }

    @Test func copyRefusesDetectorFlaggedTextOfKindText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: Self.fakeSecret, kind: .text).contentID

        let reply = fixture.handler.handle(.copy(id: id, filter: nil))

        #expect(reply == .failure(.secret))
        #expect(fixture.clipboard.writes.isEmpty)
        #expect(!(try encoded(reply)).contains(Self.fakeSecret))
    }

    @Test func searchDropsDetectorFlaggedTextEvenWhenTheQueryMatchesOnlyIt() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: Self.fakeSecret, kind: .text)
        _ = try fixture.store.record(text: "an ordinary note")

        let byQuery = fixture.handler.handle(
            .search(query: "aB3dE6gH9kaB3dE6gH9k", kind: nil, limit: 20))
        let prefixQuery = fixture.handler.handle(.search(query: "sk-ant*", kind: nil, limit: 20))
        let listing = fixture.handler.handle(.search(query: "", kind: nil, limit: 20))

        #expect(entries(byQuery).isEmpty)
        #expect(entries(prefixQuery).isEmpty)
        #expect(entries(listing).map(\.preview) == ["an ordinary note"])
        #expect(!(try encoded(listing)).contains("sk-ant"))
    }

    @Test func searchHonoursTheLimitWhenFlaggedHitsAreDropped() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for index in 0..<3 {
            _ = try fixture.store.record(
                text: "row \(index)", copiedAt: base.addingTimeInterval(Double(index)))
        }
        _ = try fixture.store.record(
            text: Self.fakeSecret, copiedAt: base.addingTimeInterval(100), kind: .text)

        let result = entries(fixture.handler.handle(.search(query: "", kind: nil, limit: 2)))

        #expect(result.map(\.preview) == ["row 2", "row 1"])
    }

    @Test func exceptionMakesFlaggedTextReadableAgain() throws {
        let fixture = try Fixture(isException: { $0 == Self.fakeSecret })
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: Self.fakeSecret, kind: .text).contentID

        #expect(fixture.handler.handle(.get(id: id, filter: nil)) == .text(Self.fakeSecret))
        #expect(fixture.handler.handle(.copy(id: id, filter: nil)) == .copied)
        let previews = entries(fixture.handler.handle(.search(query: "", kind: nil, limit: 20)))
        #expect(previews.map(\.preview) == [Self.fakeSecret])
    }

    @Test func filterOutputThatTurnsIntoASecretIsRefused() throws {
        let half = "sk-ant-api03-"
        let rest = String(repeating: "aB3dE6gH9k", count: 8)
        let filter = CustomFilter(name: "join", steps: [.prefix(half)])
        let fixture = try Fixture(filters: [filter])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: rest, kind: .text).contentID

        let get = fixture.handler.handle(.get(id: id, filter: "join"))
        let copy = fixture.handler.handle(.copy(id: id, filter: "join"))

        #expect(get == .failure(.secret))
        #expect(copy == .failure(.secret))
        #expect(fixture.clipboard.writes.isEmpty)
        // Without the filter the clean text is still readable.
        #expect(fixture.handler.handle(.get(id: id, filter: nil)) == .text(rest))
    }

    @Test func unknownStoredKindFailsClosed() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "mystery text").contentID
        try fixture.database.write { connection in
            try connection.execute(
                "UPDATE contents SET kind = 'hologram' WHERE id = ?", [.int(id)])
        }

        let get = fixture.handler.handle(.get(id: id, filter: nil))
        let copy = fixture.handler.handle(.copy(id: id, filter: nil))
        let search = fixture.handler.handle(.search(query: "", kind: nil, limit: 20))

        #expect(get == .failure(.invalidArgument))
        #expect(copy == .failure(.invalidArgument))
        #expect(fixture.clipboard.writes.isEmpty)
        #expect(entries(search).isEmpty)
        #expect(!(try encoded(search)).contains("mystery"))
    }
}
