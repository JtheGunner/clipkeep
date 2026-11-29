import ClipKnotCore
import SwiftUI

/// The sidebar of the clipboard history area: "Alle Einträge", then the days or topics with their sessions.
struct ClipboardSidebarView: View {
    @Bindable var model: ClipboardModel
    let onRenameTopic: (TopicSummary) -> Void
    let onMergeTopic: (TopicSummary) -> Void
    let onMoveSession: (SessionSummary) -> Void

    var body: some View {
        let rows = model.sidebarRows
        let format = ClipboardFormat()
        List(
            selection: Binding<SidebarItem?>(
                get: { model.selectedItem },
                set: { item in if let item { model.select(item) } })
        ) {
            ForEach(rows) { row in
                rowView(row, format: format)
                    .tag(row.id)
                    .onAppear {
                        if row.id == rows.last?.id, model.canLoadMoreSessions {
                            model.loadMoreSessions()
                        }
                    }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private func rowView(_ row: SidebarRow, format: ClipboardFormat) -> some View {
        switch row {
        case .all:
            Label("Alle Einträge", systemImage: "tray.full")
                .font(AreaFont.heading)
                .padding(.leading, 18)
        case .day(let section, let isExpanded):
            HStack(spacing: 4) {
                chevron(isExpanded) { model.toggleDay(section.day) }
                Label(format.dayTitle(section.day), systemImage: "calendar")
                    .font(AreaFont.heading)
            }
        case .topic(let topic, let isExpanded):
            HStack(spacing: 4) {
                chevron(isExpanded) { model.toggleTopic(topic.id) }
                Label {
                    twoLines(topic.label, format.topicSubtitle(topic), semibold: true)
                } icon: {
                    Image(systemName: "tag")
                }
            }
            .contextMenu {
                Button("Thema umbenennen …") { onRenameTopic(topic) }
                Button("Mit anderem Thema zusammenführen …") { onMergeTopic(topic) }
            }
        case .session(let session):
            Label {
                twoLines(format.sessionTitle(session), format.sessionSubtitle(session))
            } icon: {
                Image(systemName: "text.bubble")
            }
            .padding(.leading, 18)
            .contextMenu {
                Button("In anderes Thema verschieben …") { onMoveSession(session) }
                Button("Eigenes Thema daraus machen") { model.splitSession(session.id) }
            }
        }
    }

    private func chevron(_ isExpanded: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 14, height: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? "Zuklappen" : "Aufklappen")
    }

    private func twoLines(_ title: String, _ subtitle: String, semibold: Bool = false)
        -> some View
    {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .fontWeight(semibold ? .semibold : .regular)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(subtitle)
                .font(AreaFont.detail)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}
