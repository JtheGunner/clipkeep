import AppKit
import Testing

@testable import ClipkeepCore

@MainActor
@Suite struct OwnCopyWriterTests {
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("li.wuermli.clipkeep.test.\(UUID().uuidString)"))
    }

    @Test func aSecretCopyCarriesTheMarkersForClipboardManagers() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }

        #expect(OwnCopyWriter(pasteboard: pasteboard).copySecret("hunter2", clearAfter: 3_600))

        let types = Set(pasteboard.types?.map(\.rawValue) ?? [])
        #expect(pasteboard.string(forType: .string) == "hunter2")
        #expect(types.contains(OwnCopyWriter.markerType))
        #expect(types.contains("org.nspasteboard.ConcealedType"))
        #expect(types.contains("org.nspasteboard.TransientType"))
    }

    @Test func aSecretCopyIsRemovedAfterTheTimeout() async throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }

        OwnCopyWriter(pasteboard: pasteboard).copySecret("hunter2", clearAfter: 0.05)
        try await Task.sleep(for: .milliseconds(400))

        #expect(pasteboard.string(forType: .string) == nil)
    }

    @Test func anotherCopyInTheMeantimeIsLeftAlone() async throws {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let writer = OwnCopyWriter(pasteboard: pasteboard)

        writer.copySecret("hunter2", clearAfter: 0.2)
        writer.copy("something else")
        try await Task.sleep(for: .milliseconds(500))

        #expect(pasteboard.string(forType: .string) == "something else")
    }

    private func restoredString(after setup: (NSPasteboard) -> Void) -> (
        restored: Bool, text: String?
    ) {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        setup(pasteboard)
        let writer = OwnCopyWriter(pasteboard: pasteboard)
        let backup = writer.backup()
        writer.copy("pasted entry")
        let restored = writer.restore(backup, ifChangeCountIs: pasteboard.changeCount)
        return (restored, pasteboard.string(forType: .string))
    }

    @Test func aNormalItemIsRestoredAfterAPaste() {
        let result = restoredString {
            $0.declareTypes([.string], owner: nil)
            $0.setString("previous", forType: .string)
        }
        #expect(result.restored)
        #expect(result.text == "previous")
    }

    @Test(arguments: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"])
    func aConcealedOrTransientItemIsNeverRestored(markerType: String) {
        let marker = NSPasteboard.PasteboardType(markerType)
        let result = restoredString {
            $0.declareTypes([.string, marker], owner: nil)
            $0.setData(Data(), forType: marker)
            $0.setString("hunter2", forType: .string)
        }
        #expect(result.restored)
        #expect(result.text == nil)
    }

    @Test func aClipkeepSecretIsNeverRestored() {
        let result = restoredString {
            _ = OwnCopyWriter(pasteboard: $0).copySecret("hunter2", clearAfter: 3_600)
        }
        #expect(result.text == nil)
    }

    @Test func aSecretAmongSeveralItemsLeavesTheWholeBackupEmpty() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let plain = NSPasteboardItem()
        plain.setString("plain", forType: .string)
        let secret = NSPasteboardItem()
        secret.setString("hunter2", forType: .string)
        secret.setData(
            Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pasteboard.clearContents()
        pasteboard.writeObjects([plain, secret])

        #expect(OwnCopyWriter(pasteboard: pasteboard).backup().isEmpty)
    }

    @Test func aNewerCopyIsNotOverwrittenByTheRestore() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let writer = OwnCopyWriter(pasteboard: pasteboard)
        writer.copy("previous")
        let backup = writer.backup()
        writer.copy("pasted entry")
        let count = pasteboard.changeCount
        writer.copy("newer")

        #expect(!writer.restore(backup, ifChangeCountIs: count))
        #expect(pasteboard.string(forType: .string) == "newer")
    }

    @Test func aRestoredItemCarriesTheOwnCopyMarker() {
        let pasteboard = makePasteboard()
        defer { pasteboard.releaseGlobally() }
        let writer = OwnCopyWriter(pasteboard: pasteboard)
        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("previous", forType: .string)
        let backup = writer.backup()
        writer.copy("pasted entry")
        writer.restore(backup, ifChangeCountIs: pasteboard.changeCount)

        #expect(pasteboard.types?.map(\.rawValue).contains(OwnCopyWriter.markerType) == true)
    }
}
