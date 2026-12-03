import ClipKnotWire
import Foundation
import Testing

@testable import ClipKnotCore

/// Records whether the handler was reached on the main thread or by two callers at once.
private final class ProbingScriptClipboard: ScriptClipboard, @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private var overlapped = false
    private var onMain = false
    private var count = 0

    var hasOverlapped: Bool { lock.withLock { overlapped } }
    var hasRunOnMainThread: Bool { lock.withLock { onMain } }
    var writeCount: Int { lock.withLock { count } }

    func write(_ text: String) -> Bool {
        lock.withLock {
            running += 1
            count += 1
            if running > 1 { overlapped = true }
            if Thread.isMainThread { onMain = true }
        }
        Thread.sleep(forTimeInterval: 0.01)
        lock.withLock { running -= 1 }
        return true
    }
}

@Suite struct ScriptActionsTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let store: ContentStore
        let clipboard = RecordingScriptClipboard()
        let sink = RecordingSecretSink()
        let interfaceSwitch: ScriptInterfaceSwitch
        let handler: ScriptCommandHandler
        let actions: ScriptActions

        init(
            isOn: Bool = true, filters: [CustomFilter] = [], paused: Bool = false,
            isConnected: Bool = true
        ) throws {
            temp = try TemporaryDatabase()
            let database = try temp.open()
            store = ContentStore(database: database)
            interfaceSwitch = ScriptInterfaceSwitch(isOn: isOn)
            handler = ScriptCommandHandler(
                database: database, search: SearchService(database: database),
                filters: { filters },
                pipeline: CapturePipeline(
                    store: store, secretSink: sink, control: CaptureControl(paused: paused)),
                clipboard: clipboard)
            // Far longer than a loaded runner delays a test, so a wait never times out by chance.
            actions = ScriptActions(readinessTimeout: 600)
            if isConnected {
                actions.connect(handler: handler, interfaceSwitch: interfaceSwitch)
            }
        }
    }

    private var secret: String { "sk-ant-api03-" + String(repeating: "aB3dE6gH9k", count: 8) }

    private func error(from action: () async throws -> Void) async -> ScriptActionError? {
        do {
            try await action()
            return nil
        } catch {
            return error as? ScriptActionError
        }
    }

    @Test func searchReturnsMatchingEntries() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "kubectl rollout status").contentID
        _ = try fixture.store.record(text: "something else")

        let entries = try await fixture.actions.search("rollout", limit: 20)

        #expect(entries.map(\.id) == [id])
        #expect(entries.first?.preview == "kubectl rollout status")
    }

    @Test func searchKeepsTheLimit() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for index in 0..<3 { _ = try fixture.store.record(text: "limited entry \(index)") }

        #expect(try await fixture.actions.search("limited", limit: 2).count == 2)
        #expect(try await fixture.actions.search("limited", limit: 0).count == 1)
    }

    @Test func readReturnsTheText() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "full text").contentID

        #expect(try await fixture.actions.text(id: id, filter: nil) == "full text")
    }

    @Test func readAppliesTheNamedFilter() async throws {
        let fixture = try Fixture(filters: [CustomFilter(name: "shout", steps: [.suffix("!")])])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        #expect(try await fixture.actions.text(id: id, filter: "shout") == "hello!")
    }

    @Test func unknownFilterIsRefused() async throws {
        let fixture = try Fixture(filters: [CustomFilter(name: "shout", steps: [.suffix("!")])])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        let refusal = await error { _ = try await fixture.actions.text(id: id, filter: "Shout") }

        #expect(refusal == .refused(.invalidArgument))
    }

    @Test func unknownIdIsRefused() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let refusal = await error { _ = try await fixture.actions.text(id: 999, filter: nil) }

        #expect(refusal == .refused(.notFound))
    }

    @Test func addReturnsTheNewIdAndTheExistingOneForADuplicate() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let first = try await fixture.actions.add("added by a shortcut")
        let second = try await fixture.actions.add("added by a shortcut")

        #expect(first == second)
        #expect(try await fixture.actions.text(id: first, filter: nil) == "added by a shortcut")
    }

    @Test func addOfASecretIsRefusedWithoutEchoingIt() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        let refusal = await error { _ = try await fixture.actions.add(secret) }

        #expect(refusal == .notStored(reason: "secret"))
        #expect(refusal?.message.contains(secret) == false)
        #expect(fixture.sink.texts == [secret])
    }

    @Test func addWhilePausedIsRefused() async throws {
        let fixture = try Fixture(paused: true)
        defer { fixture.temp.remove() }

        let refusal = await error { _ = try await fixture.actions.add("while paused") }

        #expect(refusal == .notStored(reason: "paused"))
    }

    @Test func copyWritesTheFilteredTextToTheClipboard() async throws {
        let fixture = try Fixture(filters: [CustomFilter(name: "shout", steps: [.suffix("!")])])
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "hello").contentID

        try await fixture.actions.copy(id: id, filter: "shout")

        #expect(fixture.clipboard.writes == ["hello!"])
    }

    @Test func secretsAreNeverHandedOut() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let marked = try fixture.store.record(text: "marked value", kind: .secret).contentID
        let flagged = try fixture.store.record(text: secret).contentID

        for id in [marked, flagged] {
            let read = await error { _ = try await fixture.actions.text(id: id, filter: nil) }
            let copied = await error { try await fixture.actions.copy(id: id, filter: nil) }
            #expect(read == .refused(.secret))
            #expect(copied == .refused(.secret))
        }
        let found = try await fixture.actions.search("", limit: 100)
        #expect(!found.contains { $0.preview.contains("sk-ant") })
        #expect(fixture.clipboard.writes.isEmpty)
    }

    @Test func everyActionIsRefusedWhileTheInterfaceIsOff() async throws {
        let fixture = try Fixture(isOn: false)
        defer { fixture.temp.remove() }
        let id = try fixture.store.record(text: "stored text").contentID
        let actions = fixture.actions

        let refusals = [
            await error { _ = try await actions.search("stored", limit: 20) },
            await error { _ = try await actions.text(id: id, filter: nil) },
            await error { _ = try await actions.add("new text") },
            await error { try await actions.copy(id: id, filter: nil) },
        ]

        #expect(refusals == Array(repeating: .refused(.interfaceOff), count: 4))
        #expect(fixture.clipboard.writes.isEmpty)
        let added = fixture.handler.handle(.search(query: "new", kind: nil, limit: 20))
        #expect(added == .entries([]))
    }

    @Test func theSwitchIsCheckedOnEveryExecution() async throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try await fixture.actions.search("", limit: 20)

        try fixture.interfaceSwitch.setOn(false)
        let refusal = await error { _ = try await fixture.actions.search("", limit: 20) }

        #expect(refusal == .refused(.interfaceOff))
    }

    @Test func actionWaitsForTheDatabase() async throws {
        let fixture = try Fixture(isConnected: false)
        defer { fixture.temp.remove() }
        let actions = fixture.actions
        let handler = fixture.handler
        let interfaceSwitch = fixture.interfaceSwitch

        async let identifier = actions.add("added once ready")
        try await Task.sleep(for: .milliseconds(50))
        actions.connect(handler: handler, interfaceSwitch: interfaceSwitch)

        #expect(try await identifier > 0)
    }

    @Test func actionGivesUpWhenTheDatabaseStaysClosed() async {
        let actions = ScriptActions(readinessTimeout: 0.05)

        let refusal = await error { _ = try await actions.search("", limit: 20) }

        #expect(refusal == .unavailable)
    }

    @Test func actionFailsAtOnceWhenTheDatabaseCannotBeOpened() async {
        // A loaded CI runner can stall the debug test run for minutes (more than 300 s measured),
        // so the bound is far above such a stall. An action that waits despite markUnavailable()
        // takes the whole timeout, twice the bound, and still fails the test.
        let actions = ScriptActions(readinessTimeout: 3600)
        actions.markUnavailable()
        let started = Date()

        let refusal = await error { _ = try await actions.search("", limit: 20) }

        #expect(refusal == .unavailable)
        #expect(Date().timeIntervalSince(started) < 1800)
    }

    @MainActor
    @Test func actionsRunOneAtATimeOffTheMainThread() async throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let id = try store.record(text: "copy me").contentID
        let probe = ProbingScriptClipboard()
        let actions = ScriptActions(readinessTimeout: 5)
        actions.connect(
            handler: ScriptCommandHandler(
                database: database, search: SearchService(database: database), filters: { [] },
                pipeline: CapturePipeline(store: store), clipboard: probe),
            interfaceSwitch: ScriptInterfaceSwitch(isOn: true))

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<8 { group.addTask { try await actions.copy(id: id, filter: nil) } }
            try await group.waitForAll()
        }

        #expect(probe.writeCount == 8)
        #expect(!probe.hasOverlapped)
        #expect(!probe.hasRunOnMainThread)
    }

    @Test func messagesAreFixedGermanTexts() {
        let codes: [ScriptErrorCode] = [
            .interfaceOff, .notFound, .secret, .invalidArgument, .tooLarge,
        ]
        let errors =
            codes.map(ScriptActionError.refused)
            + [.unavailable]
            + ["secret", "paused", "tooShort", "tooLong", "ignoredByRule"].map {
                ScriptActionError.notStored(reason: $0)
            }

        let messages = errors.map(\.message)

        #expect(Set(messages).count == messages.count)
        #expect(messages.allSatisfy { !$0.isEmpty })
        #expect(codes.allSatisfy { ScriptActionError.refused($0).message != $0.message })
        #expect(ScriptActionError.refused(.interfaceOff).message.contains("Skript-Schnittstelle"))
    }
}
