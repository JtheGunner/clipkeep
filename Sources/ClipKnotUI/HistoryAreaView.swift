import AppKit
import ClipKnotCore
import SwiftUI
import UniformTypeIdentifiers

/// The history area: sessions by day or topic on the left, the entries of the selection in the
/// middle, one entry with its context and score explanation below.
struct HistoryAreaView: View {
    @Bindable var model: HistoryModel
    @State private var sheet: Sheet?
    @State private var choosesExportFolder = false

    private enum Sheet: Identifiable {
        case newPasteboard
        case renameTopic(TopicSummary)
        case mergeTopic(TopicSummary, [TopicSummary])
        case moveSession(SessionSummary, [TopicSummary])

        var id: String {
            switch self {
            case .newPasteboard: "newPasteboard"
            case .renameTopic(let topic): "rename-\(topic.id)"
            case .mergeTopic(let topic, _): "merge-\(topic.id)"
            case .moveSession(let session, _): "move-\(session.id)"
            }
        }
    }

    var body: some View {
        HSplitView {
            HistorySidebarView(
                model: model,
                onRenameTopic: { sheet = .renameTopic($0) },
                onMergeTopic: { topic in
                    if let choices = model.topicChoices(excluding: [topic.id]) {
                        sheet = .mergeTopic(topic, choices)
                    }
                },
                onMoveSession: { session in
                    let current = model.topicID(ofSession: session.id)
                    if let choices = model.topicChoices(excluding: current.map { [$0] } ?? []) {
                        sheet = .moveSession(session, choices)
                    }
                }
            )
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 380)
            VSplitView {
                entries.frame(minHeight: 160)
                HistoryDetailView(
                    model: model, onNewPasteboard: { sheet = .newPasteboard },
                    onExport: { choosesExportFolder = true }
                )
                .frame(minHeight: 220)
            }
        }
        .searchable(
            text: Binding(get: { model.query }, set: { model.setQuery($0) }),
            prompt: "Suchen (in der Auswahl) …"
        )
        .toolbar { toolbar }
        .sheet(item: $sheet) { sheet in sheetContent(sheet) }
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

    // MARK: - Entries

    private var entries: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !model.header.isEmpty {
                Text(model.header)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(5)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .textSelection(.enabled)
            }
            List(
                selection: Binding<Int?>(
                    get: { model.selectedRowID }, set: { model.selectRow($0) })
            ) {
                ForEach(model.rows) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.row.symbolName)
                            .foregroundStyle(.tint)
                            .frame(width: 20)
                            .help(entry.row.typeName)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.row.title).lineLimit(1).truncationMode(.tail)
                            Text(entry.row.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .tag(entry.id)
                    .onAppear {
                        if entry.id == model.rows.last?.id { model.loadMoreEntries() }
                    }
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Picker(
                "Ansicht",
                selection: Binding(get: { model.mode }, set: { model.setMode($0) })
            ) {
                Label("Nach Tag", systemImage: "calendar").tag(HistoryMode.days)
                Label("Nach Themen", systemImage: "tag").tag(HistoryMode.topics)
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            Picker(
                "Filter",
                selection: Binding(get: { model.entityFilter }, set: { model.setEntityFilter($0) })
            ) {
                Text("Alle Entitäten").tag(EntityFilter?.none)
                ForEach(model.entityChoices, id: \.filter) { choice in
                    Text("\(HistoryFormat().entityTitle(choice.filter)) (\(choice.uses))")
                        .tag(EntityFilter?.some(choice.filter))
                }
            }
            Picker(
                "Pasteboard",
                selection: Binding(
                    get: { model.pasteboardFilterID }, set: { model.setPasteboardFilter(id: $0) })
            ) {
                Text("Alle Pasteboards").tag(Int64?.none)
                ForEach(model.pasteboardChoices, id: \.id) {
                    Text("\($0.name) (\($0.entryCount))").tag(Int64?.some($0.id))
                }
            }
        }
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
        case .moveSession(let session, let choices):
            TopicChoiceSheet(
                title: "Session verschieben",
                detail: "Die Session bleibt danach in diesem Thema.",
                confirmTitle: "Verschieben", choices: choices
            ) { model.moveSession(session.id, toTopic: $0) }
        }
    }
}

/// Asks for the name of a new pasteboard and adds the shown entry to it.
private struct NewPasteboardSheet: View {
    let model: HistoryModel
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
