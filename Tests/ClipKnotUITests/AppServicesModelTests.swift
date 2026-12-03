import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct AppServicesModelTests {
    private static func makeServices() throws -> AppServices {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppServicesModelTests-\(UUID().uuidString).db").path
        return AppServices(database: try Database(path: path, key: Data(repeating: 7, count: 32)))
    }

    @Test func everyAreaThatCopiesReportsToTheSameReceiver() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppServicesModelTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        var copied: [CopiedItem] = []
        let services = AppServices(database: database, onCopied: { copied.append($0) })

        services.clipboard.onCopied(.entry(.text))
        services.snippets.onCopied(.snippet)
        services.notes.onCopied(.note)

        #expect(copied == [.entry(.text), .snippet, .note])
    }

    @Test func startsInStartingState() {
        let model = AppServicesModel()
        #expect(model.status == .starting)
        #expect(model.services == nil)
    }

    @Test func markReadyExposesTheServices() throws {
        let model = AppServicesModel()
        let services = try Self.makeServices()
        model.markReady(services)
        #expect(model.status == .ready)
        #expect(model.services === services)
    }

    @Test func markUnavailableKeepsTheMessage() {
        let model = AppServicesModel()
        model.markUnavailable("Datenbank nicht lesbar")
        #expect(model.status == .unavailable("Datenbank nicht lesbar"))
        #expect(model.services == nil)
    }

    @Test func readyIsNotOverwrittenByALaterFailure() throws {
        let model = AppServicesModel()
        let services = try Self.makeServices()
        model.markReady(services)
        model.markUnavailable("später")
        #expect(model.status == .ready)
        #expect(model.services === services)
    }

    @Test func unavailableIsNotOverwrittenByALaterReady() throws {
        let model = AppServicesModel()
        model.markUnavailable("zuerst")
        model.markReady(try Self.makeServices())
        #expect(model.status == .unavailable("zuerst"))
        #expect(model.services == nil)
    }
}
