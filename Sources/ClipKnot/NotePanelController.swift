import AppKit
import ClipKnotCore
import ClipKnotUI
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
            rootView: NoteView(model: editor, reservesWindowButtons: true).ignoresSafeArea())
        applyColor()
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

    /// The close button hides the note; it stays stored and is listed in the notes area.
    func windowWillClose(_ notification: Notification) {
        editor.close()
        onClosed?(noteID)
    }
}
