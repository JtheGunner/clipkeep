import Foundation

/// Limits shared by the app server and the command-line client.
public enum ScriptLimits {
    public static let maximumTextBytes = 1_000_000
    public static let defaultSearchLimit = 20
    public static let maximumSearchLimit = 100
    public static let requestTimeoutSeconds = 5
}
