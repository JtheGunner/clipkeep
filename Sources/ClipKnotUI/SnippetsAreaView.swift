import AppKit
import ClipKnotCore
import SwiftUI

private typealias SnippetSort = AreaTableSort<Snippet, SnippetSortKey>

/// The snippets area: filters, the table of snippets and the selected snippet below it. The
/// divider between them is draggable and its position is remembered (see `AreaListDetail`).
struct SnippetsAreaView: View {
    @Bindable var model: SnippetsModel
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
                        Divider()
                        SnippetLanguageOptions {
                            Text($0.displayName).tag(SnippetLanguage?.some($0))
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
        let variantID: Int64?
    }

    private var currentTarget: EditTarget {
        EditTarget(snippetID: model.selectedID, variantID: model.selectedVariantID)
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
        if let reason = model.saveEditedText(editDraft, ofVariant: editTarget?.variantID) {
            editError = reason
        } else {
            stopEditing()
        }
    }

    private var table: some View {
        AreaTable(
            area: "snippets", style: .roomy, rows: model.shown,
            selection: Binding(get: { model.selectedID }, set: { model.select($0) }),
            defaultSort: SnippetSort(key: .lastUsed, order: .reverse),
            empty: AreaEmptyState(
                title: "Keine Snippets", systemImage: "curlybraces",
                description: model.emptySelectionMessage),
            onSort: { model.setSort($0.key, ascending: $0.order == .forward) },
            onDelete: { if model.asksBeforeDeletingSelected { confirmsDeletion = true } },
            onOpen: { id in
                model.select(id)
                model.copySelected()
            },
            menu: rowMenu,
            columns: {
                TableColumn("Snippet", sortUsing: SnippetSort(key: .title)) {
                    AreaPrimaryCell(
                        leading: .tile($0.language.shortCode),
                        title: PaletteRow(snippet: $0).title, subtitle: model.topic(of: $0),
                        titleStyle: .code, fullText: $0.text, tooltipIncludesSubtitle: true)
                }
                .width(min: 200, ideal: 340)
                .disabledCustomizationBehavior(.visibility)
                .customizationID("title")
                TableColumn("Varianten") { snippet in
                    if snippet.variantCount > 1 {
                        AreaCountCell(
                            count: snippet.variantCount, style: .symbol("square.on.square")
                        )
                        .help("\(snippet.variantCount) Varianten: Texte mit demselben Aufbau")
                    }
                }
                .width(.symbolCount)
                .customizationID("variants")
                TableColumn("Sprache", sortUsing: SnippetSort(key: .language)) {
                    AreaTextCell(text: $0.language.displayName)
                }
                .width(.shortLabel)
                .customizationID("language")
                TableColumn("Thema", sortUsing: SnippetSort(key: .topic)) {
                    AreaTextCell(
                        text: model.topic(of: $0) ?? "–", tooltip: model.topic(of: $0))
                }
                .width(.name)
                // The topic is the secondary line of the first column; the column stays for sorting.
                .defaultVisibility(.hidden)
                .customizationID("topic")
                TableColumn(
                    "Zuletzt genutzt", sortUsing: SnippetSort(key: .lastUsed, order: .reverse)
                ) {
                    AreaDateCell(date: $0.lastCopiedAt, style: .relative)
                }
                .width(.relativeDate)
                .customizationID("lastUsed")
                TableColumn("Häufigkeit", sortUsing: SnippetSort(key: .count, order: .reverse)) {
                    AreaCountCell(count: $0.copyCount)
                }
                .width(.total)
                .customizationID("count")
                TableColumn("Angelegt", sortUsing: SnippetSort(key: .created, order: .reverse)) {
                    AreaDateCell(date: $0.createdAt, style: .absolute)
                }
                .width(.absoluteDate)
                .customizationID("created")
            })
    }

    @ViewBuilder private func rowMenu(for id: Int64) -> some View {
        EntryMenuButton(title: "Kopieren", systemImage: "doc.on.doc") {
            model.select(id)
            model.copySelected()
        }
        EntryMenuButton(title: "Bearbeiten", systemImage: "pencil") {
            model.select(id)
            startEditing()
        }
        Menu("Sprache ändern", systemImage: "chevron.left.forwardslash.chevron.right") {
            SnippetLanguageOptions { language in
                Toggle(
                    language.displayName,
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

    /// The buttons on top; below them the code on the left and the facts, classification and
    /// comment of the snippet in an info column on the right, with a divider the user can drag, as
    /// in the clipboard area.
    private var detail: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.section) {
            actions.padding(.horizontal, AreaSpacing.inset)
            if let snippet = model.selected {
                ResizableSplit(area: "snippets", layout: .detailParts) {
                    codePart(of: snippet)
                } second: {
                    infoColumn(of: snippet)
                }
            } else {
                messages
                    .padding(.horizontal, AreaSpacing.inset)
                Spacer(minLength: 0)
            }
        }
        .padding(.top, AreaSpacing.paneTop)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The syntax status and variant, the code, which takes the room that is left, and the
    /// messages. The card keeps the same gap to the bottom of the pane as to its sides.
    private func codePart(of snippet: Snippet) -> some View {
        VStack(alignment: .leading, spacing: AreaSpacing.section) {
            HStack {
                SyntaxStatusView(check: model.syntaxCheck)
                Spacer()
                if model.variants.count > 1 {
                    Picker("Variante", selection: $model.selectedVariantID) {
                        ForEach(Array(model.variants.enumerated()), id: \.element.id) {
                            Text(model.variantTitle(at: $0.offset)).tag(Int64?.some($0.element.id))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320)
                    .help("Die Variante, die angezeigt und mit „Kopieren“ kopiert wird")
                }
            }
            .padding(.horizontal, AreaSpacing.inset)
            code(of: snippet)
                .padding(.horizontal, AreaSpacing.inset)
            messages
                .padding(.horizontal, AreaSpacing.inset)
        }
        .padding(.bottom, AreaSpacing.inset)
    }

    @ViewBuilder private func code(of snippet: Snippet) -> some View {
        if isEditing {
            InputTextArea(
                text: $editDraft, accessibilityTitle: "Text des Snippets",
                minHeight: 140, maxHeight: .infinity)
        } else {
            ScrollView {
                Text(
                    SnippetHighlightedText.attributedString(
                        for: model.displayedText, language: snippet.language)
                )
                .font(AreaFont.code)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AreaSpacing.heading + 2)
            }
            .areaCard()
            .frame(minHeight: 140, maxHeight: .infinity)
        }
    }

    private func infoColumn(of snippet: Snippet) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AreaSpacing.section) {
                AreaInfoBlock(title: "Details", symbol: "info.circle", tint: .blue) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(model.detailFacts, id: \.label) { fact in
                            Text(
                                "\(Text(fact.label + ": ").foregroundStyle(.secondary))\(fact.value)"
                            )
                            .font(AreaFont.note)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                AreaInfoBlock(title: "Einordnung", symbol: "tag", tint: .teal) {
                    SnippetClassificationRow(
                        model: model, snippet: snippet, isDisabled: isEditing)
                }
                AreaInfoBlock(title: "Kommentar", symbol: "text.bubble", tint: .orange) {
                    InputTextArea(
                        text: $model.commentDraft, accessibilityTitle: "Kommentar",
                        minHeight: InputMetrics.commentHeight,
                        maxHeight: InputMetrics.commentHeight,
                        prompt: "Kommentar hinzufügen (⌘↩ speichert)",
                        onSubmit: { model.commitComment() },
                        onFocusChange: { focused in if !focused { model.commitComment() } })
                    if model.holdsCommentDraft {
                        Button("Verwerfen") { model.discardCommentDraft() }
                            .help("Den Entwurf verwerfen und den gespeicherten Kommentar zeigen")
                    }
                }
            }
            .padding(AreaSpacing.inset)
        }
    }

    /// The notice of the last action and the count line.
    private var messages: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.heading) {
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
    }
}
