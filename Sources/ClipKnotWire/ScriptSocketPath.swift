import Foundation

/// Location of the Unix domain socket the app listens on.
public enum ScriptSocketPath {
    public static let fileName = "clipknot.sock"

    public static func url(applicationSupport: URL) -> URL {
        applicationSupport
            .appendingPathComponent("ClipKnot", isDirectory: true)
            .appendingPathComponent("run", isDirectory: true)
            .appendingPathComponent(fileName)
    }
}
