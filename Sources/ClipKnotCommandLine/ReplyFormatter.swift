import ClipKnotWire
import Foundation

/// What the tool prints and the exit code it ends with.
public struct ToolOutput: Error, Equatable, Sendable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32

    public init(stdout: String = "", stderr: String = "", exitCode: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }
}

/// Renders a reply from the app.
///
/// Plain output, one fact per line, newline-terminated, so it pipes into `cut`, `awk` and `while
/// read`:
/// - `search`: `id<TAB>kind<TAB>ISO-8601 UTC date<TAB>preview`, with tabs and line breaks in the
///   preview replaced by spaces.
/// - `get`: the text exactly as stored, with no newline added, so redirecting it to a file
///   reproduces the entry byte for byte.
/// - `add`: `added <id>`, `duplicate <id>` or `not stored: <reason>` (all exit 0, the request was
///   understood).
/// - `copy`: `copied`. `filters`: one name per line.
///
/// With `json`, standard output is the reply as JSON followed by a newline, for every reply
/// including failures. A failure reply always also prints its fixed message to standard error and
/// exits 1, or 3 when the interface is off.
public func format(_ reply: ScriptReply, json: Bool) -> ToolOutput {
    var stdout = ""
    var stderr = ""
    var exitCode: Int32 = 0
    if case .failure(let code) = reply {
        stderr = code.message + "\n"
        exitCode = code == .interfaceOff ? ExitCode.unavailable : ExitCode.failure
    }
    if json {
        guard let data = try? ScriptFraming.encode(reply) else {
            return failure(.tooLarge)
        }
        stdout = String(decoding: data, as: UTF8.self)
    } else {
        stdout = plainText(for: reply)
    }
    return ToolOutput(stdout: stdout, stderr: stderr, exitCode: exitCode)
}

/// A failure that happened before or without a reply from the app.
func failure(_ code: ScriptErrorCode) -> ToolOutput {
    ToolOutput(
        stderr: code.message + "\n",
        exitCode: code == .interfaceOff ? ExitCode.unavailable : ExitCode.failure)
}

enum ExitCode {
    static let failure: Int32 = 1
    static let usage: Int32 = 2
    static let unavailable: Int32 = 3
}

private func plainText(for reply: ScriptReply) -> String {
    switch reply {
    case .entries(let entries):
        let dateFormatter = ISO8601DateFormatter()
        return entries.map { entry in
            [
                String(entry.id), entry.kind, dateFormatter.string(from: entry.copiedAt),
                singleLine(entry.preview),
            ].joined(separator: "\t") + "\n"
        }.joined()
    case .text(let text):
        return text
    case .added(let id, let isDuplicate):
        return (isDuplicate ? "duplicate \(id)" : "added \(id)") + "\n"
    case .notStored(let reason):
        return "not stored: \(reason)\n"
    case .copied:
        return "copied\n"
    case .filters(let names):
        return names.map { $0 + "\n" }.joined()
    case .failure:
        return ""
    }
}

private func singleLine(_ text: String) -> String {
    String(
        text.unicodeScalars.map { scalar in
            ["\t", "\n", "\r"].contains(scalar) ? " " : Character(scalar)
        })
}
