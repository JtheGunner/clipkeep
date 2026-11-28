import AppKit
import Testing

@testable import ClipkeepCore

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

@MainActor
@Suite struct PasteCoordinatorTests {
    private let target = PasteTarget(processID: 42, bundleID: "com.example.editor")

    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("li.wuermli.clipkeep.test.\(UUID().uuidString)"))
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
