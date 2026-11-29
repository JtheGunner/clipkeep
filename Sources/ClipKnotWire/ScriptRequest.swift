import Foundation

/// A request sent by the `clipknot` command-line tool to the running app.
public enum ScriptRequest: Codable, Equatable, Sendable {
    case search(query: String, kind: String?, limit: Int)
    case get(id: Int64, filter: String?)
    case add(text: String)
    case copy(id: Int64, filter: String?)
    case filters
}
