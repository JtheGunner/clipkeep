/// A search palette the menu bar menu can open.
public enum PaletteMenuEntry: CaseIterable, Sendable {
    case clipboard
    case snippets
    case templates
    case queue

    /// The menu title; the "Suchpalette:" prefix tells it apart from the main window entries.
    public var title: String {
        switch self {
        case .clipboard: "Suchpalette: Zwischenablage"
        case .snippets: "Suchpalette: Snippets"
        case .templates: "Suchpalette: Templates"
        case .queue: "Suchpalette: Warteschlange"
        }
    }

    /// The module the palette belongs to; it is not offered while the module is off.
    public var module: AppModule? {
        switch self {
        case .snippets: .snippets
        case .templates: .templates
        case .clipboard, .queue: nil
        }
    }

    /// The shortcut that opens the palette, if it has one.
    public var shortcutAction: ShortcutAction? {
        switch self {
        case .clipboard: .openPalette
        case .snippets: .openSnippetPalette
        case .templates, .queue: nil
        }
    }

    /// The entries to offer, given which modules are on.
    public static func available(isEnabled: (AppModule) -> Bool) -> [PaletteMenuEntry] {
        allCases.filter { entry in entry.module.map(isEnabled) ?? true }
    }
}
