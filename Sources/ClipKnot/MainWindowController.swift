import AppKit
import ClipKnotUI
import SwiftUI

/// Owns the one main window. The window is created on first use, never at launch, so the app
/// still starts quietly in the menu bar (also when it is started at login), and closing it only
/// hides it: capture keeps running. The Dock icon exists only while the window is open.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private static let frameAutosaveName = "li.wuermli.clipknot.mainWindow"
    private static let defaultSize = NSSize(width: 1120, height: 720)

    private let coordinator: MainWindowCoordinator
    private var window: NSWindow?

    init(coordinator: MainWindowCoordinator) {
        self.coordinator = coordinator
        super.init()
        coordinator.presentWindow = { [weak self] in self?.present() }
        coordinator.dismissWindow = { [weak self] in self?.window?.performClose(nil) }
    }

    /// Shows the window, or brings the existing one forward. There is never a second window.
    func present() {
        let window = window ?? makeWindow()
        self.window = window
        // The Dock icon and the application menu are needed before the window comes forward.
        apply(BackgroundPresence.mode(isMainWindowOpen: true))
        // SwiftUI delivers the title only after its first render; without this a freshly made
        // window would show "Untitled" for that moment. Later changes still come from SwiftUI.
        window.title = coordinator.windowTitle
        // A window parked in the Dock is not brought back by ordering it front.
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// Closing (not minimising) the window ends the Dock presence; capture is not affected.
    func windowWillClose(_ notification: Notification) {
        apply(BackgroundPresence.mode(isMainWindowOpen: false))
    }

    private func apply(_ mode: PresenceMode) {
        switch mode {
        case .regular: NSApp.setActivationPolicy(.regular)
        case .accessory: NSApp.setActivationPolicy(.accessory)
        }
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(
            rootView: MainWindowView(state: coordinator.state, services: coordinator.services))
        // The area's name becomes the window title and the toolbar items reach the window.
        hosting.sceneBridgingOptions = [.title, .toolbars]
        let window = NSWindow(contentViewController: hosting)
        // Full-size content is what lets the sidebar reach the top of the window and carry the
        // close, minimise and zoom buttons, like the system apps do.
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(Self.defaultSize)
        window.center()
        // Naming the frame restores the size and position of the previous launch.
        window.setFrameAutosaveName(Self.frameAutosaveName)
        return window
    }
}
