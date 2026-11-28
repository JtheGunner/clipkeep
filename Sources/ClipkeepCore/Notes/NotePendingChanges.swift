/// Tracks what of an open note changed since it was last written, so a window that was only opened
/// and closed never rewrites the stored note (an unreadable but still present RTF stays as it is).
public struct NotePendingChanges: Equatable, Sendable {
    public private(set) var content = false
    public private(set) var frame = false

    public init() {}

    public var isEmpty: Bool { !content && !frame }

    public mutating func contentChanged() { content = true }
    public mutating func frameChanged() { frame = true }
    public mutating func contentSaved() { content = false }
    public mutating func frameSaved() { frame = false }
}
