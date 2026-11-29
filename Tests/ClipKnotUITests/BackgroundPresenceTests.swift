import Testing

@testable import ClipKnotUI

@Suite struct BackgroundPresenceTests {
    @Test func openWindowShowsDockIcon() {
        #expect(BackgroundPresence.mode(isMainWindowOpen: true) == .regular)
    }

    @Test func closedWindowHidesDockIcon() {
        #expect(BackgroundPresence.mode(isMainWindowOpen: false) == .accessory)
    }

    @Test func shortcutOnlyClosesWindow() {
        #expect(BackgroundPresence.quitAction(from: .applicationMenuShortcut) == .closeWindow)
    }

    @Test func statusMenuTerminates() {
        #expect(BackgroundPresence.quitAction(from: .statusMenu) == .terminate)
    }
}
