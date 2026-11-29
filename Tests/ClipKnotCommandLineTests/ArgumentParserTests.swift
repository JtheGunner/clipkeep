import ClipKnotWire
import Foundation
import Testing

@testable import ClipKnotCommandLine

@Suite struct ArgumentParserTests {
    private func parsed(_ arguments: [String]) throws -> Invocation {
        try parse(arguments).get()
    }

    private func usageError(_ arguments: [String]) -> UsageError? {
        if case .failure(let error) = parse(arguments) { return error }
        return nil
    }

    @Test func searchWithOptions() throws {
        #expect(
            try parsed(["search", "invoice"])
                == Invocation(
                    source: .request(.search(query: "invoice", kind: nil, limit: 20)), json: false))
        #expect(
            try parsed(["search", "--kind", "text", "invoice", "--limit", "5", "--json"])
                == Invocation(
                    source: .request(.search(query: "invoice", kind: "text", limit: 5)), json: true)
        )
    }

    @Test func limitMustBeBetweenOneAndOneHundred() throws {
        for limit in ["0", "101", "-1", "abc", "", "5.5", "99999999999999999999"] {
            #expect(usageError(["search", "x", "--limit", limit]) != nil, "limit \(limit)")
        }
        #expect(
            try parsed(["search", "x", "--limit", "1"]).source
                == .request(.search(query: "x", kind: nil, limit: 1)))
        #expect(
            try parsed(["search", "x", "--limit", "100"]).source
                == .request(.search(query: "x", kind: nil, limit: 100)))
    }

    @Test func getWithFilter() throws {
        #expect(
            try parsed(["get", "42"])
                == Invocation(source: .request(.get(id: 42, filter: nil)), json: false))
        #expect(
            try parsed(["get", "42", "--filter", "Emails"]).source
                == .request(.get(id: 42, filter: "Emails")))
        #expect(
            try parsed(["copy", "7", "--filter", "Links"]).source
                == .request(.copy(id: 7, filter: "Links")))
        #expect(try parsed(["filters"]).source == .request(.filters))
    }

    @Test func addFromArgumentAndFromStdinFlag() throws {
        #expect(try parsed(["add", "hello world"]).source == .request(.add(text: "hello world")))
        #expect(try parsed(["add", "--", "--stdin"]).source == .request(.add(text: "--stdin")))
        #expect(try parsed(["add", "--stdin"]).source == .addFromStandardInput)
        #expect(try parsed(["--json", "add", "--stdin"]).json)
        #expect(usageError(["add", "--stdin", "also text"]) != nil)
        #expect(usageError(["add"]) != nil)
    }

    @Test func copyRequiresPositiveID() {
        for id in ["0", "-5", "+5", "", "1.5", "0x10"] {
            #expect(usageError(["copy", id]) != nil, "id \(id)")
        }
        #expect(usageError(["copy"]) != nil)
        #expect((try? parsed(["copy", "1"])) != nil)
    }

    @Test func rejectsUnknownCommandAndMissingArguments() {
        #expect(usageError([]) != nil)
        #expect(usageError(["frobnicate"]) != nil)
        #expect(usageError(["search"]) != nil)
        #expect(usageError(["search", "a", "b"]) != nil)
        #expect(usageError(["search", "a", "--bogus"]) != nil)
        #expect(usageError(["search", "a", "--limit"]) != nil)
        #expect(usageError(["search", "a", "--limit", "1", "--limit", "2"]) != nil)
        #expect(usageError(["get", "1", "--limit", "3"]) != nil)
        #expect(usageError(["filters", "extra"]) != nil)
    }

    @Test func rejectsNonNumericAndOverflowingIDs() {
        for id in ["abc", "12abc", "9223372036854775808", "99999999999999999999999"] {
            #expect(usageError(["get", id]) != nil, "id \(id)")
        }
        #expect((try? parsed(["get", "9223372036854775807"])) != nil)
    }

    @Test func usageErrorsNeverEchoArguments() {
        let secret = "s3cret-argument"
        for arguments in [
            [secret], ["get", secret], ["search", "a", secret], ["copy", "1", secret],
        ] {
            #expect(usageError(arguments)?.message.contains(secret) == false)
        }
    }

    @Test func rejectsArgumentsThatAreNotValidUTF8() {
        #expect(decodeArguments([Array("add".utf8), [0x68, 0x69]]) == ["add", "hi"])
        #expect(decodeArguments([Array("add".utf8), [0xC3, 0x28]]) == nil)
    }
}
