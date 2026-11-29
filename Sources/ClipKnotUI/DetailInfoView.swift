import ClipKnotCore
import SwiftUI

/// The details of an entry as headed sections: side by side when the pane is wide, stacked when
/// it is narrow.
struct DetailInfoView: View {
    let info: DetailInfo
    @State private var width: CGFloat = 0

    private struct Section: Identifiable {
        let title: String
        let symbol: String
        let tint: Color
        let lines: [String]
        var id: String { title }
    }

    private var sections: [Section] {
        [
            Section(
                title: "Kopierverlauf", symbol: "doc.on.doc", tint: .blue,
                lines: info.copyLines + info.recognisedLines),
            Section(title: "Quelle", symbol: "app.badge", tint: .teal, lines: info.sourceLines),
            Section(
                title: "Wichtigkeit", symbol: "star.leadinghalf.filled", tint: .orange,
                lines: info.importanceLines),
        ].filter { !$0.lines.isEmpty }
    }

    var body: some View {
        ScrollView {
            let shown = sections
            let columns = DetailInfoLayout.columnCount(forWidth: width, sectionCount: shown.count)
            Grid(
                alignment: .topLeading, horizontalSpacing: AreaSpacing.section,
                verticalSpacing: AreaSpacing.section
            ) {
                ForEach(rows(of: shown, columns: columns), id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { section in block(section) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(AreaSpacing.inset)
            .background(
                GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size.width, initial: true) {
                        width = proxy.size.width - 2 * AreaSpacing.inset
                    }
                })
        }
    }

    private func rows(of sections: [Section], columns: Int) -> [[Section]] {
        stride(from: 0, to: sections.count, by: columns).map {
            Array(sections[$0..<min($0 + columns, sections.count)])
        }
    }

    private func block(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: AreaSpacing.heading) {
            Label(section.title, systemImage: section.symbol)
                .font(AreaFont.heading)
                .foregroundStyle(section.tint)
            ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(AreaFont.note)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(AreaSpacing.inset)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .areaCard(section.tint.opacity(0.08))
    }
}
