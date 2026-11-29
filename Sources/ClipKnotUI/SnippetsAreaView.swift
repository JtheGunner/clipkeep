import AppKit
import ClipKnotCore
import SwiftUI

/// The sort order the table header asks for. The model sorts; the comparator only carries the
/// column and direction between the header and `SnippetsModel.setSort`.
private struct ColumnOrder: SortComparator, Hashable {
    var key: SnippetSortKey
    var order: SortOrder = .forward

    func compare(_ lhs: Snippet, _ rhs: Snippet) -> ComparisonResult { .orderedSame }
}

/// The snippets area: filters, the table of snippets and the selected snippet below it. The
/// divider between them is draggable and its position is remembered (see `AreaListDetail`).
struct SnippetsAreaView: View {
    @Bindable var model: SnippetsModel
    @State private var sortOrder = [ColumnOrder(key: .lastUsed, order: .reverse)]
    @State private var showsCreateSheet = false
    @State private var confirmsDeletion = false
    @State private var isEditing = false
    @State private var editDraft = ""
    @State private var editError: String?
    @State private var editTarget: EditTarget?
    @State private var topicSheetSnippet: Snippet?

    var body: some View {
        AreaListDetail(area: "snippets", listShare: 0.45) {
            table
        } detail: {
            detail
        }
        .toolbar {
            AreaToolbar(
                search: AreaToolbarSearch(text: $model.query.text, prompt: "Snippets durchsuchen"),
                help: HelpTexts.snippets,
                actions: {
                    Button("Snippet hinzufügen", systemImage: "plus") { showsCreateSheet = true }
                        .help("Ein Snippet von Hand hinzufügen")
                },
                filters: {
                    Picker("Sprache", selection: $model.query.language) {
                        Text("Alle Sprachen").tag(SnippetLanguage?.none)
                        ForEach(SnippetLanguage.allCases, id: \.self) {
                            Text(SnippetsModel.languageName($0)).tag(SnippetLanguage?.some($0))
                        }
                    }
                    .areaToolbarPicker()
                    TopicPicker(
                        options: model.topics.map { TopicOption(name: $0.name, count: $0.count) },
                        selection: $model.query.topic
                    )
                    .areaToolbarPicker()
                    .help(
                        "Ohne eigenes Thema steht es im Text: Programm, Tabelle oder Schlüssel")
                })
        }
        .sheet(isPresented: $showsCreateSheet) { SnippetCreateSheet(model: model) }
        .sheet(item: $topicSheetSnippet) { SnippetTopicSheet(model: model, snippet: $0) }
        .confirmationDialog("Snippet löschen?", isPresented: $confirmsDeletion) {
            Button("Löschen", role: .destructive) { model.deleteSelected() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(
                "Das Snippet wird entfernt und nicht wieder automatisch erfasst. Über „Als Snippet speichern“ in der Zwischenablage lässt es sich zurückholen."
            )
        }
        .task { model.reload() }
        // Captures add snippets while the window is in the background.
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) {
            _ in model.reload()
        }
        // A comment still being typed is saved when the window closes, the app goes to the
        // background or it quits, not only when the field loses focus.
        .onDisappear { model.commitComment() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
            _ in model.commitComment()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
        ) { _ in model.commitComment() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in model.commitComment() }
        .onChange(of: sortOrder) {
            if let first = sortOrder.first {
                model.setSort(first.key, ascending: first.order == .forward)
            }
        }
        // Another snippet or variant is another text: an edit in progress is dropped. The edit
        // remembers what it started on, so a menu that selects a row and then starts editing it
        // is not dropped by the selection change it caused itself.
        .onChange(of: currentTarget) {
            if isEditing && editTarget != currentTarget { stopEditing() }
        }
    }

    /// The snippet and variant whose text is shown.
    private struct EditTarget: Equatable {
        let snippetID: Int64?
        let variantIndex: Int
    }

    private var currentTarget: EditTarget {
        EditTarget(snippetID: model.selectedID, variantIndex: model.variantIndex)
    }

    private func startEditing() {
        editDraft = model.displayedText
        editError = nil
        editTarget = currentTarget
        isEditing = true
    }

    private func stopEditing() {
        isEditing = false
        editError = nil
    }

    private func saveEdit() {
        if let reason = model.saveEditedText(editDraft) {
            editError = reason
        } else {
            stopEditing()
        }
    }

    private var table: some View {
        Table(
            model.shown,
            selection: Binding(get: { model.selectedID }, set: { model.select($0) }),
            sortOrder: $sortOrder
        ) {
            TableColumn("Snippet", sortUsing: ColumnOrder(key: .title, order: .forward)) {
                Text(PaletteRow(snippet: $0).title)
                    .font(AreaFont.code)
                    .lineLimit(1)
            }
            TableColumn("Varianten") { snippet in
                if snippet.variantCount > 1 {
                    Label("\(snippet.variantCount)", systemImage: "square.on.square")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .help("\(snippet.variantCount) Varianten: Texte mit demselben Aufbau")
                }
            }
            .width(min: 56, ideal: 64, max: 90)
            TableColumn("Sprache", sortUsing: ColumnOrder(key: .language, order: .forward)) {
                Text(SnippetsModel.languageName($0.language)).foregroundStyle(.secondary)
            }
            .width(min: 56, ideal: 70, max: 100)
            TableColumn("Thema", sortUsing: ColumnOrder(key: .topic, order: .forward)) {
                Text(model.topic(of: $0) ?? "–").foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 70, ideal: 110)
            TableColumn("Zuletzt genutzt", sortUsing: ColumnOrder(key: .lastUsed, order: .reverse))
            {
                Text(SnippetsModel.relativeDate($0.lastCopiedAt)).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120)
            TableColumn("Angelegt", sortUsing: ColumnOrder(key: .created, order: .reverse)) {
                Text(SnippetsModel.absoluteDate($0.createdAt)).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 130)
            TableColumn("Häufigkeit", sortUsing: ColumnOrder(key: .count, order: .reverse)) {
                Text("\($0.copyCount)×").foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 64, ideal: 80)
        }
        .contextMenu(forSelectionType: Int64.self) { ids in
            // The menu acts on the row that was clicked, which may not be the selected one; over
            // empty space there is no menu.
            if let id = ids.first {
                EntryMenuButton(title: "Kopieren", systemImage: "doc.on.doc") {
                    model.select(id)
                    model.copySelected()
                }
                EntryMenuButton(title: "Bearbeiten", systemImage: "pencil") {
                    model.select(id)
                    startEditing()
                }
                Menu("Sprache ändern", systemImage: "chevron.left.forwardslash.chevron.right") {
                    ForEach(SnippetLanguage.allCases, id: \.self) { language in
                        Toggle(
                            SnippetsModel.languageName(language),
                            isOn: Binding(
                                get: { model.all.first { $0.id == id }?.language == language },
                                set: { _ in model.changeLanguage(of: id, to: language) }))
                    }
                }
                .disabled(isEditing)
                EntryMenuButton(title: "Thema festlegen …", systemImage: "tag") {
                    model.select(id)
                    topicSheetSnippet = model.selected
                }
                .disabled(isEditing)
                EntryDeleteMenuButton {
                    model.select(id)
                    confirmsDeletion = true
                }
            }
        } primaryAction: { ids in
            guard let id = ids.first else { return }
            model.select(id)
            model.copySelected()
        }
        .overlay {
            if model.shown.isEmpty {
                ContentUnavailableView(
                    "Keine Snippets", systemImage: "curlybraces",
                    description: Text(model.emptySelectionMessage))
            }
        }
        .frame(minHeight: 160)
    }

    /// The buttons above the text, as in the clipboard area; they wrap when the area is narrow.
    private var actions: some View {
        WrappingLayout {
            if isEditing {
                Button("Abbrechen") { stopEditing() }
                    .keyboardShortcut(.cancelAction)
                Button("Speichern") { saveEdit() }
                    .keyboardShortcut("s", modifiers: .command)
            } else {
                Button("Bearbeiten", systemImage: "pencil") { startEditing() }
                    .disabled(model.selected == nil)
                    .help("Den Text des angezeigten Snippets ändern")
            }
            Button("Löschen …", systemImage: "trash") { confirmsDeletion = true }
                .disabled(model.selected == nil)
            Button("Kopieren", systemImage: "doc.on.doc") { model.copySelected() }
                .disabled(model.selected == nil)
                .keyboardShortcut("c", modifiers: [.command, .shift])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 8) {
            actions
            if let snippet = model.selected {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        SyntaxStatusView(check: model.syntaxCheck)
                        Text(model.detailLine)
                            .font(AreaFont.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    if model.variants.count > 1 {
                        Picker("Variante", selection: $model.variantIndex) {
                            ForEach(model.variants.indices, id: \.self) {
                                Text(model.variantTitle(at: $0)).tag($0)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 320)
                        .help("Die Variante, die angezeigt und mit „Kopieren“ kopiert wird")
                    }
                }
                SnippetClassificationRow(model: model, snippet: snippet, isDisabled: isEditing)
                InputTextArea(
                    text: $model.commentDraft, accessibilityTitle: "Kommentar",
                    minHeight: InputMetrics.commentHeight, maxHeight: InputMetrics.commentHeight,
                    prompt: "Kommentar hinzufügen (⌘↩ speichert)",
                    onSubmit: { model.commitComment() },
                    onFocusChange: { focused in if !focused { model.commitComment() } })
                if isEditing {
                    InputTextArea(
                        text: $editDraft, accessibilityTitle: "Text des Snippets",
                        minHeight: 140, maxHeight: 140)
                } else {
                    ScrollView {
                        Text(
                            SnippetHighlightedText.attributedString(
                                for: model.displayedText, language: snippet.language)
                        )
                        .font(AreaFont.code)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    }
                    .areaCard()
                    .frame(height: 140)
                }
            }
            if let notice = editError ?? model.notice {
                HStack {
                    ToneLabel(tone: .failure, text: notice)
                    if editError == nil, model.collidingSnippetID != nil {
                        Button("Zum vorhandenen Snippet") { model.showCollidingSnippet() }
                            .font(AreaFont.detail)
                    }
                }
            }
            Text(model.countText).font(AreaFont.detail).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
