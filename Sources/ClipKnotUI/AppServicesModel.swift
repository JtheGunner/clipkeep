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

    public init() {}

    /// The first outcome wins: the database is opened once per launch, so a late second report
    /// must not replace what the window already shows.
    public func markReady(_ services: AppServices) {
        guard status == .starting else { return }
        self.services = services
        status = .ready
    }

    /// `message` is shown to the user as is; keep technical detail out of it.
    public func markUnavailable(_ message: String) {
        guard status == .starting else { return }
        status = .unavailable(message)
    }
}
