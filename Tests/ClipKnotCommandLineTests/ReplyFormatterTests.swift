import ClipKnotWire
import Foundation
import Testing

@testable import ClipKnotCommandLine

@Suite struct ReplyFormatterTests {
    private let entry = ScriptEntry(
        id: 12, kind: "text", copiedAt: Date(timeIntervalSince1970: 1_700_000_000),
        preview: "first\tline\nsecond\r\nline")

    @Test func plainSearchLines() {
        let output = format(.entries([entry]), json: false)
        #expect(output.stdout == "12\ttext\t2023-11-14T22:13:20Z\tfirst line second  line\n")
        #expect(output.stderr.isEmpty)
        #expect(output.exitCode == 0)
        #expect(format(.entries([]), json: false).stdout.isEmpty)
    }

    @Test func plainOutputOfTheOtherReplies() {
        #expect(format(.text("a\nb"), json: false).stdout == "a\nb")
        #expect(format(.added(id: 5, isDuplicate: false), json: false).stdout == "added 5\n")
        #expect(format(.added(id: 5, isDuplicate: true), json: false).stdout == "duplicate 5\n")
        #expect(
            format(.notStored(reason: "ignored"), json: false).stdout == "not stored: ignored\n")
        #expect(format(.copied, json: false).stdout == "copied\n")
        #expect(format(.filters(["A", "B"]), json: false).stdout == "A\nB\n")
    }

    @Test func jsonOutputIsValidJSON() throws {
        let output = format(.entries([entry]), json: true)
        #expect(output.exitCode == 0)
        let object = try JSONSerialization.jsonObject(with: Data(output.stdout.utf8))
        #expect(object is [String: Any])
        let decoded = try ScriptFraming.decode(ScriptReply.self, from: Data(output.stdout.utf8))
        #expect(decoded == .entries([entry]))
        #expect(output.stdout.hasSuffix("\n"))
    }

    @Test func failureMapsToExitOne() {
        let output = format(.failure(.notFound), json: false)
        #expect(output.exitCode == 1)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr == ScriptErrorCode.notFound.message + "\n")
        for code in [ScriptErrorCode.secret, .invalidArgument, .tooLarge, .notFound] {
            #expect(format(.failure(code), json: true).exitCode == 1)
        }
    }

    @Test func jsonFailureKeepsStdoutMachineReadable() throws {
        let output = format(.failure(.secret), json: true)
        let decoded = try ScriptFraming.decode(ScriptReply.self, from: Data(output.stdout.utf8))
        #expect(decoded == .failure(.secret))
        #expect(output.stderr == ScriptErrorCode.secret.message + "\n")
    }

    @Test func interfaceOffMapsToExitThree() {
        let output = format(.failure(.interfaceOff), json: false)
        #expect(output.exitCode == 3)
        #expect(output.stderr == ScriptErrorCode.interfaceOff.message + "\n")
    }
}
