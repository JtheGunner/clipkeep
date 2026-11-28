import Foundation

/// The names the app used before it was renamed from Clipkeep to ClipKnot.
/// These literals exist only so the one-time migration can find old data.
public enum LegacyNames {
    public static let supportDirectory = "Clipkeep"
    public static let databaseFile = "clipkeep.db"
    public static let bundleIdentifier = "li.wuermli.clipkeep"
}
