import ClipKnotCore
import Observation

/// Whether the database has been opened. It opens in the background after launch (the Keychain
/// may prompt), so the main window has to cope with it not being there yet.
@MainActor
@Observable
public final class AppServicesModel {
    public enum Status: Equatable, Sendable {
        case starting
        case ready
        case unavailable(String)
    }

    public private(set) var status: Status = .starting
    /// Set exactly when `status` is `.ready`.
    public private(set) var services: AppServices?
    /// The modules that are switched on; all of them until the database is open.
    public private(set) var enabledModules = Set(AppModule.allCases)

    /// The areas the sidebar and the menu offer.
    public var availableAreas: [AppArea] { AppArea.available(modules: enabledModules) }

    public init() {}

    /// The first outcome wins: the database is opened once per launch, so a late second report
    /// must not replace what the window already shows.
    public func markReady(_ services: AppServices) {
        guard status == .starting else { return }
        self.services = services
        status = .ready
        let modules = services.modules
        enabledModules = Self.enabled(in: modules)
        modules.observe { [weak self] in
            Task { @MainActor in self?.enabledModules = Self.enabled(in: modules) }
        }
    }

    /// `message` is shown to the user as is; keep technical detail out of it.
    public func markUnavailable(_ message: String) {
        guard status == .starting else { return }
        status = .unavailable(message)
    }

    private nonisolated static func enabled(in modules: ModuleSwitches) -> Set<AppModule> {
        Set(AppModule.allCases.filter { modules.isEnabled($0) })
    }
}
