import ClipKnotCore

/// An item of the settings sidebar, listed in declaration order: the app-wide settings, the
/// clipboard (always on) and one item per module. A switched-off module keeps its item, because
/// that is where it is switched on again.
public enum SettingsPane: String, CaseIterable, Identifiable, Sendable {
    // The raw value is stored as the last selected pane.
    case general
    case clipboard
    case snippets
    case notes
    case pasteboards
    case templates

    public var id: String { rawValue }

    /// The module the pane switches on and off; nil for panes without a switch.
    var module: AppModule? {
        area.module
    }

    /// The area whose icon the pane shows.
    var area: AppArea {
        switch self {
        case .general: .settings
        case .clipboard: .clipboard
        case .snippets: .snippets
        case .notes: .notes
        case .pasteboards: .pasteboards
        case .templates: .templates
        }
    }

    /// The label in the settings sidebar. A module pane carries the module's name.
    var title: String {
        self == .general ? "Allgemein" : module?.title ?? area.title
    }

    /// The sections of the pane, top to bottom, below the module switch where there is one.
    var sections: [SettingsSection] {
        switch self {
        case .general:
            [
                .start, .notifications, .tools, .appearance, .permissions, .scriptInterface,
                .textImport, .dataTransfer,
            ]
        case .clipboard: [.paste, .capture, .retention, .ignoring, .secrets, .bitwarden]
        case .snippets: [.snippetCapture]
        case .notes: [.noteColors]
        case .pasteboards, .templates: []
        }
    }

    /// Whether the sections can be operated: not while the pane's module is switched off.
    func areOptionsEnabled(modules: Set<AppModule>) -> Bool {
        module.map(modules.contains) ?? true
    }
}

/// A group of settings that belongs to exactly one pane.
enum SettingsSection: CaseIterable {
    case start, notifications, tools, appearance, permissions, scriptInterface, textImport
    case dataTransfer
    case paste, capture, retention, ignoring, secrets, bitwarden
    case snippetCapture
    case noteColors
}
