import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ShortcutConfigurationTests {
    private let controlOption: ShortcutModifiers = [.control, .option]

    @Test func defaultsAreDistinctAndKeepTheKnownCombinations() {
        let standard = ShortcutConfiguration.standard
        #expect(Set(standard.assignments.values).count == ShortcutAction.allCases.count)
        #expect(standard.shortcut(for: .openPalette).display == "⌃⌥V")
        #expect(standard.shortcut(for: .openSnippetPalette).display == "⌃⌥S")
        #expect(standard.shortcut(for: .pasteNextQueued).display == "⌃⌥N")
        #expect(standard.shortcut(for: .newNote).display == "⌃⌥K")
        #expect(standard.shortcut(for: .pastePreviousItem).display == "⌃⌥P")
        #expect(standard.shortcut(for: .pasteWithLastFilter).display == "⌃⌥F")
    }

    @Test func menuKeyCharacterIsALowercaseLetterOrNil() {
        #expect(ShortcutConfiguration.standard.shortcut(for: .openPalette).menuKeyCharacter == "v")
        #expect(KeyShortcut(keyCode: 126, modifiers: .command).menuKeyCharacter == nil)
        #expect(KeyShortcut(keyCode: 49, modifiers: .command).menuKeyCharacter == nil)
    }

    @Test func hotKeyIdentifiersAreUnique() {
        let identifiers = ShortcutAction.allCases.map(\.hotKeyIdentifier)
        #expect(Set(identifiers).count == identifiers.count)
    }

    @Test func assigningChangesOnlyThatAction() throws {
        let shortcut = KeyShortcut(keyCode: 11, modifiers: controlOption)
        let changed = try ShortcutConfiguration.standard.assigning(shortcut, to: .pastePreviousItem)
        #expect(changed.shortcut(for: .pastePreviousItem) == shortcut)
        #expect(changed.shortcut(for: .openPalette) == ShortcutAction.openPalette.defaultShortcut)
    }

    @Test func aCombinationOfAnotherActionIsAConflict() {
        let taken = ShortcutAction.openPalette.defaultShortcut
        #expect(
            ShortcutConfiguration.standard.problem(assigning: taken, to: .pastePreviousItem)
                == .alreadyAssigned(to: .openPalette))
        #expect(throws: ShortcutProblem.alreadyAssigned(to: .openPalette)) {
            try ShortcutConfiguration.standard.assigning(taken, to: .pasteWithLastFilter)
        }
    }

    @Test func keepingTheOwnCombinationIsNoConflict() {
        let own = ShortcutAction.newNote.defaultShortcut
        #expect(ShortcutConfiguration.standard.problem(assigning: own, to: .newNote) == nil)
    }

    @Test func aShortcutWithoutASafeModifierIsRejected() {
        let plain = KeyShortcut(keyCode: 9, modifiers: [])
        let shiftOnly = KeyShortcut(keyCode: 9, modifiers: .shift)
        for shortcut in [plain, shiftOnly] {
            #expect(
                ShortcutConfiguration.standard.problem(assigning: shortcut, to: .newNote)
                    == .needsModifier)
        }
        let optionShift = KeyShortcut(keyCode: 9, modifiers: [.option, .shift])
        #expect(ShortcutConfiguration.standard.problem(assigning: optionShift, to: .newNote) == nil)
    }

    @Test func optionAloneWithALetterIsAllowed() throws {
        let optionV = KeyShortcut(keyCode: 9, modifiers: .option)
        #expect(ShortcutConfiguration.standard.problem(assigning: optionV, to: .openPalette) == nil)
        let configuration = try ShortcutConfiguration.standard.assigning(
            optionV, to: .openPalette)
        #expect(configuration.shortcut(for: .openPalette) == optionV)
    }

    @Test(arguments: [49, 36, 51, 48, 53, 123, 124, 125, 126, 24, 27])
    func optionAloneWithATypingKeyIsRejected(keyCode: Int) {
        let shortcut = KeyShortcut(keyCode: keyCode, modifiers: .option)
        #expect(
            ShortcutConfiguration.standard.problem(assigning: shortcut, to: .openPalette)
                == .needsModifier)
    }

    @Test func optionWithEveryLetterAndDigitIsAllowed() {
        // ANSI key codes of a-z and 0-9.
        let letterAndDigitCodes = [
            0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 31, 32, 34, 35, 37, 38, 40,
            45, 46, 18, 19, 20, 21, 22, 23, 25, 26, 28, 29,
        ]
        #expect(letterAndDigitCodes.count == 36)
        for code in letterAndDigitCodes {
            let shortcut = KeyShortcut(keyCode: code, modifiers: .option)
            #expect(
                ShortcutConfiguration.standard.problem(assigning: shortcut, to: .openPalette)
                    != .needsModifier, "key code \(code)")
        }
    }

    @Test func theMessageExplainsTheAllowedModifiers() {
        #expect(
            ShortcutProblem.needsModifier.message
                == "Der Kurzbefehl braucht ⌃ oder ⌘ (oder ⌥ mit einem Buchstaben oder einer Ziffer)."
        )
    }

    @Test func systemCombinationsAreRejected() {
        let spotlight = KeyShortcut(keyCode: 49, modifiers: .command)
        #expect(
            ShortcutConfiguration.standard.problem(assigning: spotlight, to: .newNote)
                == .reservedBySystem)
    }

    @Test func chosenCombinationsMayBeSwapped() throws {
        let configuration = try ShortcutConfiguration(chosen: [
            .openPalette: ShortcutAction.openSnippetPalette.defaultShortcut,
            .openSnippetPalette: ShortcutAction.openPalette.defaultShortcut,
        ])
        #expect(configuration.shortcut(for: .openPalette).display == "⌃⌥S")
        #expect(configuration.shortcut(for: .openSnippetPalette).display == "⌃⌥V")
    }

    @Test func aChosenCombinationThatHitsAKeptDefaultIsRejected() {
        #expect(throws: ShortcutProblem.self) {
            try ShortcutConfiguration(chosen: [
                .pastePreviousItem: ShortcutAction.newNote.defaultShortcut
            ])
        }
    }

    @Test func displayListsModifiersInMenuOrder() {
        let all = KeyShortcut(keyCode: 0, modifiers: [.command, .shift, .option, .control])
        #expect(all.display == "⌃⌥⇧⌘A")
        #expect(KeyShortcut(keyCode: 999, modifiers: .command).display == "⌘Taste 999")
    }
}

@MainActor
@Suite struct ShortcutRecordingSwitchTests {
    private final class Recorder: ShortcutRecorder {
        private(set) var recorded: [KeyShortcut] = []
        func record(_ shortcut: KeyShortcut) { recorded.append(shortcut) }
    }

    private final class EndingRecorder: ShortcutRecorder {
        private let recordingSwitch: ShortcutRecordingSwitch

        init(_ recordingSwitch: ShortcutRecordingSwitch) {
            self.recordingSwitch = recordingSwitch
        }

        func record(_ shortcut: KeyShortcut) { recordingSwitch.endRecording() }
    }

    private let shortcut = ShortcutAction.openPalette.defaultShortcut

    @Test func withoutARecordingThePressRunsTheAction() {
        var runs = 0
        ShortcutRecordingSwitch().press(shortcut) { runs += 1 }
        #expect(runs == 1)
    }

    @Test func whileRecordingThePressGoesToTheRecorderAndTheActionDoesNotRun() {
        let recordingSwitch = ShortcutRecordingSwitch()
        let recorder = Recorder()
        var runs = 0
        recordingSwitch.beginRecording(by: recorder)
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(recorder.recorded == [shortcut])
        #expect(runs == 0)
    }

    @Test func afterTheRecordingEndedThePressRunsTheActionAgain() {
        let recordingSwitch = ShortcutRecordingSwitch()
        let recorder = Recorder()
        var runs = 0
        recordingSwitch.beginRecording(by: recorder)
        recordingSwitch.endRecording()
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(recorder.recorded.isEmpty)
        #expect(runs == 1)
    }

    @Test func aRecorderMayEndTheRecordingWhileItTakesThePress() {
        let recordingSwitch = ShortcutRecordingSwitch()
        let recorder = EndingRecorder(recordingSwitch)
        var runs = 0
        recordingSwitch.beginRecording(by: recorder)
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(runs == 0)
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(runs == 1)
    }

    @Test func aNewRecordingReplacesTheOneBeforeAndOneEndIsEnough() {
        let recordingSwitch = ShortcutRecordingSwitch()
        let first = Recorder()
        let second = Recorder()
        var runs = 0
        recordingSwitch.beginRecording(by: first)
        recordingSwitch.beginRecording(by: second)
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(first.recorded.isEmpty)
        #expect(second.recorded == [shortcut])
        recordingSwitch.endRecording()
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(runs == 1)
    }

    @Test func aReleasedRecorderNoLongerTakesThePress() {
        let recordingSwitch = ShortcutRecordingSwitch()
        var runs = 0
        weak var released: Recorder?
        do {
            let recorder = Recorder()
            released = recorder
            recordingSwitch.beginRecording(by: recorder)
        }
        recordingSwitch.press(shortcut) { runs += 1 }
        #expect(released == nil)
        #expect(runs == 1)
    }
}

@Suite struct ShortcutStoreTests {
    private func store(_ temp: TemporaryDatabase) throws -> (ShortcutStore, SettingsStore) {
        let settings = SettingsStore(database: try temp.open())
        return (ShortcutStore(settings: settings), settings)
    }

    @Test func withoutASavedValueTheStandardApplies() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        #expect(try store(temp).0.load() == .standard)
    }

    @Test func aSavedConfigurationSurvivesARestart() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let changed = try ShortcutConfiguration.standard.assigning(
            KeyShortcut(keyCode: 11, modifiers: [.control, .command]), to: .pasteWithLastFilter)
        try store(temp).0.save(changed)

        #expect(try store(temp).0.load() == changed)
    }

    @Test func unknownActionsAreIgnoredAndMissingOnesKeepTheirDefault() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let (shortcuts, settings) = try store(temp)
        let json =
            #"{"futureAction":{"keyCode":1,"modifiers":4096},"newNote":{"keyCode":11,"modifiers":6144}}"#
        try settings.set(json, for: ShortcutStore.key)

        let loaded = try shortcuts.load()
        #expect(loaded.shortcut(for: .newNote).display == "⌃⌥B")
        #expect(loaded.shortcut(for: .openPalette).display == "⌃⌥V")
    }

    @Test func aDamagedValueThrowsAndFallsBackToTheStandard() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let (shortcuts, settings) = try store(temp)
        try settings.set("not json", for: ShortcutStore.key)

        #expect(throws: CaptureControlError.self) { try shortcuts.load() }
        var reported = 0
        #expect(shortcuts.loadOrStandard { _ in reported += 1 } == .standard)
        #expect(reported == 1)
    }

    @Test func aSavedConflictIsTreatedAsDamaged() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let (shortcuts, settings) = try store(temp)
        // Both on Control+Option+V.
        let json =
            #"{"openPalette":{"keyCode":9,"modifiers":6144},"newNote":{"keyCode":9,"modifiers":6144}}"#
        try settings.set(json, for: ShortcutStore.key)

        #expect(throws: CaptureControlError.self) { try shortcuts.load() }
    }
}

@Suite struct LastFilterStoreTests {
    @Test func startsEmptyAndRemembersTheLastFilter() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        let first = try LastFilterStore(settings: settings)
        #expect(first.filter == nil)
        try first.record(.builtIn(.uppercase))
        try first.record(.builtIn(.urlEncode))

        #expect(first.filter == .builtIn(.urlEncode))
        #expect(try LastFilterStore(settings: settings).filter == .builtIn(.urlEncode))
    }

    @Test func aFilterNameThatNoLongerExistsCountsAsNone() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("removedFilter", for: "paste.lastFilter")
        #expect(try LastFilterStore(settings: settings).filter == nil)
    }
}

@Suite struct LastCustomFilterTests {
    private func makeLibrary() throws -> (CustomFilterLibrary, CustomFilter) {
        var library = CustomFilterLibrary()
        let saved = try library.save(
            CustomFilter(name: "Bang", shortcut: "bg", steps: [.suffix("!")]))
        return (library, saved)
    }

    @Test func aCustomFilterIsRememberedAcrossRestartsAndAppliedByItsId() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        let (library, saved) = try makeLibrary()
        try LastFilterStore(settings: settings).record(.custom(saved.id))

        let loaded = try #require(try LastFilterStore(settings: settings).filter)
        #expect(loaded == .custom(saved.id))
        #expect(try loaded.transform(using: library)?("hi") == "hi!")
    }

    @Test func aRenamedFilterIsStillFoundButADeletedOneCountsAsNone() throws {
        var (library, saved) = try makeLibrary()
        saved.name = "Ausruf"
        try library.save(saved)
        #expect(try LastFilter.custom(saved.id).transform(using: library)?("a") == "a!")

        try library.delete(id: saved.id)
        #expect(LastFilter.custom(saved.id).transform(using: library) == nil)
    }

    @Test func aStoredBuiltInNameStillLoadsAndBrokenValuesCountAsNone() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set(TextFilter.uppercase.rawValue, for: "paste.lastFilter")
        #expect(try LastFilterStore(settings: settings).filter == .builtIn(.uppercase))
        try settings.set("custom:not-a-uuid", for: "paste.lastFilter")
        #expect(try LastFilterStore(settings: settings).filter == nil)
    }

    @Test func theLimitsOfACustomFilterStillApplyToTheLastFilter() throws {
        var (library, saved) = try makeLibrary()
        let transform = try #require(LastFilter.custom(saved.id).transform(using: library))
        let tooLarge = String(repeating: "a", count: CustomFilter.maximumInputBytes + 1)
        #expect(throws: CustomFilterError.inputTooLarge) { try transform(tooLarge) }

        saved = try library.save(
            CustomFilter(
                name: "Grow",
                steps: [.replace(find: "a", with: String(repeating: "b", count: 1_000))]))
        let grow = try #require(LastFilter.custom(saved.id).transform(using: library))
        #expect(throws: CustomFilterError.outputTooLarge) {
            try grow(String(repeating: "a", count: 5_000))
        }
    }
}

@Suite struct QuickPasteSourceTests {
    @Test func currentIsTheNewestAndPreviousTheOneBefore() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        _ = try store.record(text: "oldest", copiedAt: base)
        _ = try store.record(text: "middle", copiedAt: base.addingTimeInterval(10))
        _ = try store.record(text: "newest", copiedAt: base.addingTimeInterval(20))
        let source = QuickPasteSource(database: database)

        #expect(try source.current()?.text == "newest")
        #expect(try source.previous()?.text == "middle")
    }

    @Test func thereIsNoPreviousWithASingleEntry() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        _ = try ContentStore(database: database).record(text: "only")
        let source = QuickPasteSource(database: database)

        #expect(try source.current()?.text == "only")
        #expect(try source.previous() == nil)
    }

    @Test func anEmptyClipboardHasNeither() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let source = QuickPasteSource(database: try temp.open())
        #expect(try source.current() == nil)
        #expect(try source.previous() == nil)
    }
}
