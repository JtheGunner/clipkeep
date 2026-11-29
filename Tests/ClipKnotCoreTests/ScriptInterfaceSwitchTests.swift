import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ScriptInterfaceSwitchTests {
    private final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    @Test func defaultsToOff() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        #expect(!(try ScriptInterfaceSwitch(settings: settings)).isOn)
        #expect(!ScriptInterfaceSwitch().isOn)
    }

    @Test func persistsOn() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        let first = try ScriptInterfaceSwitch(settings: settings)
        try first.setOn(true)
        #expect(first.isOn)
        #expect(try ScriptInterfaceSwitch(settings: settings).isOn)
        try first.setOn(false)
        #expect(!(try ScriptInterfaceSwitch(settings: settings).isOn))
    }

    @Test func damagedValueMeansOff() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("yes", for: "scriptInterface.enabled")
        #expect(!(try ScriptInterfaceSwitch(settings: settings)).isOn)
    }

    @Test func observersRunOnChange() throws {
        let interfaceSwitch = ScriptInterfaceSwitch()
        let calls = CallCounter()
        interfaceSwitch.observe { calls.add() }
        try interfaceSwitch.setOn(false)
        #expect(calls.value == 0)
        try interfaceSwitch.setOn(true)
        #expect(calls.value == 1)
        try interfaceSwitch.setOn(true)
        #expect(calls.value == 1)
        try interfaceSwitch.setOn(false)
        #expect(calls.value == 2)
    }
}
