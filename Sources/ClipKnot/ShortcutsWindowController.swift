import AppKit
import ClipKnotCore

/// The settings window for the global shortcuts. A click on a combination waits for the next key
/// press; a conflict or a combination another app holds is reported and nothing changes. The
/// recording ends when the window loses focus.
@MainActor
final class ShortcutsWindowController: NSObject, NSWindowDelegate, ShortcutRecorder {
    private static let escapeKeyCode = 53

    private let registry: HotKeyRegistry
    private let window: NSWindow
    private var buttons: [ShortcutAction: NSButton] = [:]
    private var grid: NSGridView?
    private var stack: NSStackView?
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private var recordingAction: ShortcutAction?
    private var keyMonitor: Any?

    init(registry: HotKeyRegistry) {
        self.registry = registry
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Metrics.Window.settings),
            styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        build()
    }

    func show() {
        stopRecording()
        messageLabel.stringValue = ""
        // The shortcuts of a switched-off module are not listed.
        for (index, action) in ShortcutAction.allCases.enumerated() {
            grid?.row(at: index).isHidden = !registry.isAvailable(action)
        }
        if let stack { window.setContentSize(stack.fittingSize) }
        refresh()
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    func windowDidResignKey(_ notification: Notification) {
        stopRecording()
    }

    /// A press of one of ClipKnot's own shortcuts while recording; the key monitor does not get it.
    func record(_ shortcut: KeyShortcut) {
        guard let action = recordingAction else { return }
        // The action's own combination changes nothing. Applying it would also replace the hot
        // key whose press is being handled right now.
        guard shortcut != registry.configuration.shortcut(for: action) else {
            return stopRecording()
        }
        _ = record(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers)
    }

    private func build() {
        window.title = "Kurzbefehle"
        window.isReleasedWhenClosed = false
        window.delegate = self

        var rows: [[NSView]] = []
        for action in ShortcutAction.allCases {
            let button = NSButton(title: "", target: self, action: #selector(startRecording(_:)))
            button.bezelStyle = .rounded
            button.tag = ShortcutAction.allCases.firstIndex(of: action) ?? 0
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
            buttons[action] = button
            rows.append([NSTextField(labelWithString: action.title + ":"), button])
        }
        let grid = NSGridView(views: rows)
        self.grid = grid
        grid.rowSpacing = Metrics.Space.m
        grid.columnSpacing = Metrics.Space.s
        grid.column(at: 0).xPlacement = .trailing

        let hint = NSTextField(
            wrappingLabelWithString:
                "Auf einen Kurzbefehl klicken und die neue Tastenkombination drücken. Esc bricht ab."
        )
        hint.font = Typography.caption
        messageLabel.textColor = .systemRed
        messageLabel.font = Typography.caption
        let reset = NSButton(
            title: "Zurücksetzen", target: self, action: #selector(resetToStandard))

        let stack = NSStackView(views: [grid, hint, messageLabel, reset])
        self.stack = stack
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Metrics.Space.l
        stack.edgeInsets = NSEdgeInsets(
            top: Metrics.Space.l, left: Metrics.Space.l, bottom: Metrics.Space.l,
            right: Metrics.Space.l)
        window.contentView = stack
        refresh()
        // The window is as large as its content plus the insets; a fixed size cut the labels and
        // buttons off at the edges.
        window.setContentSize(stack.fittingSize)
    }

    private func refresh() {
        for action in ShortcutAction.allCases {
            let display = registry.configuration.shortcut(for: action).display
            let taken = !registry.isRegistered(action)
            buttons[action]?.title = action == recordingAction ? "Taste drücken …" : display
            buttons[action]?.toolTip = taken ? "Eine andere App nutzt diesen Kurzbefehl." : nil
            buttons[action]?.contentTintColor = taken ? .systemOrange : nil
        }
    }

    @objc private func startRecording(_ sender: NSButton) {
        guard ShortcutAction.allCases.indices.contains(sender.tag) else { return }
        stopRecording()
        messageLabel.stringValue = ""
        recordingAction = ShortcutAction.allCases[sender.tag]
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors run on the main thread. The event itself stays here; only its key
            // and modifiers cross into the main-actor code.
            let keyCode = Int(event.keyCode)
            let modifiers = Self.modifiers(of: event.modifierFlags)
            let swallowed = MainActor.assumeIsolated {
                self?.record(keyCode: keyCode, modifiers: modifiers) ?? false
            }
            return swallowed ? nil : event
        }
        registry.beginRecording(by: self)
        refresh()
    }

    /// True when the key press was taken as the new shortcut (or as cancel) and must not go on.
    private func record(keyCode: Int, modifiers: ShortcutModifiers) -> Bool {
        guard let action = recordingAction else { return false }
        stopRecording()
        if keyCode == Self.escapeKeyCode && modifiers.isEmpty { return true }
        do {
            try registry.change(action, to: KeyShortcut(keyCode: keyCode, modifiers: modifiers))
            messageLabel.stringValue = ""
        } catch {
            messageLabel.stringValue = error.message
        }
        refresh()
        return true
    }

    private func stopRecording() {
        registry.endRecording()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        recordingAction = nil
        refresh()
    }

    @objc private func resetToStandard() {
        stopRecording()
        do {
            try registry.resetToStandard()
            messageLabel.stringValue = ""
        } catch {
            messageLabel.stringValue = error.message
        }
        refresh()
    }

    private static func modifiers(of flags: NSEvent.ModifierFlags) -> ShortcutModifiers {
        var modifiers: ShortcutModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }
}
