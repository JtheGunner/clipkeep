import Foundation

/// What the actions on a clipboard entry need to know about the entry: which labels to show, which
/// actions apply and which pasteboards it is in. The same value drives the buttons above the
/// detail and the context menu of a list row.
public struct EntryActionState: Equatable, Sendable {
    public var hasEntry: Bool
    public var isPinned: Bool
    public var isStarred: Bool
    public var isImage: Bool
    public var isSecret: Bool
    /// True when the Bitwarden actions for a secret placeholder are offered.
    public var showsSecretActions: Bool
    public var memberships: Set<Int64>

    /// No entry: every action is disabled.
    public static let none = EntryActionState(
        hasEntry: false, isPinned: false, isStarred: false, isImage: false, isSecret: false,
        showsSecretActions: false, memberships: [])

    /// A secret placeholder has no text to copy or keep.
    public var canCopy: Bool { hasEntry && !isSecret }

    /// Only a text entry becomes a note: a secret must not land in clear text and an image has
    /// no text.
    public var canSaveAsNote: Bool { canCopy && !isImage }
}
