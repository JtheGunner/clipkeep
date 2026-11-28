import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct LegacyDefaultsMigrationTests {
    private struct Fixture {
        let legacyDomain = "li.wuermli.clipknot.tests.legacy.\(UUID().uuidString)"
        let currentDomain = "li.wuermli.clipknot.tests.current.\(UUID().uuidString)"
        let current: UserDefaults

        init(legacy values: [String: Any]) throws {
            current = try #require(UserDefaults(suiteName: currentDomain))
            UserDefaults().setPersistentDomain(values, forName: legacyDomain)
        }

        func migration(keys: [String]) -> LegacyDefaultsMigration {
            LegacyDefaultsMigration(legacyDomain: legacyDomain, current: current, keys: keys)
        }

        var legacyValues: NSDictionary? {
            UserDefaults().persistentDomain(forName: legacyDomain) as NSDictionary?
        }

        func cleanUp() {
            UserDefaults().removePersistentDomain(forName: legacyDomain)
            UserDefaults().removePersistentDomain(forName: currentDomain)
        }
    }

    @Test func copiesAValueThatIsMissingInTheNewDomain() throws {
        let fixture = try Fixture(legacy: ["readsSafariContext": false])
        defer { fixture.cleanUp() }

        let copied = fixture.migration(keys: ["readsSafariContext"]).run()

        #expect(copied == ["readsSafariContext"])
        #expect(fixture.current.object(forKey: "readsSafariContext") as? Bool == false)
    }

    @Test func neverOverwritesAValueSetInTheNewDomain() throws {
        let fixture = try Fixture(legacy: ["readsSafariContext": false])
        defer { fixture.cleanUp() }
        fixture.current.set(true, forKey: "readsSafariContext")

        let copied = fixture.migration(keys: ["readsSafariContext"]).run()

        #expect(copied.isEmpty)
        #expect(fixture.current.object(forKey: "readsSafariContext") as? Bool == true)
    }

    @Test func ignoresKeysTheLegacyDomainDoesNotHave() throws {
        let fixture = try Fixture(legacy: ["somethingElse": 1])
        defer { fixture.cleanUp() }

        let copied = fixture.migration(keys: ["readsSafariContext"]).run()

        #expect(copied.isEmpty)
        #expect(fixture.current.object(forKey: "readsSafariContext") == nil)
        #expect(fixture.current.object(forKey: "somethingElse") == nil)
    }

    @Test func withoutALegacyDomainNothingIsCopied() throws {
        let fixture = try Fixture(legacy: [:])
        defer { fixture.cleanUp() }
        UserDefaults().removePersistentDomain(forName: fixture.legacyDomain)

        #expect(fixture.migration(keys: ["readsSafariContext"]).run().isEmpty)
        #expect(fixture.current.object(forKey: "readsSafariContext") == nil)
    }

    @Test func leavesTheLegacyDomainUntouched() throws {
        let fixture = try Fixture(legacy: ["readsSafariContext": false, "other": "kept"])
        defer { fixture.cleanUp() }
        let before = fixture.legacyValues

        _ = fixture.migration(keys: ["readsSafariContext", "other"]).run()
        fixture.current.set(true, forKey: "readsSafariContext")

        #expect(fixture.legacyValues == before)
        #expect(before?["readsSafariContext"] as? Bool == false)
    }

    @Test func aSecondRunCopiesNothing() throws {
        let fixture = try Fixture(legacy: ["readsSafariContext": false])
        defer { fixture.cleanUp() }
        _ = fixture.migration(keys: ["readsSafariContext"]).run()

        #expect(fixture.migration(keys: ["readsSafariContext"]).run().isEmpty)
    }
}
