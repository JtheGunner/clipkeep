/// Takes the shortcut presses while the user records a new combination.
@MainActor
public protocol ShortcutRecorder: AnyObject {
    /// A press of a combination ClipKnot has registered itself.
    func record(_ shortcut: KeyShortcut)
}

/// Decides where a press of a registered shortcut goes: to its action, or to the recorder while
/// one is recording.
@MainActor
public final class ShortcutRecordingSwitch {
    /// Weak, so that a released recorder cannot keep the actions from running.
    private weak var recorder: (any ShortcutRecorder)?

    public init() {}

    /// Replaces a recording that is still going on.
    public func beginRecording(by recorder: any ShortcutRecorder) {
        self.recorder = recorder
    }

    public func endRecording() {
        recorder = nil
    }

    public func press(_ shortcut: KeyShortcut, otherwise action: @MainActor () -> Void) {
        guard let recorder else { return action() }
        recorder.record(shortcut)
    }
}
