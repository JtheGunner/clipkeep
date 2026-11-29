import AppKit
import ClipKnotUI
import SwiftUI

/// Owns the one main window. The window is created on first use, never at launch, so the app
/// still starts quietly in the menu bar (also when it is started at login), and closing it only
/// hides it: capture keeps running.
@MainActor
final class MainWindowController: NSObject {
    private static let frameAutosaveName = "li.wuermli.clipknot.mainWindow"
    private static let defaultSize = NSSize(width: 1120, height: 720)

    private let coordinator: MainWindowCoordinator
    private var window: NSWindow?

    init(coordinator: MainWindowCoordinator) {
        self.coordinator = coordinator
        super.init()
        coordinator.presentWindow = { [weak self] in self?.present() }
    }

    /// Shows the window, or brings the existing one forward. There is never a second window.
    func present() {
        let window = window ?? makeWindow()
        self.window = window
        // SwiftUI delivers the title only after its first render; without this a freshly made
        // window would show "Untitled" for that moment. Later changes still come from SwiftUI.
        window.title = coordinator.state.selectedArea.title
        // A window parked in the Dock is not brought back by ordering it front.
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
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
        window.setContentSize(Self.defaultSize)
        window.center()
        // Naming the frame restores the size and position of the previous launch.
        window.setFrameAutosaveName(Self.frameAutosaveName)
        return window
    }
}
