import AppKit
import ClipKnotCore
import ClipKnotUI
import SwiftUI

/// The window of the filter editor. The editor itself is SwiftUI; this only owns the window.
@MainActor
final class FilterEditorWindowController: NSObject {
    private static let frameAutosaveName = "li.wuermli.clipknot.filterEditorWindow"

    private let model: FilterEditorModel
    private var window: NSWindow?

    init(store: CustomFilterStore) {
        model = FilterEditorModel(store: store)
        super.init()
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        model.reload()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: FilterEditorView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Filter"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 900, height: 600))
        if !window.setFrameUsingName(Self.frameAutosaveName) { window.center() }
        window.setFrameAutosaveName(Self.frameAutosaveName)
        return window
    }
}
