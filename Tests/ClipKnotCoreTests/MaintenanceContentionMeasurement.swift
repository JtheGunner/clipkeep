import Foundation
import Testing

@testable import ClipKnotCore

/// How long does typing wait while maintenance runs? Prints a report; it asserts nothing about
/// time and only runs on request, with generated data in a throwaway database:
///
///     CLIPKNOT_MEASURE_CONTENTION=1 ./scripts/test.sh -c release -Xswiftc -enable-testing \
///         --no-parallel --filter MaintenanceContentionMeasurement
///
/// A search is noticeably delayed when its longest run during a maintenance step exceeds the p95
/// of the same query without maintenance by more than 100 ms (release build, 100'000 contents).
@Suite(
    .enabled(if: ProcessInfo.processInfo.environment["CLIPKNOT_MEASURE_CONTENTION"] != nil),
    .serialized)
struct MaintenanceContentionMeasurement {
    @Test(arguments: [10_000, 100_000])
    func searchAndWriteDelaysDuringMaintenance(contentCount: Int) async throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let now = Date()
        let setup = try ContinuousClock().measure {
            try ContentionData.insert(contentCount, into: database, now: now)
            try SessionService(database: database).rebuild()
        }

        let sessionCount = try database.read {
            try $0.query("SELECT count(*) FROM sessions") { $0.int(0) }.first ?? 0
        }
        report("")
        report(
            "=== \(contentCount) contents, \(contentCount * 2) copy events, \(sessionCount) sessions"
                + " (setup \(milliseconds(setup)) ms)")

        let probe = ContentionProbe(
            search: PaletteSearch(database: database),
            actions: ItemActions(database: database), pinnedContentID: Int64(contentCount))
        let baseline = try await probe.run { try await Task.sleep(for: .seconds(6)) }
        report(baseline: baseline)

        let sessions = SessionService(database: database)
        let ranking = RankingService(database: database)
        let topics = TopicService(database: database)
        let store = ContentStore(database: database)

        func step(_ name: String, _ work: @escaping @Sendable () throws -> String) async throws {
            let measured = try await probe.run {
                try await Task.detached(priority: .utility) { try work() }.value
            }
            report(step: name, measured, baseline: baseline)
        }

        try await step("purge (deletes + full rebuild)") {
            let purged = try ItemActions(database: database).purgeDeleted(
                olderThanDays: MaintenanceService.undoWindowDays, now: now)
            return "\(purged) purged"
        }
        let expiryDays = ContentionData.expiryDays(contentCount, now: now)
        try await step("expiry (deletes + full rebuild)") {
            "\(try ranking.deleteExpired(olderThanDays: expiryDays, now: now)) expired"
        }
        try await step("full session rebuild") { "\(try sessions.rebuild()) sessions" }
        try await step("ranking, first run") {
            "\(try ranking.refreshAll(now: now)) tier changes"
        }
        try await step("ranking, one hour later") {
            "\(try ranking.refreshAll(now: now.addingTimeInterval(3_600))) tier changes"
        }
        try await step("topics, first run (500 sessions)") {
            "\(try topics.cluster(now: now)) placed"
        }
        try await step("topics, backlog until empty") {
            var runs = 0
            var placed = 0
            var last: Int
            repeat {
                last = try topics.cluster(now: now)
                placed += last
                runs += 1
            } while last > 0
            return "\(placed) placed in \(runs) runs"
        }
        try ContentionData.copyRecently(into: store, now: now)
        try await step("topics, normal case (few new sessions)") {
            "\(try topics.cluster(now: now)) placed"
        }
        try sessions.rebuild()
        try await step("topics, hourly run after a rebuild") {
            "\(try topics.cluster(now: now)) placed"
        }
        try await step("index") {
            var indexed = 0
            for _ in 0..<50 {
                let done = try store.indexUnfingerprintedContents()
                if done == 0 { break }
                indexed += done
            }
            return "\(indexed) indexed"
        }
        // Tells a search that waits for a write from one that is only slower next to other database
        // work in the process: nothing here writes.
        try await step("control: reads on the writer only") {
            let until = Date().addingTimeInterval(10)
            var reads = 0
            while Date() < until {
                _ = try database.read {
                    try $0.query(
                        """
                        SELECT text FROM contents WHERE id IN (
                            SELECT content_id FROM copy_events WHERE session_id = ?)
                        """, [.int(Int64(reads) % sessionCount + 1)]
                    ) { $0.text(0) }
                }
                reads += 1
            }
            return "\(reads) reads"
        }
    }

    private func report(_ line: String) {
        print("[contention] \(line)")
    }

    private func report(baseline: ContentionProbe.Result<Void>) {
        for query in ContentionProbe.queries {
            let samples = baseline.searches[query.name] ?? []
            report(
                "baseline \(query.name): n=\(samples.count) median=\(format(percentile(samples, 0.5)))"
                    + " p95=\(format(percentile(samples, 0.95))) max=\(format(samples.max()))")
        }
        report(
            "baseline pin write: p95=\(format(percentile(baseline.writes, 0.95)))"
                + " max=\(format(baseline.writes.max()))")
    }

    private func report(
        step name: String, _ measured: ContentionProbe.Result<String>,
        baseline: ContentionProbe.Result<Void>
    ) {
        var parts = ["\(name) [\(measured.value)]: total=\(format(measured.total))"]
        for query in ContentionProbe.queries {
            let samples = measured.searches[query.name] ?? []
            guard let longest = samples.max(),
                let p95 = percentile(baseline.searches[query.name] ?? [], 0.95)
            else {
                parts.append("\(query.name)=-")
                continue
            }
            let verdict = longest - p95 > 100 ? " NOTICEABLE" : ""
            let slow = samples.filter { $0 - p95 > 100 }.count
            parts.append(
                "\(query.name): median=\(format(percentile(samples, 0.5))) max=\(format(longest))"
                    + " delta=\(format(longest - p95)) slow=\(slow)/\(samples.count)\(verdict)")
        }
        parts.append("pin max=\(format(measured.writes.max())) n=\(measured.writes.count)")
        report(parts.joined(separator: " | "))
    }

    private func percentile(_ samples: [Double], _ fraction: Double) -> Double? {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return nil }
        return sorted[min(Int(Double(sorted.count) * fraction), sorted.count - 1)]
    }

    private func format(_ value: Double?) -> String {
        value.map { String(format: "%.1fms", $0) } ?? "-"
    }

    private func milliseconds(_ duration: Duration) -> Int {
        Int(ContentionProbe.milliseconds(duration))
    }
}

/// Searches every 20 ms on one thread, like typing, and pins on another every 100 ms, while the
/// given work runs.
private struct ContentionProbe: Sendable {
    struct Query: Sendable {
        let name: String
        let text: String
    }

    struct Result<Value> {
        var value: Value
        var total: Double
        var searches: [String: [Double]]
        var writes: [Double]
    }

    static let queries = [
        Query(name: "rare", text: ContentionData.rareTerm),
        Query(name: "common", text: ContentionData.commonTerm),
        Query(name: "empty", text: ""),
    ]

    let search: PaletteSearch
    let actions: ItemActions
    let pinnedContentID: Int64

    func run<Value>(_ work: () async throws -> Value) async throws -> Result<Value> {
        let samples = Samples()
        let searcher = thread(samples, every: 0.02) { iteration in
            let query = Self.queries[iteration % Self.queries.count]
            let duration = try ContinuousClock().measure {
                _ = try search.rows(for: query.text)
            }
            samples.add(search: query.name, Self.milliseconds(duration))
        }
        let writer = thread(samples, every: 0.1) { iteration in
            let duration = try ContinuousClock().measure {
                try actions.setPinned(iteration % 2 == 0, contentID: pinnedContentID)
            }
            samples.add(write: Self.milliseconds(duration))
        }
        let clock = ContinuousClock()
        let start = clock.now
        let value = try await work()
        let total = Self.milliseconds(clock.now - start)
        samples.stop()
        join(searcher, writer)
        if let failure = samples.failure { throw failure }
        return Result(
            value: value, total: total, searches: samples.searches, writes: samples.writes)
    }

    /// Synchronous, because a semaphore must not be awaited in an asynchronous context.
    private func join(_ finished: DispatchSemaphore...) {
        for semaphore in finished { semaphore.wait() }
    }

    static func milliseconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) * 1_000 + Double(attoseconds) / 1e15
    }

    private func thread(
        _ samples: Samples, every interval: TimeInterval,
        _ body: @escaping @Sendable (Int) throws -> Void
    ) -> DispatchSemaphore {
        let finished = DispatchSemaphore(value: 0)
        let thread = Thread {
            var iteration = 0
            while !samples.isStopped {
                do { try body(iteration) } catch { samples.fail(error) }
                iteration += 1
                Thread.sleep(forTimeInterval: interval)
            }
            finished.signal()
        }
        // The searching stands for the main thread.
        thread.qualityOfService = .userInteractive
        thread.start()
        return finished
    }

    private final class Samples: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        private var storedSearches: [String: [Double]] = [:]
        private var storedWrites: [Double] = []
        private var storedFailure: Error?

        var isStopped: Bool { lock.withLock { stopped } }
        var searches: [String: [Double]] { lock.withLock { storedSearches } }
        var writes: [Double] { lock.withLock { storedWrites } }
        var failure: Error? { lock.withLock { storedFailure } }

        func stop() { lock.withLock { stopped = true } }
        func add(search: String, _ value: Double) {
            lock.withLock { storedSearches[search, default: []].append(value) }
        }
        func add(write: Double) { lock.withLock { storedWrites.append(write) } }
        func fail(_ error: Error) {
            lock.withLock {
                storedFailure = error
                stopped = true
            }
        }
    }
}

/// Generated history: two copies per content in blocks of 20 that become one session each, with
/// repositories, domains and tickets on part of the contents.
private enum ContentionData {
    static let rareTerm = "quokka"
    static let commonTerm = "deploy"

    private static let sessionSize = 20
    private static let secondsBetweenCopies = 60.0
    private static let secondsBetweenSessions = 45.0 * 60
    private static let deletedEvery = 500
    private static let unfingerprinted = 10_000
    private static let words = [
        "server", "invoice", "kubernetes", "meeting", "token", "branch", "release", "query",
        "customer", "migration", "docker", "login", "report", "config", "schema", "ticket",
        "review", "backup", "network", "button", "update", "index", "session", "export",
    ]
    private static let apps = ["com.apple.Terminal", "com.apple.Safari", "com.apple.dt.Xcode"]

    /// The time of copy number `index` of `total`, the last one a day before `now`.
    private static func time(ofCopy index: Int, total: Int, now: Date) -> Double {
        func offset(_ index: Int) -> Double {
            Double(index) * secondsBetweenCopies
                + Double(index / sessionSize) * secondsBetweenSessions
        }
        return now.timeIntervalSince1970 - 86_400 - offset(total - 1) + offset(index)
    }

    /// A retention that lets the oldest percent of the contents expire.
    static func expiryDays(_ count: Int, now: Date) -> Double {
        // The latest copy of content `i` is copy number `count + i`.
        let cutoff = time(ofCopy: count + count / 100, total: count * 2, now: now)
        return (now.timeIntervalSince1970 - cutoff) / 86_400
    }

    static func insert(_ count: Int, into database: Database, now: Date) throws {
        var random = SeededGenerator(state: 204)
        try database.write { connection in
            for index in 0..<count {
                var parts = (0..<Int.random(in: 5...40, using: &random)).map { _ in
                    words.randomElement(using: &random) ?? "text"
                }
                if index % 2 == 0 { parts.insert(commonTerm, at: parts.count / 2) }
                if index % (count / 20) == 7 { parts.append(rareTerm) }
                let text = parts.joined(separator: " ") + " #\(index)"
                let isDeleted = index % deletedEvery == 3
                try connection.execute(
                    """
                    INSERT INTO contents
                        (id, hash, normalized_hash, text, search_text, kind, first_seen_at,
                         last_copied_at, simhash, deleted_at)
                    VALUES (?, ?, ?, ?, ?, 'text', ?, ?, ?, ?)
                    """,
                    [
                        .int(Int64(index + 1)), .text(ContentHashing.canonicalHash(text)),
                        .text(ContentHashing.normalizedHash(text)), .text(text),
                        .text(SearchText.fold(text)),
                        .double(time(ofCopy: index, total: count * 2, now: now)),
                        .double(time(ofCopy: count + index, total: count * 2, now: now)),
                        index >= count - unfingerprinted ? .null : .int(0),
                        isDeleted ? SQLValue(now.addingTimeInterval(-40 * 86_400)) : .null,
                    ])
                try insertEntities(of: index, in: connection)
            }
            for copy in 0..<(count * 2) {
                let block = copy % count / sessionSize
                try connection.execute(
                    """
                    INSERT INTO copy_events
                        (content_id, copied_at, app_bundle_id, app_name, window_title, url)
                    VALUES (?, ?, ?, 'App', 'Window', ?)
                    """,
                    [
                        .int(Int64(copy % count + 1)),
                        .double(time(ofCopy: copy, total: count * 2, now: now)),
                        .text(apps[block % apps.count]),
                        block % 4 == 0 ? .text("https://site\(block % 50).example/page") : .null,
                    ])
            }
        }
    }

    /// One repository per block of contents, so the entities of a session belong together.
    private static func insertEntities(of index: Int, in connection: Connection) throws {
        let block = index / sessionSize
        var entities: [(String, String)] = []
        if index % 3 == 0 { entities.append(("repo", "github.com/acme/project\(block % 80)")) }
        if index % 5 == 0 { entities.append(("domain", "site\(block % 50).example")) }
        if index % 7 == 0 { entities.append(("ticket", "ABC-\(block % 300)")) }
        for (kind, value) in entities {
            try connection.execute(
                "INSERT INTO entities (content_id, kind, value) VALUES (?, ?, ?)",
                [.int(Int64(index + 1)), .text(kind), .text(value)])
        }
    }

    /// Three settled sessions after the generated history.
    static func copyRecently(into store: ContentStore, now: Date) throws {
        for session in 0..<3 {
            for copy in 0..<5 {
                _ = try store.record(
                    text: "recent \(words[session]) \(words[copy]) note \(session)-\(copy)",
                    copiedAt: now.addingTimeInterval(Double(session - 4) * 7_200 + Double(copy)),
                    context: CopyContext(appBundleID: apps[0]))
            }
        }
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
