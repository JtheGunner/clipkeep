import AppKit
import Testing

@testable import ClipKnotCore

@MainActor
private final class FakePasteSystem: PasteSystem {
    var isAccessibilityGranted = true
    var activationSucceeds = true
    private(set) var events: [String] = []
    /// Runs when the paste is posted, to look at the pasteboard at that moment.
    var onPaste: (() -> Void)?

    func activate(_ target: PasteTarget) async -> Bool {
        events.append("activate:\(target.processID)")
        return activationSucceeds
    }

    func sendPaste() {
        events.append("paste")
        onPaste?()
    }
}

/// A restore delay that lasts until the test ends it, so that pastes can overlap.
@MainActor
private final class ControlledSleep {
    private var sleepers: [CheckedContinuation<Void, Never>] = []
    private var started = 0

    func sleep() async {
        await withCheckedContinuation { continuation in
            sleepers.append(continuation)
            started += 1
        }
    }

    /// Returns once this many delays have begun, counting the ended ones.
    func waitUntilStarted(_ count: Int) async {
        while started < count { await Task.yield() }
    }

    /// Ends the delay that has been running longest.
    func wakeOldest() {
        sleepers.removeFirst().resume()
    }
}

@MainActor
@Suite struct PasteCoordinatorTests {
    private let target = PasteTarget(processID: 42, bundleID: "com.example.editor")

    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("li.wuermli.clipknot.test.\(UUID().uuidString)"))
    }

    private func coordinator(
        _ pasteboard: NSPasteboard, _ system: FakePasteSystem
    ) -> PasteCoordinator {
        PasteCoordinator(
            writer: OwnCopyWriter(pasteboard: pasteboard), system: system, sleep: { _ in })
    }

    @Test func returnsTheFocusThenPastesTheTextCarryingTheOwnCopyMarker() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let system = FakePasteSystem()
        var textWhenPasting: String?
        var markedWhenPasting = false
        system.onPaste = {
            textWhenPasting = pasteboard.string(forType: .string)
            markedWhenPasting =
                pasteboard.types?.contains(.init(OwnCopyWriter.markerType)) == true
        }

        let outcome = await coordinator(pasteboard, system)
            .paste("hello", into: target, restorePrevious: false)

        #expect(outcome == .pasted)
        #expect(system.events == ["activate:42", "paste"])
        #expect(textWhenPasting == "hello")
        #expect(markedWhenPasting)
    }

    @Test func withoutAccessibilityTheTextIsOnlyCopied() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let system = FakePasteSystem()
        system.isAccessibilityGranted = false

        let outcome = await coordinator(pasteboard, system)
            .paste("hello", into: target, restorePrevious: true)

        #expect(outcome == .copiedOnly(.accessibilityMissing))
        #expect(system.events.isEmpty)
        #expect(pasteboard.string(forType: .string) == "hello")
    }

    @Test func withoutATargetTheTextIsOnlyCopied() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let system = FakePasteSystem()

        let outcome = await coordinator(pasteboard, system)
            .paste("hello", into: nil, restorePrevious: false)

        #expect(outcome == .copiedOnly(.noTargetApp))
        #expect(system.events.isEmpty)
        #expect(pasteboard.string(forType: .string) == "hello")
    }

    @Test func aTargetThatDoesNotComeToTheFrontGetsNoPaste() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let system = FakePasteSystem()
        system.activationSucceeds = false

        let outcome = await coordinator(pasteboard, system)
            .paste("hello", into: target, restorePrevious: false)

        #expect(outcome == .copiedOnly(.focusNotReturned))
        #expect(system.events == ["activate:42"])
        #expect(pasteboard.string(forType: .string) == "hello")
    }

    @Test func thePreviousContentIsPutBackWhenRequested() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.string, .html], owner: nil)
        pasteboard.setString("before", forType: .string)
        pasteboard.setString("<b>before</b>", forType: .html)

        await coordinator(pasteboard, FakePasteSystem())
            .paste("hello", into: target, restorePrevious: true)

        #expect(pasteboard.string(forType: .string) == "before")
        #expect(pasteboard.string(forType: .html) == "<b>before</b>")
        #expect(pasteboard.types?.contains(.init(OwnCopyWriter.markerType)) == true)
    }

    @Test func thePreviousContentStaysGoneWhenNotRequested() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("before", forType: .string)

        await coordinator(pasteboard, FakePasteSystem())
            .paste("hello", into: target, restorePrevious: false)

        #expect(pasteboard.string(forType: .string) == "hello")
    }

    @Test func aCopyMadeAfterThePasteIsNotOverwrittenByTheRestore() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("before", forType: .string)
        let writer = OwnCopyWriter(pasteboard: pasteboard)
        let coordinator = PasteCoordinator(
            writer: writer, system: FakePasteSystem(),
            sleep: { _ in
                pasteboard.declareTypes([.string], owner: nil)
                pasteboard.setString("copied meanwhile", forType: .string)
            })

        await coordinator.paste("hello", into: target, restorePrevious: true)

        #expect(pasteboard.string(forType: .string) == "copied meanwhile")
    }

    private func copy(_ text: String, to pasteboard: NSPasteboard) {
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(text, forType: .string)
    }

    private func copyConcealed(_ text: String, to pasteboard: NSPasteboard) {
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        pasteboard.declareTypes([.string, concealed], owner: nil)
        pasteboard.setData(Data(), forType: concealed)
        pasteboard.setString(text, forType: .string)
    }

    /// Runs a second paste while the first one waits to restore, then ends both delays in order.
    /// Returns what the pasteboard held between the two ends.
    @discardableResult
    private func overlapTwoPastes(
        on pasteboard: NSPasteboard, betweenPastes: () -> Void = {}
    ) async -> String? {
        let delay = ControlledSleep()
        let coordinator = PasteCoordinator(
            writer: OwnCopyWriter(pasteboard: pasteboard), system: FakePasteSystem(),
            sleep: { _ in await delay.sleep() })

        let first = Task {
            await coordinator.paste("first", into: target, restorePrevious: true)
        }
        await delay.waitUntilStarted(1)
        betweenPastes()
        let second = Task {
            await coordinator.paste("second", into: target, restorePrevious: true)
        }
        await delay.waitUntilStarted(2)
        delay.wakeOldest()
        _ = await first.value
        let textBetween = pasteboard.string(forType: .string)
        delay.wakeOldest()
        _ = await second.value
        return textBetween
    }

    @Test func aSecondPasteBeforeTheRestorePutsTheOriginalBack() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        copy("original", to: pasteboard)

        let textBetween = await overlapTwoPastes(on: pasteboard)

        // The second paste's target still gets its own delay to read the pasteboard.
        #expect(textBetween == "second")
        #expect(pasteboard.string(forType: .string) == "original")
    }

    @Test func aForeignCopyBetweenTwoPastesIsTheOneRestored() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        copy("original", to: pasteboard)

        await overlapTwoPastes(on: pasteboard) { copy("foreign", to: pasteboard) }

        #expect(pasteboard.string(forType: .string) == "foreign")
    }

    @Test func aForeignSecretBetweenTwoPastesLeavesNothingToRestore() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        copy("original", to: pasteboard)

        await overlapTwoPastes(on: pasteboard) { copyConcealed("secret", to: pasteboard) }

        #expect(pasteboard.string(forType: .string) == nil)
    }

    @Test func aSecretOriginalIsNotRestoredAfterTwoPastes() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        copyConcealed("secret", to: pasteboard)

        await overlapTwoPastes(on: pasteboard)

        #expect(pasteboard.string(forType: .string) == nil)
    }

    @Test func aSecondPasteThatOnlyCopiesKeepsItsTextAndDropsItsBackup() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        copy("original", to: pasteboard)
        let delay = ControlledSleep()
        let system = FakePasteSystem()
        let coordinator = PasteCoordinator(
            writer: OwnCopyWriter(pasteboard: pasteboard), system: system,
            sleep: { _ in await delay.sleep() })

        let first = Task {
            await coordinator.paste("first", into: target, restorePrevious: true)
        }
        await delay.waitUntilStarted(1)
        system.activationSucceeds = false
        let second = await coordinator.paste("second", into: target, restorePrevious: true)
        delay.wakeOldest()
        _ = await first.value

        #expect(second == .copiedOnly(.focusNotReturned))
        #expect(pasteboard.string(forType: .string) == "second")

        // A later paste starts from what is on the clipboard, not from the dropped backup.
        system.activationSucceeds = true
        let third = Task {
            await coordinator.paste("third", into: target, restorePrevious: true)
        }
        await delay.waitUntilStarted(2)
        delay.wakeOldest()
        _ = await third.value

        #expect(pasteboard.string(forType: .string) == "second")
    }

    @Test func anEmptyPasteboardIsEmptyAgainAfterTheRestore() async {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()

        await coordinator(pasteboard, FakePasteSystem())
            .paste("hello", into: target, restorePrevious: true)

        #expect(pasteboard.string(forType: .string) == nil)
    }
}

@Suite struct PasteControlTests {
    @Test func restoringIsOffByDefaultAndSurvivesARestart() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())

        let first = try PasteControl(settings: settings)
        #expect(!first.restoresClipboard)
        try first.setRestoresClipboard(true)

        #expect(try PasteControl(settings: settings).restoresClipboard)
    }

    @Test func aCorruptSettingFallsBackToNotRestoring() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("maybe", for: "paste.restoreClipboard")
        var reported = false

        let control = PasteControl.loadOrDefault(
            settings: settings, onError: { _ in reported = true })

        #expect(!control.restoresClipboard)
        #expect(reported)
    }
}
