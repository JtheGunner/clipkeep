import Foundation

/// Carries the app's own preferences over from Clipkeep's defaults domain, so a setting the
/// user changed there (for example turning off reading Safari addresses) survives the rename.
///
/// A key is copied only when ClipKnot has no value for it yet, so it never overwrites a setting
/// made in ClipKnot and does nothing on later launches. Only Clipkeep's own persistent domain is
/// read, not the global or registration domains, and it is never written.
public struct LegacyDefaultsMigration {
    private let legacyDomain: String
    private let current: UserDefaults
    private let keys: [String]

    /// - Parameters:
    ///   - keys: the preference keys the app persists; everything else (window frames, for
    ///     example) is left behind.
    public init(
        legacyDomain: String = LegacyNames.bundleIdentifier, current: UserDefaults = .standard,
        keys: [String]
    ) {
        self.legacyDomain = legacyDomain
        self.current = current
        self.keys = keys
    }

    /// Returns the keys that were copied.
    @discardableResult
    public func run() -> [String] {
        guard let legacy = current.persistentDomain(forName: legacyDomain) else { return [] }
        var copied: [String] = []
        for key in keys where current.object(forKey: key) == nil {
            guard let value = legacy[key] else { continue }
            current.set(value, forKey: key)
            copied.append(key)
        }
        return copied
    }
}
