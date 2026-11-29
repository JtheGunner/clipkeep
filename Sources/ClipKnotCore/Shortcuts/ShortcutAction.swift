import Foundation

/// Everything ClipKnot offers a global shortcut for.
public enum ShortcutAction: String, CaseIterable, Codable, Sendable {
    case openPalette
    case openSnippetPalette
    case pasteNextQueued
    case newNote
    case pastePreviousItem
    case pasteWithLastFilter

    /// Tells the hotkeys of this process apart. The values are fixed, and new actions get new
    /// numbers.
    public var hotKeyIdentifier: UInt32 {
        switch self {
        case .openPalette: 1
        case .openSnippetPalette: 2
        case .pasteNextQueued: 3
        case .newNote: 79
        case .pastePreviousItem: 77
        case .pasteWithLastFilter: 78
        }
    }

    /// The module the action belongs to; the action is unavailable while the module is off.
    public var module: AppModule? {
        switch self {
        case .openSnippetPalette: .snippets
        case .newNote: .notes
        case .openPalette, .pasteNextQueued, .pastePreviousItem, .pasteWithLastFilter: nil
        }
    }

    /// Shown in the settings window.
    public var title: String {
        switch self {
        case .openPalette: "Suchpalette öffnen"
        case .openSnippetPalette: "Snippet-Suche öffnen"
        case .pasteNextQueued: "Nächsten Eintrag der Warteschlange einfügen"
        case .newNote: "Neue Notiz"
        case .pastePreviousItem: "Vorheriges Element einfügen"
        case .pasteWithLastFilter: "Aktuellen Eintrag mit letztem Filter einfügen"
        }
    }

    /// The combination used until the user picks another one.
    public var defaultShortcut: KeyShortcut {
        let controlOption: ShortcutModifiers = [.control, .option]
        let keyCode =
            switch self {
            case .openPalette: 9  // V
            case .openSnippetPalette: 1  // S
            case .pasteNextQueued: 45  // N
            case .newNote: 40  // K
            case .pastePreviousItem: 35  // P
            case .pasteWithLastFilter: 3  // F
            }
        return KeyShortcut(keyCode: keyCode, modifiers: controlOption)
    }
}
