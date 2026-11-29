import ClipKnotCore

/// A top-level area of the main window, listed in the sidebar in declaration order.
public enum AppArea: String, CaseIterable, Identifiable, Sendable {
    // The raw value is stored as the last selected area, so it keeps its old name.
    case clipboard = "history"
    case snippets
    case notes
    case pasteboards
    case templates
    case settings

    /// The area a fresh install opens on.
    public static let `default`: AppArea = .clipboard

    public var id: String { rawValue }

    /// The module the area belongs to; nil for areas that are always available.
    public var module: AppModule? {
        switch self {
        case .snippets: .snippets
        case .notes: .notes
        case .pasteboards: .pasteboards
        case .templates: .templates
        case .clipboard, .settings: nil
        }
    }

    /// The areas to offer while exactly `modules` are on, in sidebar order.
    public static func available(modules: Set<AppModule>) -> [AppArea] {
        allCases.filter { area in area.module.map(modules.contains) ?? true }
    }

    /// The sidebar label and the window title.
    public var title: String {
        switch self {
        case .clipboard: "Zwischenablage"
        case .snippets: "Snippets"
        case .notes: "Notizen"
        case .pasteboards: "Pasteboards"
        case .templates: "Templates"
        case .settings: "Einstellungen"
        }
    }

    /// The SF Symbol shown next to the title.
    public var symbolName: String {
        switch self {
        case .clipboard: "clock.arrow.circlepath"
        case .snippets: "text.badge.star"
        case .notes: "note.text"
        case .pasteboards: "rectangle.stack"
        case .templates: "doc.text"
        case .settings: "gearshape"
        }
    }

    /// The background colour of the sidebar icon tile, distinct per area.
    public var tileColor: AreaTileColor {
        switch self {
        case .clipboard: .blue
        case .snippets: .purple
        case .notes: .orange
        case .pasteboards: .green
        case .templates: .pink
        case .settings: .gray
        }
    }
}

/// The colours of the sidebar icon tiles, named after the Apple system palette.
public enum AreaTileColor: CaseIterable, Sendable {
    case blue, purple, orange, green, pink, gray
}
