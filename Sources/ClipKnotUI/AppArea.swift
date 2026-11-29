/// A top-level area of the main window, listed in the sidebar in declaration order.
public enum AppArea: String, CaseIterable, Identifiable, Sendable {
    // The raw value is stored as the last selected area, so it keeps its old name.
    case clipboard = "history"
    case snippets
    case notes
    case pasteboards
    case templates
    // `import` is a keyword, so the case is named after the role and keeps the plain raw value.
    case importer = "import"
    case settings

    /// The area a fresh install opens on.
    public static let `default`: AppArea = .clipboard

    public var id: String { rawValue }

    /// The sidebar label and the window title.
    public var title: String {
        switch self {
        case .clipboard: "Zwischenablage"
        case .snippets: "Snippets"
        case .notes: "Notizen"
        case .pasteboards: "Pasteboards"
        case .templates: "Templates"
        case .importer: "Import"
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
        case .importer: "square.and.arrow.down"
        case .settings: "gearshape"
        }
    }
}
