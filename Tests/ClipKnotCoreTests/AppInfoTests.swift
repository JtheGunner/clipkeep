import Testing

@testable import ClipKnotCore

@Suite struct AppInfoTests {
    @Test func bundleIdentifierIsReverseDomain() {
        #expect(AppInfo.bundleIdentifier.split(separator: ".").count >= 3)
    }

    @Test func nameIsClipKnot() {
        #expect(AppInfo.name == "ClipKnot")
    }

    @Test func bundleIdentifierIsClipKnot() {
        #expect(AppInfo.bundleIdentifier == "li.wuermli.clipknot")
    }

    @Test func importBundleIdentifierIsClipKnot() {
        #expect(TextImporter.importBundleID == "li.wuermli.clipknot.import")
    }
}
