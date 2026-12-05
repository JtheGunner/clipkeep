import AppKit
import SwiftUI
import Testing

/// A window that never reaches the screen: ordering it does nothing, and a dialog the view asks
/// for is only recorded instead of being presented.
private final class UnshownWindow: NSWindow {
    private(set) var requestedSheets: [NSWindow] = []

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {}
    override func orderFront(_ sender: Any?) {}
    override func orderFrontRegardless() {}
    override func makeKeyAndOrderFront(_ sender: Any?) {}

    override func beginSheet(
        _ sheetWindow: NSWindow,
        completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        requestedSheets.append(sheetWindow)
    }

    override func beginCriticalSheet(
        _ sheetWindow: NSWindow,
        completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        requestedSheets.append(sheetWindow)
    }
}

/// An area view in a window that is never shown, driven by the Backspace key.
@MainActor struct HostedAreaWindow {
    private let window: UnshownWindow
    private let host: NSView

    init(_ view: some View) async throws {
        let size = NSSize(width: 900, height: 700)
        window = UnshownWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        host = hosting
        window.contentView = hosting
        window.setContentSize(size)
        try await settle()
    }

    /// How many dialogs the view has asked for.
    var requestedDialogs: Int { window.requestedSheets.count }

    func settle() async throws {
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()
    }

    /// Selects a row of the area's list as a click does, with the list as first responder.
    func selectListRow(_ row: Int) async throws {
        let table = try list()
        #expect(window.makeFirstResponder(table))
        table.selectRowIndexes([row], byExtendingSelection: false)
        try await settle()
    }

    func focusList() async throws {
        #expect(window.makeFirstResponder(try list()))
        try await settle()
    }

    /// Makes the editor holding exactly `content` first responder, the caret at the end.
    func focusEditor(holding content: String) async throws -> NSTextView {
        let textView = try #require(
            Self.views(NSTextView.self, in: host).first { $0.isEditable && $0.string == content })
        #expect(window.makeFirstResponder(textView))
        textView.setSelectedRange(
            NSRange(location: (textView.string as NSString).length, length: 0))
        try await settle()
        return textView
    }

    /// Sends Backspace to the first responder. A held key arrives as further, repeated presses.
    func pressBackspace(isRepeat: Bool = false) async throws {
        let delete = String(UnicodeScalar(NSDeleteCharacter)!)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: delete,
                charactersIgnoringModifiers: delete, isARepeat: isRepeat, keyCode: 51))
        try #require(window.firstResponder).keyDown(with: event)
        try await settle()
    }

    private func list() throws -> NSTableView {
        try #require(Self.views(NSTableView.self, in: host).first)
    }

    private static func views<Found: NSView>(_ type: Found.Type, in view: NSView) -> [Found] {
        if let found = view as? Found { return [found] }
        return view.subviews.flatMap { views(type, in: $0) }
    }
}
