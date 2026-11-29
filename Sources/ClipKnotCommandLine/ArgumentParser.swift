import ClipKnotWire
import Foundation

/// A command line that cannot be run. The message is a fixed text and never echoes an argument.
public struct UsageError: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

/// Where the request of a parsed command line comes from.
public enum RequestSource: Equatable, Sendable {
    case request(ScriptRequest)
    /// `add --stdin`: the text is read from standard input before the request can be built.
    case addFromStandardInput
}

/// A successfully parsed command line.
public struct Invocation: Equatable, Sendable {
    public let source: RequestSource
    public let json: Bool

    public init(source: RequestSource, json: Bool) {
        self.source = source
        self.json = json
    }
}

public let usageText = """
    Usage:
      clipknot search <query> [--kind KIND] [--limit N]
      clipknot get <id> [--filter NAME]
      clipknot add (--stdin | <text>)
      clipknot copy <id> [--filter NAME]
      clipknot filters

    Options:
      --json    Print the reply as JSON (see the README for the shapes).
      --        Treat everything after it as a positional argument.

    Environment:
      CLIPKNOT_SOCKET    Absolute path of the socket to use instead of the default.

    Exit codes: 0 ok, 1 error reply, 2 usage error, 3 ClipKnot not running or interface off.
    """

/// Decodes raw `argv` entries. Returns nil when any of them is not valid UTF-8, because
/// `CommandLine.arguments` would silently repair such bytes.
public func decodeArguments(_ raw: [[UInt8]]) -> [String]? {
    var decoded: [String] = []
    for bytes in raw {
        guard let argument = String(bytes: bytes, encoding: .utf8) else { return nil }
        decoded.append(argument)
    }
    return decoded
}

/// Parses the arguments after the program name.
public func parse(_ arguments: [String]) -> Result<Invocation, UsageError> {
    var scanner = Scanner(arguments)
    guard let command = scanner.takeCommand() else {
        return .failure(UsageError("Missing command."))
    }
    let allowed: (values: Set<String>, flags: Set<String>)
    switch command {
    case "search": allowed = (["--kind", "--limit"], [])
    case "get", "copy": allowed = (["--filter"], [])
    case "add": allowed = ([], ["--stdin"])
    case "filters": allowed = ([], [])
    default: return .failure(UsageError("Unknown command."))
    }
    let options: ParsedOptions
    switch scanner.scan(values: allowed.values, flags: allowed.flags) {
    case .success(let parsed): options = parsed
    case .failure(let error): return .failure(error)
    }
    return build(command: command, options: options).map {
        Invocation(source: $0, json: options.flags.contains("--json"))
    }
}

private struct ParsedOptions {
    var positionals: [String] = []
    var values: [String: String] = [:]
    var flags: Set<String> = []
}

private struct Scanner {
    private var remaining: [String]

    init(_ arguments: [String]) {
        remaining = arguments
    }

    /// The command is the first argument that is not `--json`.
    mutating func takeCommand() -> String? {
        guard let index = remaining.firstIndex(where: { $0 != "--json" }) else { return nil }
        return remaining.remove(at: index)
    }

    func scan(values: Set<String>, flags: Set<String>) -> Result<ParsedOptions, UsageError> {
        var options = ParsedOptions()
        var index = 0
        var optionsEnded = false
        while index < remaining.count {
            let argument = remaining[index]
            index += 1
            if optionsEnded || !argument.hasPrefix("-") || argument == "-" {
                options.positionals.append(argument)
            } else if argument == "--" {
                optionsEnded = true
            } else if argument == "--json" || flags.contains(argument) {
                guard options.flags.insert(argument).inserted else {
                    return .failure(UsageError("An option is given twice."))
                }
            } else if values.contains(argument) {
                guard index < remaining.count else {
                    return .failure(UsageError("An option is missing its value."))
                }
                guard options.values.updateValue(remaining[index], forKey: argument) == nil else {
                    return .failure(UsageError("An option is given twice."))
                }
                index += 1
            } else {
                return .failure(UsageError("Unknown option."))
            }
        }
        return .success(options)
    }
}

private func build(command: String, options: ParsedOptions) -> Result<RequestSource, UsageError> {
    let positionals = options.positionals
    switch command {
    case "search":
        guard positionals.count == 1 else { return .failure(UsageError("Expected one query.")) }
        let limit: Int
        if let text = options.values["--limit"] {
            guard let parsed = parseLimit(text) else {
                return .failure(
                    UsageError(
                        "The limit must be a number from 1 to \(ScriptLimits.maximumSearchLimit)."))
            }
            limit = parsed
        } else {
            limit = ScriptLimits.defaultSearchLimit
        }
        return .success(
            .request(.search(query: positionals[0], kind: options.values["--kind"], limit: limit)))
    case "get", "copy":
        guard positionals.count == 1 else { return .failure(UsageError("Expected one id.")) }
        guard let id = parseID(positionals[0]) else {
            return .failure(UsageError("The id must be a positive whole number."))
        }
        let filter = options.values["--filter"]
        return .success(
            .request(
                command == "get" ? .get(id: id, filter: filter) : .copy(id: id, filter: filter))
        )
    case "add":
        if options.flags.contains("--stdin") {
            guard positionals.isEmpty else {
                return .failure(UsageError("Give either text or --stdin, not both."))
            }
            return .success(.addFromStandardInput)
        }
        guard positionals.count == 1 else {
            return .failure(UsageError("Expected one text or --stdin."))
        }
        return .success(.request(.add(text: positionals[0])))
    default:
        guard positionals.isEmpty else {
            return .failure(UsageError("This command takes no arguments."))
        }
        return .success(.request(.filters))
    }
}

/// ASCII digits only, so signs, spaces and other numeral systems are rejected.
private func parseDigits(_ text: String) -> String? {
    guard !text.isEmpty, text.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
    return text
}

private func parseID(_ text: String) -> Int64? {
    guard let digits = parseDigits(text), let id = Int64(digits), id > 0 else { return nil }
    return id
}

private func parseLimit(_ text: String) -> Int? {
    guard let digits = parseDigits(text), let limit = Int(digits),
        (1...ScriptLimits.maximumSearchLimit).contains(limit)
    else { return nil }
    return limit
}
