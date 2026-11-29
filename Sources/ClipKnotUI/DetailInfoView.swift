import ClipKnotCore
import SwiftUI

/// The details of an entry as headed sections: side by side when the pane is wide, stacked when
/// it is narrow.
///
/// The column count comes from `SectionColumns`, a `Layout` that reads the width it is offered, so
/// no width is measured into view state and a resize needs no second layout pass.
struct DetailInfoView: View {
    let info: DetailInfo

    var body: some View {
        ScrollView {
            SectionColumns {
                ForEach(info.sections, id: \.section) { entry in
                    block(entry.section, lines: entry.lines)
                }
            }
            .padding(AreaSpacing.inset)
        }
    }

    private func appearance(of section: DetailSection) -> (
        title: String, symbol: String, tint: Color
    ) {
        switch section {
        case .history: ("Kopierverlauf", "doc.on.doc", .blue)
        case .source: ("Quelle", "app.badge", .teal)
        case .importance: ("Wichtigkeit", "star.leadinghalf.filled", .orange)
        }
    }

    private func block(_ section: DetailSection, lines: [String]) -> some View {
        let look = appearance(of: section)
        return VStack(alignment: .leading, spacing: AreaSpacing.heading) {
            Label(look.title, systemImage: look.symbol)
                .font(AreaFont.heading)
                .foregroundStyle(look.tint)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(AreaFont.note)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(AreaSpacing.inset)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .areaCard(look.tint.opacity(0.08))
    }
}

/// Lays its subviews out in equal-width columns, as many as `DetailInfoLayout` fits into the
/// offered width, wrapping to further rows. Every row is as tall as its tallest subview.
private struct SectionColumns: Layout {
    private struct Arrangement {
        let columnWidth: CGFloat
        let columns: Int
        let rowHeights: [CGFloat]
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> Arrangement {
        let spacing = AreaSpacing.section
        let columns = DetailInfoLayout.columnCount(
            forWidth: width, sectionCount: subviews.count, spacing: spacing)
        let columnWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let rowHeights = stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
                .max() ?? 0
        }
        return Arrangement(columnWidth: columnWidth, columns: columns, rowHeights: rowHeights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? DetailInfoLayout.minimumColumnWidth
        let rows = arrangement(width: width, subviews: subviews).rowHeights
        let gaps = AreaSpacing.section * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: rows.reduce(0, +) + gaps)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let layout = arrangement(width: bounds.width, subviews: subviews)
        var originY = bounds.minY
        for (row, height) in layout.rowHeights.enumerated() {
            for column in 0..<layout.columns {
                let index = row * layout.columns + column
                guard index < subviews.count else { break }
                subviews[index].place(
                    at: CGPoint(
                        x: bounds.minX
                            + CGFloat(column) * (layout.columnWidth + AreaSpacing.section),
                        y: originY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: layout.columnWidth, height: height))
            }
            originY += height + AreaSpacing.section
        }
    }
}
