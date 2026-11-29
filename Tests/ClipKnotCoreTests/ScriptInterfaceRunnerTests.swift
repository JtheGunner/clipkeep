import ClipKnotWire
import Foundation
import Testing
import os

@testable import ClipKnotCore

@Suite struct ScriptInterfaceRunnerTests {
    private struct Fixture {
        let database: TemporaryDatabase
        let root: URL
        let socketURL: URL
        let interfaceSwitch: ScriptInterfaceSwitch
        let runner: ScriptInterfaceRunner

        /// A short directory under `/tmp` keeps the socket path below the system limit.
        init(switchedOn: Bool) throws {
            database = try TemporaryDatabase()
            root = URL(fileURLWithPath: "/tmp/ckr-\(UUID().uuidString.prefix(8))")
            socketURL = root.appendingPathComponent("run", isDirectory: true)
                .appendingPathComponent("s.sock")
            let opened = try database.open()
            let store = ContentStore(database: opened)
            let handler = ScriptCommandHandler(
                database: opened, search: SearchService(database: opened),
                filters: { [CustomFilter]() }, pipeline: CapturePipeline(store: store),
                clipboard: RecordingScriptClipboard())
            let interfaceSwitch = ScriptInterfaceSwitch(isOn: switchedOn)
            self.interfaceSwitch = interfaceSwitch
            let server = ScriptSocketServer(
                socketURL: socketURL, handler: handler, requestTimeoutSeconds: 5,
                isEnabled: { interfaceSwitch.isOn })
            runner = ScriptInterfaceRunner(
                interfaceSwitch: interfaceSwitch, server: server,
                logger: Logger(subsystem: "clipknot.tests", category: "script-interface"))
        }

        func remove() {
            runner.shutdown()
            database.remove()
            try? FileManager.default.removeItem(at: root)
        }

        func filtersReply() throws -> ScriptReply? {
            let client = try TestSocketClient(connectingTo: socketURL)
            defer { client.close() }
            try client.send(try ScriptFraming.encode(ScriptRequest.filters))
            return client.readReply()
        }
    }

    @Test func turningTheSwitchOnStartsAnsweringAndOffClosesTheSocket() throws {
        let fixture = try Fixture(switchedOn: false)
        defer { fixture.remove() }
        fixture.runner.waitUntilSettled()
        #expect(!FileManager.default.fileExists(atPath: fixture.socketURL.path))

        try fixture.runner.setOn(true)
        fixture.runner.waitUntilSettled()
        #expect(try fixture.filtersReply() == .filters([]))
        #expect(fixture.runner.problem == nil)

        try fixture.runner.setOn(false)
        fixture.runner.waitUntilSettled()
        #expect(!FileManager.default.fileExists(atPath: fixture.socketURL.path))
        #expect(throws: TestSocketClient.Failure.self) {
            _ = try TestSocketClient(connectingTo: fixture.socketURL)
        }
    }

    @Test func startingWithTheSwitchAlreadyOnListens() throws {
        let fixture = try Fixture(switchedOn: true)
        defer { fixture.remove() }

        fixture.runner.apply()
        fixture.runner.waitUntilSettled()

        #expect(fixture.runner.isOn)
        #expect(try fixture.filtersReply() == .filters([]))
    }

    @Test func switchedOffRunnerNeverCreatesTheSocket() throws {
        let fixture = try Fixture(switchedOn: false)
        defer { fixture.remove() }

        fixture.runner.apply()
        fixture.runner.waitUntilSettled()

        #expect(!FileManager.default.fileExists(atPath: fixture.socketURL.path))
        #expect(throws: TestSocketClient.Failure.self) {
            _ = try TestSocketClient(connectingTo: fixture.socketURL)
        }
    }

    @Test func startFailureKeepsTheSwitchOnAndRecordsTheProblem() throws {
        let fixture = try Fixture(switchedOn: true)
        defer { fixture.remove() }
        let runDirectory = fixture.socketURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: runDirectory, withIntermediateDirectories: true)
        try Data("precious".utf8).write(to: fixture.socketURL)

        fixture.runner.apply()
        fixture.runner.waitUntilSettled()

        #expect(fixture.runner.isOn)
        let problem = try #require(fixture.runner.problem)
        #expect(!problem.contains(fixture.root.path))
        #expect(try Data(contentsOf: fixture.socketURL) == Data("precious".utf8))

        // Switching off clears the problem again.
        try fixture.runner.setOn(false)
        fixture.runner.waitUntilSettled()
        #expect(fixture.runner.problem == nil)
    }
}
