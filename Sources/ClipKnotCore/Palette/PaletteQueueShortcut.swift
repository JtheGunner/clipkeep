import AppKit
import Carbon.HIToolbox

/// The palette keys that work on the paste queue.
///
/// - Command+Return puts the selected entry at the end of the queue (clipboard history and snippets).
/// - Option+Up / Option+Down move the selected queue entry (queue view).
/// - Command+Delete removes the selected queue entry (queue view).
public enum PaletteQueueShortcut {
    public enum Decision: Sendable, Equatable {
        case notShortcut
        case addToQueue
        case moveUp
        case moveDown
        case removeFromQueue
        /// Swallow a repeated key without acting, so holding it cannot add or remove a run of
        /// entries.
        case consume
    }

    private static let relevantModifiers: NSEvent.ModifierFlags = [
        .command, .shift, .option, .control,
    ]

    public static func decision(
        keyCode: Int, modifiers: NSEvent.ModifierFlags, isRepeat: Bool, inQueueView: Bool
    ) -> Decision {
        let held = modifiers.intersection(relevantModifiers)
        switch (keyCode, held) {
        case (kVK_Return, .command), (kVK_ANSI_KeypadEnter, .command):
            guard !inQueueView else { return .notShortcut }
            return isRepeat ? .consume : .addToQueue
        case (kVK_UpArrow, .option) where inQueueView: return .moveUp
        case (kVK_DownArrow, .option) where inQueueView: return .moveDown
        case (kVK_Delete, .command) where inQueueView:
            return isRepeat ? .consume : .removeFromQueue
        default: return .notShortcut
        }
    }
}
