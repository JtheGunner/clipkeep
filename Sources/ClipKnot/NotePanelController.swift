import AppKit
import ClipKnotCore
import ClipKnotUI
import Observation
import SwiftUI

/// A panel that can take the keyboard although it floats above other apps' windows.
private final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// One floating sticky note: the panel is the shell, the SwiftUI `NoteView` is its content. The
/// editor model saves the text and the position a moment after every change.
@MainActor
final class NotePanelController: NSObject, NSWindowDelegate {
    let editor: NoteEditorModel
    private let panel: NotePanel
    private var isLoading = true
    /// Called when the note was closed or deleted, so the owner can forget this window.
    var onClosed: ((Int64) -> Void)?

    var noteID: Int64 { editor.note.id }

    init(note: Note, store: NoteStore) {
        editor = NoteEditorModel(note: note, store: store)
        let frame = note.frame.sanitised(screens: Self.visibleScreens())
        panel = NotePanel(
            contentRect: NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init()
        configurePanel()
        panel.contentView = NSHostingView(
            rootView: NoteView(model: editor, leadingInset: Self.windowButtonsWidth(of: panel))
                .ignoresSafeArea())
        applyColor()
        observeColor()
        editor.onColorChanged = { [weak self] in self?.applyColor() }
        editor.onDeleted = { [weak self] in self?.closeAfterDeletion() }
        isLoading = false
        panel.delegate = self
    }

    func show() {
        panel.orderFrontRegardless()
    }

    /// Hides or shows the panel without closing it, so the note stays marked as open.
    func setVisible(_ visible: Bool) {
        if visible { panel.orderFront(nil) } else { panel.orderOut(nil) }
    }

    func focus() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        editor.focusText()
    }

    /// Writes any pending change at once; used when the app quits.
    func flush() {
        editor.flush()
    }

    // MARK: - Setup

    private static func visibleScreens() -> [NoteFrame] {
        NSScreen.screens.map {
            let area = $0.visibleFrame
            return NoteFrame(
                x: area.origin.x, y: area.origin.y, width: area.width, height: area.height)
        }
    }

    /// How far the window buttons reach from the leading edge, plus a margin, so the toolbar of
    /// the note starts after the last of them.
    private static func windowButtonsWidth(of panel: NSPanel) -> CGFloat {
        let reach = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
            .compactMap { panel.standardWindowButton($0)?.frame.maxX }
            .max()
        guard let reach, reach > 0 else { return NoteView.fallbackWindowButtonsWidth }
        return reach + 8
    }

    private func configurePanel() {
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .aqua)
        panel.minSize = NSSize(width: NoteFrame.minimumWidth, height: NoteFrame.minimumHeight)
        panel.setAccessibilityLabel("Notiz")
    }

    private func applyColor() {
        panel.backgroundColor = editor.color.paperColor
    }

    /// A colour created in the settings can change or go away while the note is open, so the window
    /// follows the palette, not only the note's own colour menu. One observation is pending at a
    /// time: it is armed once and re-armed only when it fires.
    private func observeColor() {
        withObservationTracking {
            _ = editor.color.paperColor
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.applyColor()
                self.observeColor()
            }
        }
    }

    private func closeAfterDeletion() {
        let id = noteID
        panel.delegate = nil
        panel.close()
        onClosed?(id)
    }

    // MARK: - Window events

    func windowDidMove(_ notification: Notification) { frameChanged() }
    func windowDidResize(_ notification: Notification) { frameChanged() }

    /// Moving and resizing fire many events; the write is debounced like the text.
    private func frameChanged() {
        guard !isLoading else { return }
        let frame = panel.frame
        editor.frameChanged(
            NoteFrame(
                x: frame.origin.x, y: frame.origin.y, width: frame.width, height: frame.height))
    }

    /// Closing a note whose text cannot be saved would lose that text, so it asks first.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard editor.flushAndCheckForLoss() else { return true }
        let alert = NSAlert()
        alert.messageText = "Ungespeicherten Text verwerfen?"
        alert.informativeText =
            "Der Text dieser Notiz kann nicht gespeichert werden. Beim Schliessen gehen die Änderungen seit dem letzten Speichern verloren."
        alert.addButton(withTitle: "Abbrechen")
        alert.addButton(withTitle: "Verwerfen").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        editor.discardUnsavedText()
        return true
    }

    /// The close button hides the note; it stays stored and is listed in the notes area.
    func windowWillClose(_ notification: Notification) {
        editor.close()
        onClosed?(noteID)
    }
}
