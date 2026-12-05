import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// The snippets area in a window that is never shown, with one snippet.
@MainActor private struct HostedSnippetsArea {
    let model: SnippetsModel
    let window: HostedAreaWindow

    init() async throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnippetsAreaViewTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let store = SnippetStore(database: database)
        _ = try SnippetCreator(store: store).create(
            text: "ls -la", language: .shell, comment: "Liste")
        let pasteboard = NSPasteboard(
            name: NSPasteboard.Name("snippets-view-test-\(UUID().uuidString)"))
        model = SnippetsModel(store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard))
        window = try await HostedAreaWindow(SnippetsAreaView(model: model))
    }
}

@MainActor
@Suite("Snippets area", .serialized)
struct SnippetsAreaViewTests {
    @Test func theDeleteKeyAsksBeforeDeletingTheSelectedSnippet() async throws {
        let area = try await HostedSnippetsArea()
        try await area.window.selectListRow(0)
        #expect(area.model.selected != nil)

        try await area.window.pressBackspace()
        try await area.window.pressBackspace(isRepeat: true)

        #expect(area.window.requestedDialogs == 1)
        #expect(area.model.shown.count == 1)
    }

    @Test func theDeleteKeyDoesNotAskWithoutASelection() async throws {
        let area = try await HostedSnippetsArea()
        try await area.window.focusList()

        try await area.window.pressBackspace()

        #expect(area.window.requestedDialogs == 0)
        #expect(area.model.shown.count == 1)
    }

    @Test func backspaceInTheCommentDeletesACharacterAndNotTheSnippet() async throws {
        let area = try await HostedSnippetsArea()
        try await area.window.selectListRow(0)
        let comment = try await area.window.focusEditor(holding: "Liste")

        try await area.window.pressBackspace()

        #expect(comment.string == "List")
        #expect(area.window.requestedDialogs == 0)
        #expect(area.model.shown.count == 1)
    }
}
