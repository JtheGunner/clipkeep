import ClipKnotCommandLine
import Darwin
import Foundation

// Raw `argv` is decoded strictly: `CommandLine.arguments` would repair invalid UTF-8 silently.
let rawArguments = (1..<Int(CommandLine.argc)).map { index -> [UInt8] in
    guard let argument = CommandLine.unsafeArgv[index] else { return [] }
    return Array(UnsafeBufferPointer(start: argument, count: strlen(argument))).map(
        UInt8.init(bitPattern:))
}

/// `fwrite` rather than `fputs`, so a NUL inside the text does not cut the output short.
func write(_ text: String, to stream: UnsafeMutablePointer<FILE>) {
    let bytes = Array(text.utf8)
    fwrite(bytes, 1, bytes.count, stream)
}

let output: ToolOutput
if let arguments = decodeArguments(rawArguments) {
    let applicationSupport =
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support", isDirectory: true)
    output = CommandLineTool(
        environment: ProcessInfo.processInfo.environment, applicationSupport: applicationSupport,
        standardOutputIsTerminal: isatty(STDOUT_FILENO) != 0,
        readStandardInput: { readBounded(from: STDIN_FILENO, maximumBytes: $0) }
    ).run(arguments: arguments)
} else {
    output = ToolOutput(
        stderr: "An argument is not valid UTF-8.\n\(usageText)\n", exitCode: 2)
}

write(output.stdout, to: stdout)
write(output.stderr, to: stderr)
exit(output.exitCode)
