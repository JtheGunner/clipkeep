import Foundation

/// Puts text on the system clipboard on behalf of the scriptable interface.
public protocol ScriptClipboard: Sendable {
    /// Writes plain text; false when the pasteboard refused it.
    func write(_ text: String) -> Bool
}

/// Writes through `OwnCopyWriter`, so the clipboard watcher skips the copy instead of storing it
/// a second time.
public struct SystemScriptClipboard: ScriptClipboard {
    private let writer: OwnCopyWriter

    public init(writer: OwnCopyWriter = OwnCopyWriter()) {
        self.writer = writer
    }

    public func write(_ text: String) -> Bool {
        writer.copy(text)
    }
}
