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
/// Plain output never hands stored or user-controlled text to the terminal unescaped: in
/// single-line fields (search preview and kind, filter names, the not-stored reason) control
/// scalars, bidi overrides and line or paragraph separators are written as `\xNN` or `\u{NNNN}`.
/// The `get` text is the exception: it stays byte for byte when standard output is not a terminal,
/// and only on a terminal is it escaped the same way, keeping newlines and tabs.
///
/// With `json`, standard output is the reply in the tool's own JSON format (see `jsonText`)
/// followed by a newline, for every reply the app sent, including failure replies. A failure
/// reply also prints its fixed message to standard error and exits 1, or 3 when the app answered
/// that the interface is off. Failures without a reply (app not running, timeout, unreadable
/// reply, oversized input, usage errors) print nothing to standard output.
public func format(
    _ reply: ScriptReply, json: Bool, standardOutputIsTerminal: Bool = false
) -> ToolOutput {
    var stdout = ""
    var stderr = ""
    var exitCode: Int32 = 0
    if case .failure(let code) = reply {
        stderr = code.message + "\n"
        exitCode = code == .interfaceOff ? ExitCode.unavailable : ExitCode.failure
    }
    if json {
        guard let text = jsonText(for: reply) else {
            return failure(.tooLarge)
        }
        stdout = text
    } else {
        stdout = plainText(for: reply, standardOutputIsTerminal: standardOutputIsTerminal)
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

private func plainText(for reply: ScriptReply, standardOutputIsTerminal: Bool) -> String {
    switch reply {
    case .entries(let entries):
        let dateFormatter = ISO8601DateFormatter()
        return entries.map { entry in
            [
                String(entry.id), singleLine(entry.kind),
                dateFormatter.string(from: entry.copiedAt),
                singleLine(entry.preview),
            ].joined(separator: "\t") + "\n"
        }.joined()
    case .text(let text):
        return standardOutputIsTerminal ? escaped(text, keepingNewlinesAndTabs: true) : text
    case .added(let id, let isDuplicate):
        return (isDuplicate ? "duplicate \(id)" : "added \(id)") + "\n"
    case .notStored(let reason):
        return "not stored: \(singleLine(reason))\n"
    case .copied:
        return "copied\n"
    case .filters(let names):
        return names.map { singleLine($0) + "\n" }.joined()
    case .failure:
        return ""
    }
}

/// Tabs and line breaks become spaces, everything else unsafe is escaped.
private func singleLine(_ text: String) -> String {
    escaped(text, keepingNewlinesAndTabs: false)
}

/// Controls (Cc), the line and paragraph separators and the bidi format characters are replaced
/// by a visible escape.
private func escaped(_ text: String, keepingNewlinesAndTabs: Bool) -> String {
    var result = ""
    for scalar in text.unicodeScalars {
        if scalar == "\t" || scalar == "\n" {
            result.unicodeScalars.append(keepingNewlinesAndTabs ? scalar : " ")
        } else if scalar == "\r" && !keepingNewlinesAndTabs {
            result.append(" ")
        } else if isUnsafeForTerminal(scalar) {
            result +=
                scalar.value <= 0xFF
                ? "\\x" + hex(scalar.value, width: 2) : "\\u{" + hex(scalar.value, width: 4) + "}"
        } else {
            result.unicodeScalars.append(scalar)
        }
    }
    return result
}

private func isUnsafeForTerminal(_ scalar: Unicode.Scalar) -> Bool {
    if scalar.properties.generalCategory == .control { return true }
    switch scalar.value {
    case 0x061C, 0x200E, 0x200F, 0x2028, 0x2029, 0x202A...0x202E, 0x2066...0x2069:
        return true
    default:
        return false
    }
}

private func hex(_ value: UInt32, width: Int) -> String {
    let digits = String(value, radix: 16, uppercase: true)
    return String(repeating: "0", count: max(0, width - digits.count)) + digits
}
