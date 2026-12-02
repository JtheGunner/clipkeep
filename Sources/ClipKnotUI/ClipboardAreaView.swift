import AppKit
import ClipKnotCore
import SwiftUI
import UniformTypeIdentifiers

/// The clipboard history area: the entries that pass the day, topic and other filters of the
/// header bar on top, grouped by day, one entry with its context and score explanation below.
struct ClipboardAreaView: View {
    @Bindable var model: ClipboardModel
    @State private var sheet: Sheet?
    @State private var choosesExportFolder = false
    @State private var asksAboutSnippetLanguage = false
    @State private var asksAboutNotSecret = false

    private enum Sheet: Identifiable {
        case newPasteboard
        case renameTopic(TopicSummary)
        case mergeTopic(TopicSummary, [TopicSummary])
        case moveSession(sessionID: Int64, [TopicSummary])

        var id: String {
            switch self {
            case .newPasteboard: "newPasteboard"
            case .renameTopic(let topic): "rename-\(topic.id)"
            case .mergeTopic(let topic, _): "merge-\(topic.id)"
            case .moveSession(let sessionID, _): "move-\(sessionID)"
            }
        }
    }

    var body: some View {
        AreaListDetail(area: "clipboard", listShare: 0.45) {
            entries
        } detail: {
            ClipboardDetailView(model: model, handlers: handlers)
        }
        .toolbar { toolbar }
        .sheet(item: $sheet) { sheet in sheetContent(sheet) }
        .confirmationDialog("Sprache des Snippets", isPresented: $asksAboutSnippetLanguage) {
            Button("Shell") { model.saveAsSnippet(language: .shell) }
            Button("SQL") { model.saveAsSnippet(language: .sql) }
            Button("YAML") { model.saveAsSnippet(language: .yaml) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("ClipKnot erkennt die Sprache dieses Eintrags nicht. Bitte wählen.")
        }
        .confirmationDialog("Als „Kein Secret“ markieren?", isPresented: $asksAboutNotSecret) {
            Button("Markieren") { model.markNotSecret() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(
                "Der Text wird als normaler Zwischenablage-Eintrag gespeichert, auch im Suchindex, und künftig nicht mehr gesichert."
            )
        }
        .fileImporter(isPresented: $choosesExportFolder, allowedContentTypes: [.folder]) {
            if case .success(let url) = $0 { model.export(to: url) }
        }
        .task {
            model.open()
            // Copies and other writers change the database while the area is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { model.refreshIfChanged() }
            }
        }
    }

    // MARK: - Actions

    private var handlers: ClipboardActionHandlers {
        ClipboardActionHandlers(
            newPasteboard: { sheet = .newPasteboard },
            export: { choosesExportFolder = true },
            saveImage: saveImage,
            chooseSnippetLanguage: { asksAboutSnippetLanguage = true },
            confirmNotSecret: { asksAboutNotSecret = true },
            renameTopic: {
                if let topic = model.shownTopic() { sheet = .renameTopic(topic) }
            },
            mergeTopic: {
                guard let topic = model.shownTopic(),
                    let choices = model.topicChoices(excluding: [topic.id])
                else { return }
                sheet = .mergeTopic(topic, choices)
            },
            moveSession: {
                guard let sessionID = model.detailSessionID else { return }
                let current = model.detailTopicID.map { [$0] } ?? []
                if let choices = model.topicChoices(excluding: current) {
                    sheet = .moveSession(sessionID: sessionID, choices)
                }
            })
    }

    /// Asks where to put the image of the shown entry and writes it there.
    private func saveImage() {
        guard let name = model.suggestedImageFileName() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [name.hasSuffix(".png") ? .png : .tiff]
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.saveImage(to: url)
        }
    }

    // MARK: - Entries

    private var entries: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !model.header.isEmpty {
                Text(model.header)
                    .font(AreaFont.note)
                    .foregroundStyle(.secondary)
                    .lineLimit(5)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .textSelection(.enabled)
            }
            AreaTable(
                area: "clipboard", rows: ClipboardTableItem.items(from: model.groups),
                selection: Binding(
                    get: { model.selectedRowID },
                    set: { id in
                        // A day header cannot be selected.
                        if let id, id < 0 { return }
                        model.selectRow(id)
                    }),
                empty: model.trimmedQuery.isEmpty ? .clipboard : .noResults,
                onOpen: { _ in },
                menu: { id in
                    // The menu acts on the row that was clicked, which may not be the selected one.
                    if let state = model.actionState(forRow: id) {
                        ClipboardEntryActions(
                            model: model, state: state, handlers: handlers,
                            prepare: {
                                if model.selectedRowID != id { model.selectRow(id) }
                            })
                    }
                },
                columns: {
                    TableColumn("Inhalt") { item in
                        switch item.content {
                        case .day(let day): ClipboardDayCell(day: day)
                        case .entry(let entry): ClipboardContentCell(model: model, entry: entry)
                        }
                    }
                    .width(min: 200, ideal: 340)
                    .disabledCustomizationBehavior(.visibility)
                    .customizationID("content")
                    TableColumn("Entität") { item in
                        if let entry = item.entry { ClipboardEntityCell(entity: entry.row.entity) }
                    }
                    .width(.name)
                    .customizationID("entity")
                    TableColumn("Größe") { item in
                        if let entry = item.entry {
                            ClipboardSizeCell(model: model, row: entry.row)
                        }
                    }
                    .width(.size)
                    .customizationID("size")
                    TableColumn("Status") { item in
                        if let entry = item.entry { ClipboardStatusCell(row: entry.row) }
                    }
                    .width(.status)
                    .customizationID("status")
                    TableColumn("Kopiert") { item in
                        if let entry = item.entry {
                            AreaDateCell(date: entry.row.copiedAt, style: .absolute)
                        }
                    }
                    .width(.absoluteDate)
                    .customizationID("copied")
                })
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        AreaToolbar(
            search: AreaToolbarSearch(
                text: Binding(get: { model.query }, set: { model.setQuery($0) }),
                prompt: "In den Einträgen suchen"),
            filtersOnly: {
                Picker(
                    "Tag",
                    selection: Binding(get: { model.dayFilter }, set: { model.setDayFilter($0) })
                ) {
                    Text("Alle Tage").tag(Date?.none)
                    ForEach(MonthOfDays.group(model.dayChoices)) { month in
                        Section(ClipboardFormat().monthTitle(month.month)) {
                            ForEach(month.days, id: \.day) {
                                Text(
                                    "\(ClipboardFormat().dayTitle($0.day)) (\($0.sessionCount))"
                                )
                                .tag(Date?.some($0.day))
                            }
                        }
                    }
                }
                .help(
                    "Nur Einträge, die an diesem Tag kopiert wurden, zusammen mit den anderen Filtern"
                )
                .areaToolbarPicker()
                Picker(
                    "Filter",
                    selection: Binding(
                        get: { model.entityFilter }, set: { model.setEntityFilter($0) })
                ) {
                    Text("Alle Entitäten").tag(EntityFilter?.none)
                    ForEach(model.entityChoices, id: \.filter) { choice in
                        Text("\(ClipboardFormat().entityTitle(choice.filter)) (\(choice.uses))")
                            .tag(EntityFilter?.some(choice.filter))
                    }
                }
                .areaToolbarPicker()
                Picker(
                    "Thema",
                    selection: Binding(
                        get: { model.topicFilterID }, set: { model.setTopicFilter(id: $0) })
                ) {
                    Text("Alle Themen").tag(Int64?.none)
                    ForEach(model.topicFilterChoices, id: \.id) {
                        Text("\($0.label) (\($0.sessionCount))").tag(Int64?.some($0.id))
                    }
                }
                .help("Nur Einträge aus Sessions dieses Themas, zusammen mit den anderen Filtern")
                .areaToolbarPicker()
                if model.pasteboardsEnabled {
                    Picker(
                        "Pasteboard",
                        selection: Binding(
                            get: { model.pasteboardFilterID },
                            set: { model.setPasteboardFilter(id: $0) })
                    ) {
                        Text("Alle Pasteboards").tag(Int64?.none)
                        ForEach(model.pasteboardChoices, id: \.id) {
                            Text("\($0.name) (\($0.entryCount))").tag(Int64?.some($0.id))
                        }
                    }
                    .areaToolbarPicker()
                }
            })
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .newPasteboard:
            NewPasteboardSheet(model: model)
        case .renameTopic(let topic):
            TextInputSheet(
                title: "Thema umbenennen",
                detail:
                    "Ein leerer Name stellt die automatische Bezeichnung wieder her. Die Sessions des Themas bleiben danach zusammen.",
                confirmTitle: "Umbenennen",
                initialText: topic.labelIsManual ? topic.label : "", problem: nil
            ) { name in
                model.renameTopic(topic.id, to: name)
                return true
            }
        case .mergeTopic(let topic, let choices):
            TopicChoiceSheet(
                title: "Thema zusammenführen",
                detail:
                    "Alle Sessions von „\(topic.label)“ wandern in das gewählte Thema, das alte verschwindet.",
                confirmTitle: "Zusammenführen", choices: choices
            ) { model.mergeTopic(topic.id, into: $0) }
        case .moveSession(let sessionID, let choices):
            TopicChoiceSheet(
                title: "Session verschieben",
                detail: "Die Session bleibt danach in diesem Thema.",
                confirmTitle: "Verschieben", choices: choices
            ) { model.moveSession(sessionID, toTopic: $0) }
        }
    }
}

/// Asks for the name of a new pasteboard and adds the shown entry to it.
private struct NewPasteboardSheet: View {
    let model: ClipboardModel
    @State private var problem: String?

    var body: some View {
        TextInputSheet(
            title: "Neues Pasteboard", detail: "Der Eintrag wird dem Pasteboard hinzugefügt.",
            confirmTitle: "Anlegen", problem: problem
        ) { name in
            problem = model.createPasteboardForSelected(name: name)
            return problem == nil
        }
    }
}
