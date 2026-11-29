import ClipKnotWire
import Foundation
import Testing

@testable import ClipKnotCommandLine

@Suite struct SocketClientTests {
    private let missingSocket = URL(
        fileURLWithPath: "/tmp/ckcli-missing-\(UUID().uuidString.prefix(8)).sock")

    @Test func unavailableWhenNoSocket() {
        #expect(throws: ClientError.unavailable) {
            try SocketClient(socketURL: missingSocket).send(.filters)
        }
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": missingSocket.path],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data() })
        let output = tool.run(arguments: ["filters"])
        #expect(output.exitCode == 3)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr == "ClipKnot is not running or the script interface is off\n")
    }

    @Test func roundTripAgainstFakeServer() throws {
        let entry = ScriptEntry(
            id: 4, kind: "text", copiedAt: Date(timeIntervalSince1970: 1_700_000_000),
            preview: "hello")
        let server = try FakeScriptServer(
            .reply(try ScriptFraming.encode(ScriptReply.entries([entry]))))
        defer { server.stop() }

        let reply = try SocketClient(socketURL: server.socketURL)
            .send(.search(query: "hel", kind: nil, limit: 3))

        #expect(reply == .entries([entry]))
        let sent = try ScriptFraming.decode(ScriptRequest.self, from: server.receivedRequest)
        #expect(sent == .search(query: "hel", kind: nil, limit: 3))
    }

    @Test func toolRoundTripUsesTheSocketOverride() throws {
        let server = try FakeScriptServer(.reply(try ScriptFraming.encode(ScriptReply.copied)))
        defer { server.stop() }
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": server.socketURL.path],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data() })

        let output = tool.run(arguments: ["copy", "9"])

        #expect(output.stdout == "copied\n")
        #expect(output.exitCode == 0)
    }

    @Test func hungServerHitsTheTimeout() throws {
        let server = try FakeScriptServer(.hang)
        defer { server.stop() }
        let started = Date()

        #expect(throws: ClientError.timedOut) {
            try SocketClient(socketURL: server.socketURL, timeoutSeconds: 0.4).send(.filters)
        }

        #expect(Date().timeIntervalSince(started) < 3)
    }

    @Test func serverClosingWithoutReplyMapsToExitThree() throws {
        let server = try FakeScriptServer(.closeWithoutReply, connections: 2)
        defer { server.stop() }

        #expect(throws: ClientError.unavailable) {
            try SocketClient(socketURL: server.socketURL).send(.filters)
        }
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": server.socketURL.path],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data() })
        #expect(tool.run(arguments: ["filters"]).exitCode == 3)
    }

    @Test func garbageReplyIsAnErrorNotACrash() throws {
        let server = try FakeScriptServer(.reply(Data("not json\n".utf8)))
        defer { server.stop() }

        #expect(throws: ClientError.invalidReply) {
            try SocketClient(socketURL: server.socketURL).send(.filters)
        }
    }

    @Test func oversizeStandardInputIsRejectedWithoutSending() throws {
        let server = try FakeScriptServer(
            .reply(try ScriptFraming.encode(ScriptReply.added(id: 1, isDuplicate: false))))
        defer { server.stop() }
        var requestedLimit = 0
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": server.socketURL.path],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { limit in
                requestedLimit = limit
                return Data(repeating: UInt8(ascii: "a"), count: ScriptLimits.maximumTextBytes + 1)
            })

        let output = tool.run(arguments: ["add", "--stdin"])

        #expect(requestedLimit == ScriptLimits.maximumTextBytes + 1)
        #expect(output.exitCode == 1)
        #expect(output.stderr == ScriptErrorCode.tooLarge.message + "\n")
        #expect(server.receivedRequest.isEmpty)
    }

    @Test func standardInputWithinTheLimitIsSent() throws {
        let server = try FakeScriptServer(
            .reply(try ScriptFraming.encode(ScriptReply.added(id: 8, isDuplicate: false))))
        defer { server.stop() }
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": server.socketURL.path],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data("piped text\n".utf8) })

        let output = tool.run(arguments: ["add", "--stdin"])

        #expect(output.stdout == "added 8\n")
        let sent = try ScriptFraming.decode(ScriptRequest.self, from: server.receivedRequest)
        #expect(sent == .add(text: "piped text\n"))
    }

    @Test func standardInputThatIsNotUTF8IsAUsageError() {
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": missingSocket.path],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data([0xC3, 0x28]) })

        #expect(tool.run(arguments: ["add", "--stdin"]).exitCode == 2)
    }

    @Test func usageErrorPrintsUsageToStandardError() {
        let tool = CommandLineTool(
            environment: [:], applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data() })

        let output = tool.run(arguments: ["bogus"])

        #expect(output.exitCode == 2)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr.contains("Usage:"))
        #expect(!output.stderr.contains("bogus"))
    }

    @Test func relativeSocketOverrideIsAUsageError() {
        let tool = CommandLineTool(
            environment: ["CLIPKNOT_SOCKET": "relative/path.sock"],
            applicationSupport: URL(fileURLWithPath: "/nonexistent"),
            readStandardInput: { _ in Data() })

        #expect(tool.run(arguments: ["filters"]).exitCode == 2)
    }

    @Test func defaultSocketLivesInApplicationSupport() {
        let support = URL(fileURLWithPath: "/tmp/ckcli-support")
        #expect(
            socketURL(environment: [:], applicationSupport: support)
                == .success(ScriptSocketPath.url(applicationSupport: support)))
    }

    @Test func boundedReadStopsAtTheLimit() throws {
        var descriptors: [Int32] = [0, 0]
        #expect(pipe(&descriptors) == 0)
        let payload = Data(repeating: UInt8(ascii: "x"), count: 5000)
        _ = payload.withUnsafeBytes { Darwin.write(descriptors[1], $0.baseAddress, $0.count) }
        Darwin.close(descriptors[1])
        defer { Darwin.close(descriptors[0]) }

        #expect(readBounded(from: descriptors[0], maximumBytes: 100).count == 100)
    }

    /// A reply whose whole line, newline included, is exactly `total` bytes.
    private func replyLine(totalBytes total: Int) throws -> Data {
        let base = try ScriptFraming.encode(ScriptReply.text("")).count
        return try ScriptFraming.encode(
            ScriptReply.text(String(repeating: "a", count: total - base)))
    }

    @Test func replyLineOfExactlyTheLimitIsAccepted() throws {
        let line = try replyLine(totalBytes: ScriptFraming.maximumMessageBytes)
        #expect(line.count == ScriptFraming.maximumMessageBytes)
        let server = try FakeScriptServer(.reply(line))
        defer { server.stop() }

        let reply = try SocketClient(socketURL: server.socketURL).send(.filters)

        guard case .text(let text) = reply else {
            Issue.record("not a text reply")
            return
        }
        #expect(text.utf8.count > ScriptLimits.maximumTextBytes)
    }

    @Test func replyLineOneByteOverTheLimitIsRejected() throws {
        var line = try replyLine(totalBytes: ScriptFraming.maximumMessageBytes)
        line.insert(UInt8(ascii: " "), at: line.count - 1)
        #expect(line.count == ScriptFraming.maximumMessageBytes + 1)
        let server = try FakeScriptServer(.reply(line))
        defer { server.stop() }

        #expect(throws: ClientError.invalidReply) {
            try SocketClient(socketURL: server.socketURL).send(.filters)
        }
    }

    @Test func unusedFakeServerStopsPromptly() throws {
        let server = try FakeScriptServer(.hang)
        let started = Date()
        server.stop()
        #expect(Date().timeIntervalSince(started) < 1)
    }
}
