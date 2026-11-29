import Foundation

/// Whether the context reader may look at Safari. On unless the user turned it off in the
/// settings: Safari's private windows cannot be told apart from normal ones.
enum SafariContextSetting {
    static let key = "readsSafariContext"

    nonisolated static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
