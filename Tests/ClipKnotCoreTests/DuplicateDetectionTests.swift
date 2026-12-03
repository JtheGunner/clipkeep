import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct SimHashTests {
    private let base =
        "The quick brown fox jumps over the lazy dog while the sun sets slowly behind the old "
        + "stone bridge and the river keeps flowing towards the distant sea every single evening"

    @Test func sameTextGivesSameFingerprint() {
        #expect(SimHash.fingerprint(of: base) == SimHash.fingerprint(of: base))
    }

    @Test func caseAndWhitespaceDoNotChangeTheFingerprint() {
        let noisy = "  " + base.uppercased().replacingOccurrences(of: " ", with: "\n  ") + "\n"
        #expect(SimHash.fingerprint(of: base) == SimHash.fingerprint(of: noisy))
    }

    @Test func shortTextHasNoFingerprint() {
        #expect(SimHash.fingerprint(of: "just a few words") == nil)
        #expect(SimHash.fingerprint(of: "") == nil)
    }

    @Test func smallEditStaysCloseAndUnrelatedTextIsFar() throws {
        let edited = base.replacingOccurrences(of: "lazy", with: "sleepy")
        let unrelated =
            "Quarterly revenue grew by twelve percent as subscription renewals offset the decline "
            + "in hardware sales across all European regions during the second half of the fiscal year"
        let original = try #require(SimHash.fingerprint(of: base))
        let near = SimHash.distance(original, try #require(SimHash.fingerprint(of: edited)))
        let far = SimHash.distance(original, try #require(SimHash.fingerprint(of: unrelated)))
        #expect(near <= DuplicateConfiguration.maximumDistanceLimit)
        #expect(far > near)
        #expect(far >= 16)
    }

    @Test func chineseJapaneseAndKoreanTextHasAFingerprintPerCharacter() throws {
        let chinese = "今天我们讨论了剪贴板历史工具的搜索功能以及如何把密码安全地保存在钥匙串里"
        let edited = chinese.replacingOccurrences(of: "搜索", with: "排序")
        let unrelated = "季度收入增长了百分之十二因为订阅续费抵消了硬件销售在欧洲各地区的下降趋势明显"
        let original = try #require(SimHash.fingerprint(of: chinese))
        let near = SimHash.distance(original, try #require(SimHash.fingerprint(of: edited)))
        let far = SimHash.distance(original, try #require(SimHash.fingerprint(of: unrelated)))
        #expect(near < far)
        #expect(near <= DuplicateConfiguration.maximumDistanceLimit)
        #expect(SimHash.fingerprint(of: "これは短い文") == nil)
        #expect(SimHash.fingerprint(of: "한국어로 쓴 짧은 문장입니다 정말로") != nil)
    }

    @Test func hugeTextIsBounded() {
        let huge = String(repeating: "alpha beta gamma delta ", count: 200_000)
        #expect(SimHash.fingerprint(of: huge) != nil)
    }

    @Test func bandsPartitionAllBits() throws {
        let fingerprint: UInt64 = 0xDEAD_BEEF_CAFE_F00D
        let values = FingerprintBands.values(of: fingerprint)
        #expect(values.count == FingerprintBands.count)
        var rebuilt: UInt64 = 0
        for (band, value) in values.enumerated() {
            rebuilt |= UInt64(value) << UInt64(band * 64 / FingerprintBands.count)
        }
        #expect(rebuilt == fingerprint)
    }
}

@Suite struct DuplicateDetectionTests {
    private let article =
        "Release notes for the clipboard tool: the search now supports substring matching, "
        + "the history keeps frequently used snippets longer and the menu bar icon shows paused state. "
        + "Secrets are detected before anything is stored and parked in the keychain until they can "
        + "be moved to the password manager. Sessions group copies that happen close together in time "
        + "and topics collect related snippets from different sessions so that a day of research "
        + "can be reopened later without scrolling through thousands of unrelated entries again."

    private func makeStore(_ configuration: DuplicateConfiguration = .default) throws -> (
        ContentStore, TemporaryDatabase
    ) {
        let temp = try TemporaryDatabase()
        return (ContentStore(database: try temp.open(), duplicates: configuration), temp)
    }

    @Test func exactDuplicateReusesTheContentAndCountsOccurrences() throws {
        let (store, temp) = try makeStore()
        defer { temp.remove() }
        let first = try store.record(text: article)
        let second = try store.record(text: article)
        #expect(first.contentID == second.contentID)
        #expect(try store.occurrenceCount(contentID: first.contentID) == 2)
        #expect(try store.duplicateLinks(of: first.contentID).isEmpty)
    }

    @Test func normalizedDuplicateIsLinkedAndBothTextsSurvive() throws {
        let (store, temp) = try makeStore()
        defer { temp.remove() }
        let first = try store.record(text: "Hello   World")
        let second = try store.record(text: "hello world\n")
        #expect(first.contentID != second.contentID)
        let links = try store.duplicateLinks(of: second.contentID)
        #expect(
            links == [
                DuplicateLink(
                    contentID: second.contentID, relatedID: first.contentID, kind: .normalized,
                    distance: 0)
            ])
        #expect(try store.duplicateLinks(of: first.contentID) == links)
    }

    @Test func graduallyExtendedTextIsLinkedAsNearDuplicate() throws {
        let (store, temp) = try makeStore(DuplicateConfiguration(maximumDistance: 8))
        defer { temp.remove() }
        let first = try store.record(text: article)
        let second = try store.record(text: article + " The exporter now writes markdown files.")
        let links = try store.duplicateLinks(of: second.contentID)
        #expect(links.count == 1)
        #expect(links.first?.kind == .near)
        #expect(links.first?.relatedID == first.contentID)
        #expect(try store.occurrenceCount(contentID: first.contentID) == 1)
        #expect(try store.occurrenceCount(contentID: second.contentID) == 1)
    }

    @Test func unrelatedTextIsNotLinked() throws {
        let (store, temp) = try makeStore()
        defer { temp.remove() }
        _ = try store.record(text: article)
        let other = try store.record(
            text:
                "Quarterly revenue grew by twelve percent as subscription renewals offset the decline "
                + "in hardware sales across all European regions during the second half of the year"
        )
        #expect(try store.duplicateLinks(of: other.contentID).isEmpty)
    }

    @Test func thresholdZeroOnlyLinksIdenticalFingerprints() throws {
        let (store, temp) = try makeStore(DuplicateConfiguration(maximumDistance: 0))
        defer { temp.remove() }
        _ = try store.record(text: article)
        let edited = try store.record(
            text: article.replacingOccurrences(of: "menu bar", with: "status bar"))
        let links = try store.duplicateLinks(of: edited.contentID)
        #expect(links.isEmpty)
        let reformatted = try store.record(text: "\n" + article.uppercased() + "  ")
        #expect(try store.duplicateLinks(of: reformatted.contentID).allSatisfy { $0.distance == 0 })
        #expect(try !store.duplicateLinks(of: reformatted.contentID).isEmpty)
    }

    @Test func linkCountIsCapped() throws {
        let (store, temp) = try makeStore(
            DuplicateConfiguration(maximumDistance: 8, maximumLinks: 2))
        defer { temp.remove() }
        for suffix in ["one", "two", "three", "four"] {
            _ = try store.record(text: article + " " + suffix)
        }
        let last = try store.record(text: article + " five")
        #expect(
            try store.duplicateLinks(of: last.contentID).filter { $0.contentID == last.contentID }
                .count <= 2)
    }

    @Test func configurationClampsOutOfRangeValues() {
        #expect(DuplicateConfiguration(maximumDistance: 99).maximumDistance == 8)
        #expect(DuplicateConfiguration(maximumDistance: -3).maximumDistance == 0)
        #expect(DuplicateConfiguration(maximumLinks: -1).maximumLinks == 0)
    }

    @Test func deletingContentRemovesItsBandsAndLinks() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(
            database: database, duplicates: DuplicateConfiguration(maximumDistance: 8))
        let first = try store.record(text: article)
        let second = try store.record(text: article + " plus one more sentence about exports")
        try database.write {
            try $0.execute("DELETE FROM contents WHERE id = ?", [.int(first.contentID)])
        }
        #expect(try store.duplicateLinks(of: second.contentID).isEmpty)
        let bands = try database.read {
            try $0.query(
                "SELECT count(*) FROM content_bands WHERE content_id = ?", [.int(first.contentID)]
            ) { $0.int(0) }
        }
        #expect(bands == [0])
    }

    @Test func defaultConfigurationLinksAOneWordEdit() throws {
        let (store, temp) = try makeStore()
        defer { temp.remove() }
        let first = try store.record(text: article)
        let edited = try store.record(
            text: article.replacingOccurrences(of: "menu bar", with: "status bar"))
        let links = try store.duplicateLinks(of: edited.contentID)
        #expect(links.map(\.relatedID) == [first.contentID])
        #expect(links.first?.kind == .near)
        // The older content sees the same link.
        #expect(try store.duplicateLinks(of: first.contentID) == links)
    }

    @Test func bandLookupFindsFingerprintsDifferingInEveryBand() throws {
        // One flipped bit per band is the worst case for the pigeonhole argument.
        let base: UInt64 = 0x0123_4567_89AB_CDEF
        var flipped = base
        for band in 0..<8 { flipped ^= 1 << UInt64(band * 64 / FingerprintBands.count) }
        #expect(SimHash.distance(base, flipped) == 8)
        let shared = zip(FingerprintBands.values(of: base), FingerprintBands.values(of: flipped))
            .filter { $0 == $1 }.count
        #expect(shared >= 1)
    }

    @Test func nearDuplicatesAreFoundInABucketLargerThanFiveHundred() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let target = try store.record(text: article)
        // Hundreds of newer rows that share the target's first band value.
        let fingerprint = try #require(SimHash.fingerprint(of: article))
        let sharedBand = FingerprintBands.values(of: fingerprint)[0]
        try database.write { connection in
            for id in 1...800 {
                let hash = Int64(bitPattern: ~fingerprint) & ~0x7F | sharedBand
                try connection.execute(
                    "INSERT INTO contents (hash, normalized_hash, text, kind, first_seen_at, simhash) VALUES (?, ?, 'x', 'text', 0, ?)",
                    [.text("filler\(id)"), .text("filler\(id)"), .int(hash)])
                try connection.execute(
                    "INSERT INTO content_bands (content_id, band, value, simhash) VALUES (?, 0, ?, ?)",
                    [.int(connection.lastInsertRowID), .int(sharedBand), .int(hash)])
            }
        }
        let edited = try store.record(
            text: article.replacingOccurrences(of: "menu bar", with: "status bar"))
        #expect(
            try store.duplicateLinks(of: edited.contentID).map(\.relatedID).contains(
                target.contentID))
    }

    @Test func manyNearIdenticalTextsDoNotSlowDownEachOther() throws {
        // Storing many near-identical texts is slow in itself, so a fixed wall-clock budget
        // mostly measures the CI runner. Linking is compared with the same import without
        // linking on the same machine instead: an unbounded candidate search made it more than
        // twice as slow, the bounded one adds little.
        let count = 1_000
        // CPU time of the calling thread instead of wall-clock time: waiting for a busy CPU or
        // the disk, and other tests running in parallel in this process, stretch the wall clock
        // without this code doing more work. The store runs its queries synchronously on the
        // calling thread, so its work is counted here; the CPU share check below fails loudly
        // if that ever stops being true.
        func threadCPUSeconds() -> Double {
            var spec = timespec()
            clock_gettime(CLOCK_THREAD_CPUTIME_ID, &spec)
            return Double(spec.tv_sec) + Double(spec.tv_nsec) / 1e9
        }
        func importTexts(_ configuration: DuplicateConfiguration) throws -> (
            seconds: Double, cpuShare: Double, links: [DuplicateLink]
        ) {
            let (store, temp) = try makeStore(configuration)
            defer { temp.remove() }
            let cpuStarted = threadCPUSeconds()
            let wallStarted = Date()
            var last: RecordedCopy?
            for number in 0..<count {
                last = try store.record(text: article + " revision \(number)")
            }
            let seconds = threadCPUSeconds() - cpuStarted
            let wallSeconds = Date().timeIntervalSince(wallStarted)
            return (
                seconds, seconds / wallSeconds,
                try store.duplicateLinks(of: try #require(last).contentID)
            )
        }
        // Every variant runs several times, alternating, and the fastest run counts: noise only
        // ever makes a run slower, and an unbounded search is slower in every run, so a real
        // regression stays visible.
        var withLinking = try importTexts(.default)
        var withoutLinking = try importTexts(DuplicateConfiguration(maximumLinks: 0))
        var bestCPUShare = withoutLinking.cpuShare
        for _ in 1..<3 {
            let nextWithLinking = try importTexts(.default)
            let nextWithoutLinking = try importTexts(DuplicateConfiguration(maximumLinks: 0))
            withLinking.seconds = min(withLinking.seconds, nextWithLinking.seconds)
            withoutLinking.seconds = min(withoutLinking.seconds, nextWithoutLinking.seconds)
            bestCPUShare = max(bestCPUShare, nextWithoutLinking.cpuShare)
        }
        // The import is CPU bound, so its wall time shows up as thread CPU time. Work that ran on
        // another thread leaves a share near zero; the bound is low so that a busy runner, which
        // stretches wall time but not CPU time, cannot trip it.
        #expect(bestCPUShare >= 0.2)
        // Like every other timing budget, the ratio is only judged in release builds: a debug
        // build on a busy runner says nothing about the cost of the search.
        #expect(!PerformanceBudget.isEnforced || withLinking.seconds < withoutLinking.seconds * 1.5)
        #expect(!withLinking.links.isEmpty)
        #expect(withLinking.links.count <= DuplicateConfiguration.default.maximumLinks)
    }

    @Test func bandsAreIndexedEvenWhileLinkingIsOff() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let first = try ContentStore(
            database: database, duplicates: DuplicateConfiguration(maximumLinks: 0)
        )
        .record(text: article)
        let second = try ContentStore(database: database)
            .record(text: article.replacingOccurrences(of: "menu bar", with: "status bar"))
        #expect(
            try ContentStore(database: database).duplicateLinks(of: second.contentID)
                .map(\.relatedID) == [first.contentID])
    }

    @Test func backfillIndexesContentsStoredBeforeFingerprinting() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let old = try store.record(text: article)
        try database.write { connection in
            try connection.execute("DELETE FROM content_bands")
            try connection.execute("UPDATE contents SET simhash = NULL")
        }
        #expect(try store.indexUnfingerprintedContents() == 1)
        #expect(try store.indexUnfingerprintedContents() == 0)
        let edited = try store.record(
            text: article.replacingOccurrences(of: "menu bar", with: "status bar"))
        #expect(try store.duplicateLinks(of: edited.contentID).map(\.relatedID) == [old.contentID])
    }

    @Test func differentUnicodeCompositionIsTheSameEntry() throws {
        let (store, temp) = try makeStore()
        defer { temp.remove() }
        let composed = try store.record(text: "Caf\u{E9}")
        let decomposed = try store.record(text: "Cafe\u{301}")
        #expect(decomposed.contentID == composed.contentID)
        #expect(!decomposed.isNewContent)
    }

    @Test func differentCaseAndCompositionIsANormalizedDuplicate() throws {
        let (store, temp) = try makeStore()
        defer { temp.remove() }
        let composed = try store.record(text: "Caf\u{E9}")
        let decomposed = try store.record(text: "CAFE\u{301}")
        #expect(
            try store.duplicateLinks(of: decomposed.contentID).first?.relatedID
                == composed.contentID)
    }
}
