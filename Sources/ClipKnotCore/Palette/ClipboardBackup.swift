import AppKit

/// Everything that was on the pasteboard at one moment, so it can be put back after ClipKnot
/// borrowed the pasteboard for a paste.
public struct ClipboardBackup: Sendable, Equatable {
    /// One entry per pasteboard item, each mapping a type to its data.
    let items: [[String: Data]]

    public var isEmpty: Bool { items.isEmpty }
}
