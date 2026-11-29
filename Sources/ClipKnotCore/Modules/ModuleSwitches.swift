import Foundation

/// The parts of ClipKnot the user can switch off. The clipboard itself is always on.
public enum AppModule: String, CaseIterable, Sendable {
    case snippets
    case notes
    case pasteboards
    case templates

    /// The label in the settings and in lists.
    public var title: String {
        switch self {
        case .snippets: "Snippets"
        case .notes: "Notizen"
        case .pasteboards: "Pasteboards"
        case .templates: "Templates"
        }
    }

    /// What a module covers, shown under its switch.
    public var detail: String {
        switch self {
        case .snippets: "Code-Sammlung, Snippet-Suche und automatisches Erfassen von Snippets."
        case .notes: "Haftnotizen auf dem Bildschirm und der Bereich «Notizen»."
        case .pasteboards: "Benannte Sammlungen von Einträgen mit Kürzeln."
        case .templates: "Textvorlagen mit Feldern."
        }
    }

    fileprivate var settingsKey: String { "modules.\(rawValue).enabled" }
}

/// Which modules are switched on. All are on until the user switches one off; the choice is kept in
/// the settings table. A switched-off module keeps its data, it is only hidden and stops working.
/// Safe to use from any thread.
public final class ModuleSwitches: @unchecked Sendable {
    private let settings: SettingsStore?
    private let lock = NSLock()
    private var enabled: Set<AppModule>
    private var observers: [@Sendable () -> Void] = []

    /// Loads the saved choices. Only a stored `"0"` switches a module off: a damaged value keeps
    /// the module reachable rather than hiding data because of a setting.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        var on = Set(AppModule.allCases)
        for module in AppModule.allCases where try settings.string(module.settingsKey) == "0" {
            on.remove(module)
        }
        enabled = on
    }

    /// In-memory switches without persistence, for tests and previews.
    public init(enabled: Set<AppModule> = Set(AppModule.allCases)) {
        settings = nil
        self.enabled = enabled
    }

    /// All modules on when the saved choices cannot be read; `onError` gets the failure.
    public static func loadOrAllOn(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> ModuleSwitches {
        do {
            return try ModuleSwitches(settings: settings)
        } catch {
            onError(error)
            return ModuleSwitches()
        }
    }

    public func isEnabled(_ module: AppModule) -> Bool {
        lock.withLock { enabled.contains(module) }
    }

    /// Saves the choice first; if saving fails the current state stays and the error is thrown.
    /// Observers are told after a real change, on the calling thread.
    public func setEnabled(_ value: Bool, for module: AppModule) throws {
        guard isEnabled(module) != value else { return }
        try settings?.set(value, for: module.settingsKey)
        let toNotify: [@Sendable () -> Void] = lock.withLock {
            if value { enabled.insert(module) } else { enabled.remove(module) }
            return observers
        }
        for observer in toNotify { observer() }
    }

    /// Runs `observer` after every change of a switch.
    public func observe(_ observer: @escaping @Sendable () -> Void) {
        lock.withLock { observers.append(observer) }
    }
}
