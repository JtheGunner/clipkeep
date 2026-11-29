import ClipKnotWire
import Darwin
import Foundation

/// The location of the app's socket: `CLIPKNOT_SOCKET` when set, otherwise the default one in the
/// user's Application Support directory.
public func socketURL(environment: [String: String], applicationSupport: URL) -> Result<
    URL, UsageError
> {
    guard let override = environment["CLIPKNOT_SOCKET"], !override.isEmpty else {
        return .success(ScriptSocketPath.url(applicationSupport: applicationSupport))
    }
    guard override.hasPrefix("/") else {
        return .failure(UsageError("CLIPKNOT_SOCKET must be an absolute path."))
    }
    return .success(URL(fileURLWithPath: override))
}

/// Reads from a descriptor until end of input or until `maximumBytes` were read.
public func readBounded(from descriptor: Int32, maximumBytes: Int) -> Data {
    var data = Data()
    var chunk = [UInt8](repeating: 0, count: 64 * 1024)
    while data.count < maximumBytes {
        let wanted = min(chunk.count, maximumBytes - data.count)
        let count = Darwin.read(descriptor, &chunk, wanted)
        if count < 0, errno == EINTR { continue }
        guard count > 0 else { break }
        data.append(contentsOf: chunk[0..<count])
    }
    return data
}

/// Runs one command line from parsing to the output that is printed.
public struct CommandLineTool {
    private let environment: [String: String]
    private let applicationSupport: URL
    private let timeoutSeconds: TimeInterval
    private let standardOutputIsTerminal: Bool
    private let readStandardInput: (Int) -> Data

    /// `readStandardInput` receives the most bytes it may return.
    public init(
        environment: [String: String], applicationSupport: URL,
        timeoutSeconds: TimeInterval = TimeInterval(ScriptLimits.requestTimeoutSeconds),
        standardOutputIsTerminal: Bool = false,
        readStandardInput: @escaping (Int) -> Data
    ) {
        self.standardOutputIsTerminal = standardOutputIsTerminal
        self.environment = environment
        self.applicationSupport = applicationSupport
        self.timeoutSeconds = timeoutSeconds
        self.readStandardInput = readStandardInput
    }

    /// `arguments` are the arguments after the program name.
    public func run(arguments: [String]) -> ToolOutput {
        let invocation: Invocation
        switch parse(arguments) {
        case .success(let parsed): invocation = parsed
        case .failure(let error): return usageFailure(error)
        }
        let socket: URL
        switch socketURL(environment: environment, applicationSupport: applicationSupport) {
        case .success(let url): socket = url
        case .failure(let error): return usageFailure(error)
        }
        let request: ScriptRequest
        switch resolveRequest(invocation.source) {
        case .success(let resolved): request = resolved
        case .failure(let output): return output
        }
        do {
            let reply = try SocketClient(socketURL: socket, timeoutSeconds: timeoutSeconds)
                .send(request)
            return format(
                reply, json: invocation.json, standardOutputIsTerminal: standardOutputIsTerminal)
        } catch {
            return clientFailure(error as? ClientError ?? .unavailable)
        }
    }

    private func resolveRequest(_ source: RequestSource) -> Result<ScriptRequest, ToolOutput> {
        switch source {
        case .request(let request):
            return .success(request)
        case .addFromStandardInput:
            // One byte more than allowed, to tell "exactly at the limit" from "over it".
            let data = readStandardInput(ScriptLimits.maximumTextBytes + 1)
            guard data.count <= ScriptLimits.maximumTextBytes else {
                return .failure(failure(.tooLarge))
            }
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(usageFailure(UsageError("Standard input is not valid UTF-8.")))
            }
            return .success(.add(text: text))
        }
    }

    private func usageFailure(_ error: UsageError) -> ToolOutput {
        ToolOutput(stderr: "\(error.message)\n\(usageText)\n", exitCode: ExitCode.usage)
    }

    private func clientFailure(_ error: ClientError) -> ToolOutput {
        switch error {
        case .unavailable:
            return ToolOutput(
                stderr: "ClipKnot is not running or the script interface is off\n",
                exitCode: ExitCode.unavailable)
        case .timedOut:
            return ToolOutput(
                stderr: "ClipKnot did not answer in time.\n", exitCode: ExitCode.failure)
        case .requestTooLarge:
            return failure(.tooLarge)
        case .invalidReply:
            return ToolOutput(
                stderr: "ClipKnot sent a reply that could not be read.\n",
                exitCode: ExitCode.failure)
        }
    }
}
