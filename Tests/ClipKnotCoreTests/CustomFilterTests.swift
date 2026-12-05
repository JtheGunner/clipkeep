import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct CustomFilterTests {
    private func filter(
        _ name: String, shortcut: String? = nil, group: String = "Eigene",
        steps: [FilterStep] = [.builtIn(.trimWhitespace)]
    ) -> CustomFilter {
        CustomFilter(name: name, group: group, shortcut: shortcut, steps: steps)
    }

    // MARK: - Running

    @Test func expandingStepsAbortWithOutputTooLarge() {
        let blowUp = FilterStep.replace(find: "a", with: String(repeating: "a", count: 1_000))
        let custom = filter("Bombe", steps: Array(repeating: blowUp, count: 20))
        let started = Date()
        #expect(throws: CustomFilterError.outputTooLarge) { try custom.apply(to: "aaaa") }
        #expect(Date().timeIntervalSince(started) < PerformanceBudget.limit(2))
    }

    @Test func aSingleHugeReplaceIsRefusedBeforeItIsBuilt() {
        let big = String(repeating: "a", count: 900_000)
        let custom = filter(
            "X", steps: [.replace(find: "a", with: String(repeating: "b", count: 1_000))])
        #expect(throws: CustomFilterError.outputTooLarge) { try custom.apply(to: big) }
    }

    @Test func normalGrowthWithinTheLimitStillWorks() throws {
        let custom = filter("Liste", steps: [.builtIn(.listAsHTML), .prefix("x")])
        #expect(try custom.apply(to: "a\nb").hasPrefix("x<ul>"))
        #expect(CustomFilter.outputLimit(forInputBytes: 500_000) == 5_000_000)
        #expect(CustomFilter.outputLimit(forInputBytes: 10) == 1_000_000)
    }

    @Test func theOutputCapNeverExceedsTheAbsoluteMaximum() {
        #expect(CustomFilter.outputLimit(forInputBytes: 3_000_000) == 8_000_000)
        #expect(CustomFilter.outputLimit(forInputBytes: 4_000_000) == 8_000_000)
    }

    @Test func aHugeInputIsRefusedAtOnce() {
        let custom = filter("X", steps: [.builtIn(.lowercase)])
        let huge = String(repeating: "A", count: CustomFilter.maximumInputBytes + 1)
        let started = Date()
        #expect(throws: CustomFilterError.inputTooLarge) { try custom.apply(to: huge) }
        #expect(Date().timeIntervalSince(started) < PerformanceBudget.limit(1))
    }

    @Test func anInputAtTheLimitStillRuns() throws {
        let custom = filter("X", steps: [.builtIn(.lowercase)])
        let atLimit = String(repeating: "A", count: CustomFilter.maximumInputBytes)
        #expect(try custom.apply(to: atLimit).utf8.count == CustomFilter.maximumInputBytes)
    }

    @Test func stepsRunInOrderWithTheirParameters() throws {
        let custom = filter(
            "Zitat",
            steps: [
                .builtIn(.trimWhitespace), .replace(find: "a", with: "b"), .prefix("> "),
                .suffix("!"),
            ])
        #expect(try custom.apply(to: "  banana ") == "> bbnbnb!")
    }

    @Test func replaceIsLiteralAndCaseSensitive() {
        #expect(FilterStep.replace(find: ".*", with: "x").apply(to: "a.*b A") == "axb A")
    }

    // MARK: - Serialisation

    @Test func exportAndImportRoundTrip() throws {
        var library = CustomFilterLibrary()
        try library.save(
            filter(
                "Liste", shortcut: "Li",
                steps: [.builtIn(.listAsHTML), .replace(find: "<li>", with: "<li class=\"x\">")]))
        try library.save(
            filter("Gross", group: "Text", steps: [.builtIn(.uppercase), .suffix("?")]))
        let data = try library.exportData()

        var other = CustomFilterLibrary()
        let added = try other.importData(data)
        #expect(added.count == 2)
        #expect(other.filters.map(\.name) == library.filters.map(\.name))
        #expect(other.filters.map(\.steps) == library.filters.map(\.steps))
        #expect(other.filters.map(\.shortcut) == ["li", nil])
        #expect(other.filters.map(\.group) == ["Eigene", "Text"])
        #expect(Set(other.filters.map(\.id)).isDisjoint(with: library.filters.map(\.id)))
    }

    @Test func exportCanBeLimitedToChosenFilters() throws {
        var library = CustomFilterLibrary()
        let first = try library.save(filter("A"))
        try library.save(filter("B"))
        var other = CustomFilterLibrary()
        try other.importData(try library.exportData(ids: [first.id]))
        #expect(other.filters.map(\.name) == ["A"])
    }

    @Test func fileUsesReadableStepNames() throws {
        var library = CustomFilterLibrary()
        try library.save(filter("X", steps: [.builtIn(.titleCase), .prefix("p")]))
        let text = String(decoding: try library.exportData(), as: UTF8.self)
        #expect(text.contains("\"clipknot-filters\""))
        #expect(text.contains("\"titleCase\""))
        #expect(text.contains("\"prefix\""))
    }

    @Test func storeKeepsFiltersAcrossARestart() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        var library = CustomFilterLibrary()
        try library.save(filter("A", shortcut: "a1"))
        try CustomFilterStore(settings: SettingsStore(database: try temp.open())).save(library)
        let loaded = try CustomFilterStore(settings: SettingsStore(database: try temp.open()))
            .load()
        #expect(loaded == library)
    }

    @Test func storeStartsEmpty() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let store = CustomFilterStore(settings: SettingsStore(database: try temp.open()))
        #expect(try store.load().filters.isEmpty)
    }

    @Test func unreadableStoredDataThrowsInsteadOfReadingAsEmpty() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("{broken", for: CustomFilterStore.settingsKey)
        #expect(throws: (any Error).self) { try CustomFilterStore(settings: settings).load() }
    }

    // MARK: - Validation

    @Test func nameIsTrimmedAndRequired() throws {
        var library = CustomFilterLibrary()
        #expect(try library.save(filter("  Mein  ")).name == "Mein")
        #expect(throws: CustomFilterError.emptyName) { try library.save(filter("   ")) }
        #expect(throws: CustomFilterError.nameTooLong) {
            try library.save(filter(String(repeating: "n", count: 101)))
        }
    }

    @Test func aFilterNeedsStepsWithinLimitsAndParameters() throws {
        var library = CustomFilterLibrary()
        #expect(throws: CustomFilterError.noSteps) { try library.save(filter("A", steps: [])) }
        #expect(throws: CustomFilterError.tooManySteps) {
            try library.save(
                filter("A", steps: Array(repeating: .builtIn(.lowercase), count: 21)))
        }
        #expect(throws: CustomFilterError.emptyFindText) {
            try library.save(filter("A", steps: [.replace(find: "", with: "x")]))
        }
        #expect(throws: CustomFilterError.parameterTooLong) {
            try library.save(filter("A", steps: [.prefix(String(repeating: "x", count: 1_001))]))
        }
        #expect(library.filters.isEmpty)
    }

    @Test func emptyGroupFallsBackToTheDefaultGroup() throws {
        var library = CustomFilterLibrary()
        #expect(try library.save(filter("A", group: "  ")).group == "Eigene")
    }

    @Test func shortcutIsOneWordAndLowerCased() throws {
        var library = CustomFilterLibrary()
        #expect(try library.save(filter("A", shortcut: " MyKey_1-x ")).shortcut == "mykey_1-x")
        #expect(try library.save(filter("B", shortcut: "  ")).shortcut == nil)
        for bad in ["two words", "a/b", "ä!", String(repeating: "k", count: 33)] {
            #expect(throws: CustomFilterError.invalidShortcut) {
                try library.save(filter("C", shortcut: bad))
            }
        }
    }

    // MARK: - Shortcut conflicts

    @Test func aTakenShortcutIsReportedWithTheHolder() throws {
        var library = CustomFilterLibrary()
        try library.save(filter("Erster", shortcut: "abc"))
        #expect(throws: CustomFilterError.shortcutTaken(shortcut: "abc", holder: "Erster")) {
            try library.save(filter("Zweiter", shortcut: "ABC"))
        }
        #expect(library.filters.count == 1)
    }

    @Test func aFilterMayKeepItsOwnShortcutWhenEdited() throws {
        var library = CustomFilterLibrary()
        var first = try library.save(filter("Erster", shortcut: "abc"))
        first.name = "Umbenannt"
        #expect(try library.save(first).shortcut == "abc")
        #expect(library.filters.count == 1)
    }

    @Test func builtInFilterNamesAreReserved() throws {
        var library = CustomFilterLibrary()
        #expect(
            throws: CustomFilterError.shortcutTaken(
                shortcut: "lowercase", holder: TextFilter.lowercase.title)
        ) {
            try library.save(filter("A", shortcut: "Lowercase"))
        }
    }

    @Test func shortcutLookupIgnoresCaseAndFreesUpOnDelete() throws {
        var library = CustomFilterLibrary()
        let saved = try library.save(filter("A", shortcut: "ab"))
        #expect(library.filter(forShortcut: "AB")?.id == saved.id)
        #expect(library.filter(forShortcut: "  aB \n")?.id == saved.id)
        #expect(library.filter(forShortcut: "") == nil)
        #expect(library.filter(forShortcut: "unknown") == nil)
        try library.delete(id: saved.id)
        #expect(library.filter(forShortcut: "ab") == nil)
        #expect(throws: CustomFilterError.notFound) { try library.delete(id: saved.id) }
        #expect(throws: Never.self) { try library.save(filter("B", shortcut: "ab")) }
    }

    // MARK: - Groups

    @Test func groupsAreSortedAndHoldSortedFilters() throws {
        var library = CustomFilterLibrary()
        try library.save(filter("b", group: "Web"))
        try library.save(filter("A", group: "Web"))
        try library.save(filter("z", group: "alpha"))
        let groups = library.groups
        #expect(groups.map(\.name) == ["alpha", "Web"])
        #expect(groups[1].filters.map(\.name) == ["A", "b"])
    }

    // MARK: - Import errors

    private func importError(_ text: String, into library: CustomFilterLibrary = .init())
        -> FilterImportError?
    {
        var library = library
        do {
            try library.importData(Data(text.utf8))
            return nil
        } catch {
            return error as? FilterImportError
        }
    }

    private func document(version: Int = 1, filters: String) -> String {
        "{\"format\":\"clipknot-filters\",\"version\":\(version),\"filters\":[\(filters)]}"
    }

    private func entry(
        name: String = "N", shortcut: String? = nil, steps: String = "{\"step\":\"lowercase\"}"
    ) -> String {
        let shortcutField = shortcut.map { ",\"shortcut\":\"\($0)\"" } ?? ""
        return
            "{\"id\":\"\(UUID().uuidString)\",\"name\":\"\(name)\",\"group\":\"Eigene\"\(shortcutField),\"steps\":[\(steps)]}"
    }

    @Test func importRejectsFilesThatAreNotFilterFiles() {
        #expect(importError("not json") == .notJSON)
        #expect(importError("") == .notJSON)
        #expect(importError("[1,2]") == .wrongFormat)
        #expect(importError("{\"format\":\"other\",\"version\":1,\"filters\":[]}") == .wrongFormat)
        #expect(importError("{\"filters\":[]}") == .wrongFormat)
        #expect(importError(document(version: 2, filters: "")) == .unsupportedVersion(2))
    }

    @Test func importRejectsAnUnknownStep() {
        let text = document(filters: entry(steps: "{\"step\":\"eval\"}"))
        #expect(importError(text) == .wrongFormat)
    }

    @Test func importRejectsInvalidFiltersAndNamesThePosition() {
        let text = document(filters: entry(name: "Gut") + "," + entry(name: "  "))
        #expect(importError(text) == .invalidFilter(position: 2, reason: .emptyName))
        let noSteps = document(filters: entry(steps: ""))
        #expect(importError(noSteps) == .invalidFilter(position: 1, reason: .noSteps))
    }

    @Test func importRejectsAShortcutThatIsTaken() throws {
        var library = CustomFilterLibrary()
        try library.save(filter("Vorhanden", shortcut: "ab"))
        let text = document(filters: entry(name: "Neu", shortcut: "AB"))
        #expect(
            importError(text, into: library)
                == .invalidFilter(
                    position: 1, reason: .shortcutTaken(shortcut: "ab", holder: "Vorhanden")))
    }

    @Test func importRejectsTwoFiltersWithTheSameShortcutOrName() {
        let sameShortcut = document(
            filters: entry(name: "A", shortcut: "x") + "," + entry(name: "B", shortcut: "x"))
        #expect(
            importError(sameShortcut)
                == .invalidFilter(position: 2, reason: .shortcutTaken(shortcut: "x", holder: "A")))
        let sameName = document(filters: entry(name: "A") + "," + entry(name: "a"))
        #expect(importError(sameName) == .duplicateName("a"))
    }

    @Test func aRejectedImportAddsNothing() throws {
        var library = CustomFilterLibrary()
        let text = document(filters: entry(name: "Gut") + "," + entry(name: ""))
        #expect(throws: FilterImportError.self) { try library.importData(Data(text.utf8)) }
        #expect(library.filters.isEmpty)
    }

    @Test func importRejectsATooLargeFile() {
        let big = String(repeating: " ", count: CustomFilterLibrary.maximumImportBytes + 1)
        #expect(importError(big) == .tooLarge)
    }

    @Test func importRenamesAnExistingName() throws {
        var library = CustomFilterLibrary()
        try library.save(filter("Liste"))
        try library.importData(Data(document(filters: entry(name: "liste")).utf8))
        #expect(library.filters.map(\.name) == ["Liste", "liste (importiert)"])
    }

    @Test func importRenamesALongExistingNameWithinTheLimit() throws {
        var library = CustomFilterLibrary()
        let longName = String(repeating: "x", count: CustomFilterLibrary.maximumNameLength)
        try library.save(filter(longName))
        try library.importData(Data(document(filters: entry(name: longName)).utf8))
        #expect(library.filters.count == 2)
        #expect(
            library.filters.allSatisfy { $0.name.count <= CustomFilterLibrary.maximumNameLength })
        #expect(library.filters[1].name.hasSuffix(" (importiert)"))
    }
}
