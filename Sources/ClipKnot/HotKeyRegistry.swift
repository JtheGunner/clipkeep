import ClipKnotCore
import os

/// Why a shortcut change was not applied.
enum ShortcutChangeError: Error {
    /// The combination breaks one of ClipKnot's rules or belongs to another action.
    case rejected(ShortcutProblem)
    /// Another app holds the combination, so the system refused it.
    case takenByAnotherApp
    case notSaved

    /// User-facing explanation.
    var message: String {
        switch self {
        case .rejected(let problem): problem.message
        case .takenByAnotherApp: "Eine andere App nutzt diesen Kurzbefehl schon."
        case .notSaved: "Der Kurzbefehl konnte nicht gespeichert werden."
        }
    }
}

/// Owns every global shortcut of the app: which combination belongs to which action, the system
/// registration, and what happens on a press. Menus ask it for their hint, the settings window
/// changes the combinations through it.
@MainActor
final class HotKeyRegistry {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "shortcuts")

    private(set) var configuration = ShortcutConfiguration.standard
    private var store: ShortcutStore?
    private var handlers: [ShortcutAction: @MainActor () -> Void] = [:]
    private var hotKeys: [ShortcutAction: GlobalHotKey] = [:]
    private let recordingSwitch = ShortcutRecordingSwitch()
    /// Whether the action can be used at all; an action of a switched-off module is not registered.
    var availability: (ShortcutAction) -> Bool = { _ in true }

    /// Reads the saved combinations. Call before the first `bind`; a saved value that cannot be
    /// read leaves the standard ones in place.
    func load(store: ShortcutStore) {
        self.store = store
        configuration = store.loadOrStandard { error in
            Self.logger.error(
                "Reading the shortcuts failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Sets what a press of the action's shortcut does and registers it. Every action is
    /// registered on its own, so a taken combination leaves the others alone.
    func bind(_ action: ShortcutAction, handler: @escaping @MainActor () -> Void) {
        handlers[action] = handler
        register(action)
    }

    /// Until `endRecording`, a press of any of ClipKnot's shortcuts goes to `recorder` and runs
    /// nothing. The system hands a registered combination to its hot key, so the recorder would
    /// not see it as a key press.
    func beginRecording(by recorder: any ShortcutRecorder) {
        recordingSwitch.beginRecording(by: recorder)
    }

    func endRecording() {
        recordingSwitch.endRecording()
    }

    func isAvailable(_ action: ShortcutAction) -> Bool { availability(action) }

    /// False when the action has no handler yet, or when the system refused its combination.
    func isRegistered(_ action: ShortcutAction) -> Bool {
        hotKeys[action] != nil
    }

    /// Registers the available actions and releases the others; call after `availability` changed.
    func refreshAvailability() {
        for action in ShortcutAction.allCases { register(action) }
    }

    /// Moves the action to `shortcut` and saves it. Nothing changes when this throws.
    func change(_ action: ShortcutAction, to shortcut: KeyShortcut) throws(ShortcutChangeError) {
        let previous = configuration
        let changed: ShortcutConfiguration
        do {
            changed = try previous.assigning(shortcut, to: action)
        } catch let problem as ShortcutProblem {
            throw .rejected(problem)
        } catch {
            throw .notSaved
        }
        configuration = changed
        register(action)
        guard isRegistered(action) || handlers[action] == nil || !isAvailable(action) else {
            configuration = previous
            register(action)
            throw .takenByAnotherApp
        }
        do {
            try store?.save(changed)
        } catch {
            Self.logger.error(
                "Saving the shortcuts failed: \(String(describing: error), privacy: .public)")
            configuration = previous
            register(action)
            throw .notSaved
        }
    }

    /// Puts every action back on its default combination.
    func resetToStandard() throws(ShortcutChangeError) {
        let previous = configuration
        configuration = .standard
        hotKeys.removeAll()
        for action in ShortcutAction.allCases { register(action) }
        do {
            try store?.save(.standard)
        } catch {
            Self.logger.error(
                "Saving the shortcuts failed: \(String(describing: error), privacy: .public)")
            configuration = previous
            hotKeys.removeAll()
            for action in ShortcutAction.allCases { register(action) }
            throw .notSaved
        }
    }

    private func register(_ action: ShortcutAction) {
        // The old registration goes first: the new combination may differ only in modifiers.
        hotKeys[action] = nil
        guard availability(action), let handler = handlers[action] else { return }
        let shortcut = configuration.shortcut(for: action)
        let hotKey = GlobalHotKey(
            identifier: action.hotKeyIdentifier, keyCode: shortcut.keyCode,
            modifiers: shortcut.modifiers.rawValue,
            action: { [weak self] in self?.press(action, otherwise: handler) })
        if hotKey == nil {
            Self.logger.error(
                "The shortcut \(shortcut.display, privacy: .public) for \(action.rawValue, privacy: .public) could not be registered"
            )
        }
        hotKeys[action] = hotKey
    }

    private func press(_ action: ShortcutAction, otherwise handler: @MainActor () -> Void) {
        recordingSwitch.press(configuration.shortcut(for: action), otherwise: handler)
    }
}
