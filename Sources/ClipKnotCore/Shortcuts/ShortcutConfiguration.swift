import Foundation

/// Why a combination cannot be assigned.
public enum ShortcutProblem: Error, Equatable, Sendable {
    /// Without Control or Command, or Option with a letter or digit, the shortcut would fire while
    /// typing.
    case needsModifier
    /// The system uses this combination itself.
    case reservedBySystem
    /// Another action of ClipKnot already has this combination.
    case alreadyAssigned(to: ShortcutAction)

    /// User-facing explanation.
    public var message: String {
        switch self {
        case .needsModifier:
            "Der Kurzbefehl braucht ⌃ oder ⌘ (oder ⌥ mit einem Buchstaben oder einer Ziffer)."
        case .reservedBySystem:
            "Diesen Kurzbefehl nutzt macOS selbst."
        case .alreadyAssigned(let action):
            "Der Kurzbefehl ist schon für «\(action.title)» belegt."
        }
    }
}

/// Which combination triggers which action. Every action has exactly one, and no two actions
/// share one. The value is immutable: changes produce a new configuration.
public struct ShortcutConfiguration: Equatable, Sendable {
    public private(set) var assignments: [ShortcutAction: KeyShortcut]

    /// Every action on its default combination.
    public static let standard = ShortcutConfiguration(
        assignments: Dictionary(
            uniqueKeysWithValues: ShortcutAction.allCases.map { ($0, $0.defaultShortcut) }))

    private init(assignments: [ShortcutAction: KeyShortcut]) {
        self.assignments = assignments
    }

    /// Actions missing from `chosen` keep their default. Throws the first problem found, also
    /// when a kept default collides with a chosen combination.
    public init(chosen: [ShortcutAction: KeyShortcut]) throws {
        var merged: [ShortcutAction: KeyShortcut] = [:]
        for action in ShortcutAction.allCases {
            let shortcut = chosen[action] ?? action.defaultShortcut
            if let reason = Self.intrinsicProblem(of: shortcut) { throw reason }
            if let holder = merged.first(where: { $0.value == shortcut })?.key {
                throw ShortcutProblem.alreadyAssigned(to: holder)
            }
            merged[action] = shortcut
        }
        assignments = merged
    }

    public func shortcut(for action: ShortcutAction) -> KeyShortcut {
        assignments[action] ?? action.defaultShortcut
    }

    /// The reason `shortcut` cannot go to `action`, or nil when it can.
    public func problem(assigning shortcut: KeyShortcut, to action: ShortcutAction)
        -> ShortcutProblem?
    {
        if let reason = Self.intrinsicProblem(of: shortcut) { return reason }
        let holder = ShortcutAction.allCases.first {
            $0 != action && assignments[$0] == shortcut
        }
        return holder.map { .alreadyAssigned(to: $0) }
    }

    /// A copy with `shortcut` assigned to `action`. Throws the problem, if there is one.
    public func assigning(_ shortcut: KeyShortcut, to action: ShortcutAction) throws
        -> ShortcutConfiguration
    {
        if let problem = problem(assigning: shortcut, to: action) { throw problem }
        var copy = self
        copy.assignments[action] = shortcut
        return copy
    }

    private static func intrinsicProblem(of shortcut: KeyShortcut) -> ShortcutProblem? {
        let modifiers = shortcut.modifiers
        // Option alone is for letters and digits only: with Space, Return, Delete, Tab, Escape or
        // the arrows it is word navigation, delete-word and the non-breaking space while typing.
        let isSafeToType =
            modifiers.contains(.control) || modifiers.contains(.command)
            || (modifiers.contains(.option)
                && (modifiers.contains(.shift) || letterAndDigitKeyCodes.contains(shortcut.keyCode)))
        guard isSafeToType else { return .needsModifier }
        return reserved.contains(shortcut) ? .reservedBySystem : nil
    }

    /// The key codes of the letters and digits on an ANSI keyboard (the main block, not the keypad).
    private static let letterAndDigitKeyCodes: Set<Int> = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 31, 32, 34, 35, 37, 38, 40, 45,
        46,  // letters
        18, 19, 20, 21, 22, 23, 25, 26, 28, 29,  // digits
    ]

    /// Combinations macOS keeps for itself: Spotlight, the app switcher, quit, hide, minimise, close.
    private static let reserved: Set<KeyShortcut> = [
        KeyShortcut(keyCode: 49, modifiers: .command),
        KeyShortcut(keyCode: 48, modifiers: .command),
        KeyShortcut(keyCode: 12, modifiers: .command),
        KeyShortcut(keyCode: 4, modifiers: .command),
        KeyShortcut(keyCode: 46, modifiers: .command),
        KeyShortcut(keyCode: 13, modifiers: .command),
    ]
}
