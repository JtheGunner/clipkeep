import Foundation
import Testing

@testable import ClipKnotWire

@Suite struct ScriptWireTests {
    @Test func requestRoundTrip() throws {
        let requests: [ScriptRequest] = [
            .search(query: "invoice", kind: "text", limit: 20),
            .search(query: "", kind: nil, limit: 5),
            .get(id: 42, filter: nil),
            .get(id: 42, filter: "Emails"),
            .add(text: "hello\nworld"),
            .copy(id: 7, filter: "Links"),
            .filters,
        ]
        for request in requests {
            let data = try ScriptFraming.encode(request)
            #expect(try ScriptFraming.decode(ScriptRequest.self, from: data) == request)
        }
    }

    @Test func replyRoundTrip() throws {
        let entry = ScriptEntry(
            id: 3, kind: "text", copiedAt: Date(timeIntervalSince1970: 1_700_000_000),
            preview: "hi")
        let replies: [ScriptReply] = [
            .entries([entry]),
            .text("body"),
            .added(id: 9, isDuplicate: true),
            .notStored(reason: "ignored"),
            .copied,
            .filters(["A", "B"]),
            .failure(.secret),
        ]
        for reply in replies {
            let data = try ScriptFraming.encode(reply)
            #expect(try ScriptFraming.decode(ScriptReply.self, from: data) == reply)
        }
    }

    @Test func framingEndsWithNewline() throws {
        let data = try ScriptFraming.encode(ScriptRequest.add(text: "a\nb"))
        #expect(data.last == UInt8(ascii: "\n"))
        #expect(data.dropLast().contains(UInt8(ascii: "\n")) == false)
    }

    /// An encoded `add` request whose total size (newline included) is exactly `total` bytes.
    private func addMessage(totalBytes total: Int) throws -> Data {
        let overhead = try ScriptFraming.encode(ScriptRequest.add(text: "")).count
        let text = String(repeating: "a", count: total - overhead)
        var data = try JSONEncoder().encode(ScriptRequest.add(text: text))
        data.append(UInt8(ascii: "\n"))
        return data
    }

    @Test func framingAcceptsMessageAtTheLimit() throws {
        let data = try addMessage(totalBytes: ScriptFraming.maximumMessageBytes)
        #expect(data.count == ScriptFraming.maximumMessageBytes)
        let request = try ScriptFraming.decode(ScriptRequest.self, from: data)
        guard case .add(let text) = request else {
            Issue.record("expected an add request")
            return
        }
        #expect(try ScriptFraming.encode(request).count == ScriptFraming.maximumMessageBytes)
        #expect(!text.isEmpty)
    }

    @Test func framingRejectsOversizedMessage() throws {
        let data = try addMessage(totalBytes: ScriptFraming.maximumMessageBytes + 1)
        #expect(data.count == ScriptLimits.maximumTextBytes + 4097)
        #expect(throws: ScriptFraming.FramingError.messageTooLarge) {
            try ScriptFraming.decode(ScriptRequest.self, from: data)
        }
    }

    @Test func encodeRejectsOversizedMessage() {
        let text = String(repeating: "a", count: ScriptFraming.maximumMessageBytes)
        #expect(throws: ScriptFraming.FramingError.messageTooLarge) {
            try ScriptFraming.encode(ScriptRequest.add(text: text))
        }
    }

    @Test func errorMessagesContainNoPlaceholders() {
        let codes: [ScriptErrorCode] = [
            .interfaceOff, .notFound, .secret, .invalidArgument, .tooLarge,
        ]
        for code in codes {
            #expect(!code.message.isEmpty)
            #expect(!code.message.contains("%"))
        }
    }

    @Test func limitsHaveSpecifiedValues() {
        #expect(ScriptLimits.maximumTextBytes == 1_000_000)
        #expect(ScriptLimits.defaultSearchLimit == 20)
        #expect(ScriptLimits.maximumSearchLimit == 100)
        #expect(ScriptLimits.requestTimeoutSeconds == 5)
    }

    @Test func socketPathUnderLimit() {
        #expect(ScriptSocketPath.fileName == "clipknot.sock")
        let support = URL(fileURLWithPath: "/Users/jeffry/Library/Application Support")
        let url = ScriptSocketPath.url(applicationSupport: support)
        #expect(url.path == "/Users/jeffry/Library/Application Support/ClipKnot/run/clipknot.sock")
        #expect(url.path.utf8.count < 104)
    }
}
