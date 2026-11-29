import Foundation

/// The menu text shown when capture could not start.
public enum CaptureProblem {
    private static let prefix = "Aufzeichnung inaktiv: "

    /// Names the reason when the user can fix it; otherwise keeps a generic text, because other
    /// errors carry technical detail that does not belong in the menu. Long explanations get a
    /// short title that points to the dialog text from `detailText(for:)`.
    public static func menuText(for error: Error) -> String {
        guard let migrationError = error as? LegacyMigrationError else {
            return prefix + "Datenbank oder Einstellungen nicht lesbar"
        }
        switch migrationError {
        case .legacyKeyMissing:
            return prefix + "Schlüssel fehlt – Details …"
        case .databaseKeyMismatch:
            return prefix + "Schlüssel passt nicht – Details …"
        case .legacyAppRunning, .keychainAccessDenied:
            return prefix + (migrationError.errorDescription ?? "")
        }
    }

    /// The full explanation with the recovery steps for problems whose menu title only points
    /// to it; nil when the menu text already says everything.
    public static func detailText(for error: Error) -> String? {
        guard let migrationError = error as? LegacyMigrationError else { return nil }
        switch migrationError {
        case .legacyKeyMissing, .databaseKeyMismatch:
            return migrationError.errorDescription
        case .legacyAppRunning, .keychainAccessDenied:
            return nil
        }
    }
}
