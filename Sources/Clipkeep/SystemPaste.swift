import AppKit
import ApplicationServices
import Carbon.HIToolbox
import ClipkeepCore

/// Returns the focus with NSRunningApplication and posts Command+V as CGEvents. Posting events
/// to other apps needs the Accessibility permission.
@MainActor
struct SystemPaste: PasteSystem {
    private static let activationTimeout: Duration = .milliseconds(600)
    private static let pollInterval: Duration = .milliseconds(15)

    var isAccessibilityGranted: Bool { AXIsProcessTrusted() }

    func activate(_ target: PasteTarget) async -> Bool {
        guard let app = NSRunningApplication(processIdentifier: target.processID),
            !app.isTerminated
        else { return false }
        if isFrontmost(target) { return true }
        app.activate()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.activationTimeout)
        while clock.now < deadline {
            if isFrontmost(target) { return true }
            try? await Task.sleep(for: Self.pollInterval)
        }
        return isFrontmost(target)
    }

    func sendPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_V)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: keyDown)
            // Only Command: modifiers still held from the palette shortcut must not leak in.
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private func isFrontmost(_ target: PasteTarget) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processID
    }
}
