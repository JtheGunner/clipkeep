import AppKit
import ClipKnotCore
import Foundation

/// Tells a user upgrading from Clipkeep why macOS is about to ask for the Keychain password.
enum LegacyKeychainExplanation {
    private static let shownKey = "legacyKeychainExplanationShown"

    /// Shows the explanation the first time only. Blocks the calling background task until the
    /// user confirms, so the macOS prompt does not appear before it.
    static func showOnce() {
        guard !UserDefaults.standard.bool(forKey: shownKey) else { return }
        UserDefaults.standard.set(true, forKey: shownKey)
        DispatchQueue.main.sync {
            let alert = NSAlert()
            alert.messageText = "\(AppInfo.name) übernimmt Ihre Daten von Clipkeep"
            alert.informativeText =
                "macOS kann gleich mehrmals nach Ihrem Schlüsselbund-Passwort fragen, weil der "
                + "Datenbankschlüssel und die geparkten Geheimnisse noch für Clipkeep freigegeben "
                + "sind. Bitte erlauben Sie den Zugriff, am besten mit «Immer erlauben»."
            alert.addButton(withTitle: "Weiter")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
