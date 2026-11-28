import Foundation
import Testing

@testable import ClipkeepCore

private final class SecretLog: SecretSink, @unchecked Sendable {
    private let lock = NSLock()
    private var received: [String] = []
    var texts: [String] { lock.withLock { received } }
    func handle(secret text: String, context: CopyContext, copiedAt: Date) {
        lock.withLock { received.append(text) }
    }
}

@Suite struct CaptureLimitsPipelineTests {
    private let editor = CopyContext(appBundleID: "com.example.editor")
    private let base = Date(timeIntervalSince1970: 1_800_000_000)
    private var secret: String { "ghp_" + String(repeating: "aB3dE6gH9k", count: 3) + "xyz012" }

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let pipeline: CapturePipeline
        let secrets = SecretLog()

        init(limits: CaptureLimits) throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            pipeline = CapturePipeline(
                store: ContentStore(database: database), secretSink: secrets, limits: limits)
        }

        func stored() throws -> [(text: String, hash: String)] {
            try database.read {
                try $0.query("SELECT text, hash FROM contents ORDER BY id") {
                    (text: $0.text(0), hash: $0.text(1))
                }
            }
        }

        func eventCount() throws -> Int64 {
            try database.read {
                try $0.query("SELECT count(*) FROM copy_events") { $0.int(0) }.first ?? 0
            }
        }
    }

    private func copy(_ pipeline: CapturePipeline, _ text: String, at offset: Double = 0) throws
        -> CaptureOutcome
    {
        try pipeline.process(
            PasteboardSnapshot(changeCount: 1, text: text), source: editor,
            at: base.addingTimeInterval(offset))
    }

    @Test func trimmingOnStoresTheTrimmedTextAndItsHash() throws {
        let fixture = try Fixture(limits: CaptureLimits(trimsWhitespace: true))
        defer { fixture.temp.remove() }
        _ = try copy(fixture.pipeline, "  hello \n")
        let stored = try fixture.stored()
        #expect(stored.map(\.text) == ["hello"])
        #expect(stored.map(\.hash) == [ContentHashing.exactHash("hello")])
    }

    @Test func trimmingOffKeepsTheEdgesAndHashesThem() throws {
        let fixture = try Fixture(limits: CaptureLimits(trimsWhitespace: false))
        defer { fixture.temp.remove() }
        _ = try copy(fixture.pipeline, "  hello \r\n")
        let stored = try fixture.stored()
        #expect(stored.map(\.text) == ["  hello \n"])
        #expect(stored.map(\.hash) == [ContentHashing.exactHash("  hello \n")])
    }

    @Test(arguments: [true, false])
    func sameTextTwiceIsOneEntryWithACounter(trims: Bool) throws {
        let fixture = try Fixture(limits: CaptureLimits(trimsWhitespace: trims))
        defer { fixture.temp.remove() }
        let first = try copy(fixture.pipeline, "  same text \r\n")
        let second = try copy(fixture.pipeline, "  same text \r\n", at: 10)
        guard case .recorded(let one) = first, case .recorded(let two) = second else {
            Issue.record("both copies must be recorded")
            return
        }
        #expect(one.contentID == two.contentID)
        #expect(one.isNewContent)
        #expect(!two.isNewContent)
        #expect(try fixture.stored().count == 1)
        #expect(try fixture.eventCount() == 2)
    }

    @Test func whitespaceOnlyCopyIsEmptyWhenTrimmingAndKeptWhenNot() throws {
        let trimming = try Fixture(limits: CaptureLimits(trimsWhitespace: true))
        defer { trimming.temp.remove() }
        #expect(try copy(trimming.pipeline, "   \n ") == .skipped(.empty))
        let keeping = try Fixture(limits: CaptureLimits(trimsWhitespace: false))
        defer { keeping.temp.remove() }
        guard case .recorded = try copy(keeping.pipeline, "   \n ") else {
            Issue.record("whitespace must be kept when trimming is off")
            return
        }
    }

    @Test func boundaryValuesAroundMinimumAndMaximum() throws {
        let fixture = try Fixture(limits: CaptureLimits(minimumLength: 3, maximumLength: 5))
        defer { fixture.temp.remove() }
        #expect(try copy(fixture.pipeline, "ab") == .skipped(.tooShort))
        #expect(try copy(fixture.pipeline, "abcdef") == .skipped(.tooLong))
        guard case .recorded = try copy(fixture.pipeline, "abc"),
            case .recorded = try copy(fixture.pipeline, "abcde")
        else {
            Issue.record("exactly minimum and exactly maximum must be recorded")
            return
        }
        #expect(try fixture.stored().map(\.text) == ["abc", "abcde"])
    }

    @Test func lengthIsMeasuredAfterTrimming() throws {
        let trimming = try Fixture(limits: CaptureLimits(minimumLength: 3, maximumLength: 5))
        defer { trimming.temp.remove() }
        #expect(try copy(trimming.pipeline, "   ab   ") == .skipped(.tooShort))
        let keeping = try Fixture(
            limits: CaptureLimits(trimsWhitespace: false, minimumLength: 3, maximumLength: 5))
        defer { keeping.temp.remove() }
        #expect(try copy(keeping.pipeline, "abcde ") == .skipped(.tooLong))
    }

    @Test func unicodeLengthCountsGraphemeClusters() throws {
        let fixture = try Fixture(limits: CaptureLimits(minimumLength: 2, maximumLength: 3))
        defer { fixture.temp.remove() }
        // One grapheme each: too short, however many scalars they have.
        #expect(try copy(fixture.pipeline, "e\u{301}") == .skipped(.tooShort))
        #expect(
            try copy(fixture.pipeline, "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}")
                == .skipped(.tooShort))
        // Two graphemes (two flags, a letter with a combining mark plus a letter): kept.
        guard case .recorded = try copy(fixture.pipeline, "\u{1F1E8}\u{1F1ED}\u{1F1E9}\u{1F1EA}"),
            case .recorded = try copy(fixture.pipeline, "e\u{301}a")
        else {
            Issue.record("two grapheme clusters must be recorded")
            return
        }
        // Four graphemes made of few scalars: too long.
        #expect(
            try copy(fixture.pipeline, "e\u{301}e\u{301}e\u{301}e\u{301}") == .skipped(.tooLong))
    }

    @Test func nonBreakingSpacesAreTrimmedOnlyWhenTrimmingIsOn() throws {
        let trimming = try Fixture(limits: CaptureLimits(minimumLength: 2, maximumLength: 3))
        defer { trimming.temp.remove() }
        #expect(try copy(trimming.pipeline, "\u{A0}\u{A0}ab\u{A0}") != .skipped(.tooLong))
        #expect(try trimming.stored().map(\.text) == ["ab"])
        let keeping = try Fixture(
            limits: CaptureLimits(trimsWhitespace: false, minimumLength: 2, maximumLength: 3))
        defer { keeping.temp.remove() }
        #expect(try copy(keeping.pipeline, "\u{A0}ab\u{A0}") == .skipped(.tooLong))
    }

    @Test func shortSecretUnderRaisedMinimumIsStillTreatedAsSecret() throws {
        let fixture = try Fixture(limits: CaptureLimits(minimumLength: 100))
        defer { fixture.temp.remove() }
        #expect(try copy(fixture.pipeline, secret) == .skipped(.secret))
        #expect(fixture.secrets.texts == [secret])
        #expect(try fixture.stored().isEmpty)
        // Plain short text is only dropped.
        #expect(try copy(fixture.pipeline, "plain note") == .skipped(.tooShort))
        #expect(fixture.secrets.texts == [secret])
    }

    @Test func longTextWithASecretIsStillTreatedAsSecret() throws {
        let fixture = try Fixture(limits: CaptureLimits(minimumLength: 2, maximumLength: 50))
        defer { fixture.temp.remove() }
        let text = secret + " " + String(repeating: "word ", count: 6)
        #expect(try copy(fixture.pipeline, text) == .skipped(.secret))
        #expect(fixture.secrets.texts == [text.trimmingCharacters(in: .whitespaces)])
        #expect(try fixture.stored().isEmpty)
    }

    @Test func tooLongTextWithoutASecretIsNotStoredNorHandedToTheSink() throws {
        let fixture = try Fixture(limits: CaptureLimits(minimumLength: 2, maximumLength: 50))
        defer { fixture.temp.remove() }
        let text = String(repeating: "word ", count: 20)
        #expect(try copy(fixture.pipeline, text) == .skipped(.tooLong))
        #expect(fixture.secrets.texts.isEmpty)
        #expect(try fixture.stored().isEmpty)
    }

    @Test func absurdlyLongTextIsDroppedBeforeAnyScan() throws {
        let fixture = try Fixture(limits: CaptureLimits(minimumLength: 2, maximumLength: 20))
        defer { fixture.temp.remove() }
        #expect(
            try copy(fixture.pipeline, secret + String(repeating: "a", count: 10))
                == .skipped(.secret))
        #expect(
            try copy(fixture.pipeline, secret + String(repeating: "a", count: 100))
                == .skipped(.tooLong))
        #expect(fixture.secrets.texts.count == 1)
    }

    @Test func limitsChangesApplyToTheNextCopy() throws {
        let limits = CaptureLimits(minimumLength: 2, maximumLength: 5)
        let fixture = try Fixture(limits: limits)
        defer { fixture.temp.remove() }
        #expect(try copy(fixture.pipeline, "abcdef") == .skipped(.tooLong))
        try limits.setMaximumLength(10)
        guard case .recorded = try copy(fixture.pipeline, "abcdef") else {
            Issue.record("the raised maximum must apply")
            return
        }
    }
}

@Suite struct CaptureLimitsSettingsTests {
    private func settings(_ temp: TemporaryDatabase) throws -> SettingsStore {
        SettingsStore(database: try temp.open())
    }

    @Test func defaultsMatchTheBuiltInConfiguration() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let limits = try CaptureLimits(settings: settings(temp))
        #expect(limits.trimsWhitespace)
        #expect(limits.minimumLength == 2)
        #expect(limits.maximumLength == 1_000_000)
    }

    @Test func choicesSurviveARestart() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = try settings(temp)
        let limits = try CaptureLimits(settings: store)
        try limits.setTrimsWhitespace(false)
        try limits.setMinimumLength(5)
        try limits.setMaximumLength(10_000)
        let reloaded = try CaptureLimits(settings: store)
        #expect(!reloaded.trimsWhitespace)
        #expect(reloaded.minimumLength == 5)
        #expect(reloaded.maximumLength == 10_000)
    }

    @Test func eachCorruptValueFallsBackOnItsOwn() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = try settings(temp)
        try store.set("maybe", for: "capture.trimWhitespace")
        try store.set("abc", for: "capture.minimumLength")
        try store.set("10000", for: "capture.maximumLength")
        let limits = try CaptureLimits(settings: store)
        #expect(limits.trimsWhitespace)
        #expect(limits.minimumLength == 2)
        #expect(limits.maximumLength == 10_000)
    }

    @Test(arguments: ["0", "-3", "999999999999", "1.5", ""])
    func outOfRangeLengthsFallBackToTheDefaults(value: String) throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = try settings(temp)
        try store.set(value, for: "capture.minimumLength")
        try store.set(value, for: "capture.maximumLength")
        let limits = try CaptureLimits(settings: store)
        #expect(limits.minimumLength == 2)
        #expect(limits.maximumLength == 1_000_000)
    }

    @Test func maximumNeverDropsBelowTheMinimum() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = try settings(temp)
        try store.set("50", for: "capture.minimumLength")
        try store.set("10", for: "capture.maximumLength")
        let limits = try CaptureLimits(settings: store)
        #expect(limits.minimumLength == 50)
        #expect(limits.maximumLength == 50)
        try limits.setMinimumLength(0)
        try limits.setMaximumLength(-4)
        #expect(limits.minimumLength == 1)
        #expect(limits.maximumLength == 1)
    }

    @Test func normalizeKeepsTheEdgesWhenTrimmingIsOff() {
        #expect(CaptureStages.normalize(" a\r\nb ", trimsWhitespace: false) == " a\nb ")
        #expect(CaptureStages.normalize(" a\r\nb ") == "a\nb")
    }
}
