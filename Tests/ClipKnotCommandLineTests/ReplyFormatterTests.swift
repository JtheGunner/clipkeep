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

    @Test func jsonSearchHasStableShape() {
        let output = format(.entries([entry]), json: true)

        #expect(output.exitCode == 0)
        #expect(
            output.stdout
                == "{\"entries\":[{\"copiedAt\":\"2023-11-14T22:13:20Z\",\"id\":12,"
                + "\"kind\":\"text\",\"preview\":\"first\\tline\\nsecond\\r\\nline\"}]}\n")
        #expect(format(.entries([]), json: true).stdout == "{\"entries\":[]}\n")
    }

    @Test func jsonRepliesHaveStableShapes() {
        #expect(format(.text("a\"b"), json: true).stdout == "{\"text\":\"a\\\"b\"}\n")
        #expect(
            format(.added(id: 7, isDuplicate: false), json: true).stdout
                == "{\"duplicate\":false,\"id\":7}\n")
        #expect(
            format(.added(id: 7, isDuplicate: true), json: true).stdout
                == "{\"duplicate\":true,\"id\":7}\n")
        #expect(
            format(.notStored(reason: "secret"), json: true).stdout
                == "{\"reason\":\"secret\",\"stored\":false}\n")
        #expect(format(.copied, json: true).stdout == "{\"copied\":true}\n")
        #expect(
            format(.filters(["a", "b/c"]), json: true).stdout == "{\"filters\":[\"a\",\"b/c\"]}\n")
    }

    @Test func jsonOutputIsValidJSONWithoutTheInternalEncoding() throws {
        let output = format(.entries([entry]), json: true)
        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(output.stdout.utf8)) as? [String: Any])
        let entries = try #require(object["entries"] as? [[String: Any]])
        #expect(entries.first?["id"] as? Int == 12)
        #expect(!output.stdout.contains("_0"))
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

    @Test func jsonFailureKeepsStdoutMachineReadable() {
        let output = format(.failure(.secret), json: true)
        #expect(
            output.stdout
                == "{\"error\":\"secret\",\"message\":\"\(ScriptErrorCode.secret.message)\"}\n")
        #expect(output.stderr == ScriptErrorCode.secret.message + "\n")
        #expect(output.exitCode == 1)
        let off = format(.failure(.interfaceOff), json: true)
        #expect(off.stdout.contains("\"error\":\"interfaceOff\""))
        #expect(off.exitCode == 3)
    }

    @Test func interfaceOffMapsToExitThree() {
        let output = format(.failure(.interfaceOff), json: false)
        #expect(output.exitCode == 3)
        #expect(output.stderr == ScriptErrorCode.interfaceOff.message + "\n")
    }

    // MARK: - Terminal safety

    private let escape = "\u{1B}"

    @Test func plainSearchEscapesControlAndBidiScalars() {
        let hostile = ScriptEntry(
            id: 1, kind: "text", copiedAt: Date(timeIntervalSince1970: 0),
            preview: "a\(escape)[31mred\u{202E}evil\u{2028}x\u{7F}\u{85}")
        let line = format(.entries([hostile]), json: false).stdout
        #expect(line.contains("a\\x1B[31mred\\u{202E}evil\\u{2028}x\\x7F\\x85"))
        #expect(line.unicodeScalars.allSatisfy { $0 == "\t" || $0 == "\n" || $0.value >= 0x20 })
        #expect(!line.contains(escape))
        #expect(!line.contains("\u{202E}"))
        #expect(!line.contains("\u{2028}"))
    }

    @Test func plainKindFilterNamesAndReasonAreEscaped() {
        let kindEntry = ScriptEntry(
            id: 1, kind: "te\(escape)xt", copiedAt: Date(timeIntervalSince1970: 0), preview: "p")
        #expect(!format(.entries([kindEntry]), json: false).stdout.contains(escape))
        let filters = format(.filters(["Ok", "Bad\(escape)[2J", "Two\nLines"]), json: false).stdout
        #expect(filters == "Ok\nBad\\x1B[2J\nTwo Lines\n")
        let reason = format(.notStored(reason: "no\(escape)pe\u{202A}"), json: false).stdout
        #expect(reason == "not stored: no\\x1Bpe\\u{202A}\n")
    }

    @Test func getIsRawWhenStandardOutputIsNotATerminal() {
        let text = "x\(escape)[31m\u{202E}\ty\r\n"
        let output = format(.text(text), json: false, standardOutputIsTerminal: false)
        #expect(Array(output.stdout.utf8) == Array(text.utf8))
    }

    @Test func getIsEscapedOnATerminalButKeepsNewlinesAndTabs() {
        let text = "x\(escape)[31m\u{202E}\ty\nz\r"
        let output = format(.text(text), json: false, standardOutputIsTerminal: true)
        #expect(output.stdout == "x\\x1B[31m\\u{202E}\ty\nz\\x0D")
    }

    @Test func jsonOutputIsIdenticalOnATerminal() {
        let reply = ScriptReply.text("a\(escape)b")
        #expect(
            format(reply, json: true, standardOutputIsTerminal: true)
                == format(reply, json: true, standardOutputIsTerminal: false))
        #expect(format(reply, json: true).stdout.lowercased().contains("\\u001b"))
    }
}
