import Foundation

/// The menu text shown when capture could not start.
public enum CaptureProblem {
    private static let prefix = "Aufzeichnung inaktiv: "

    /// Names the reason when the user can fix it; otherwise keeps a generic text, because other
    /// errors carry technical detail that does not belong in the menu.
    public static func menuText(for error: Error) -> String {
        if let migrationError = error as? LegacyMigrationError,
            let description = migrationError.errorDescription
        {
            return prefix + description
        }
        return prefix + "Datenbank oder Einstellungen nicht lesbar"
    }
}
