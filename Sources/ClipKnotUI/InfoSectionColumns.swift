import SwiftUI

/// How the detail sections are arranged for the width the pane has.
enum DetailInfoLayout {
    /// The narrowest a section may get before the sections are stacked instead of set side by side.
    static let minimumColumnWidth: CGFloat = 220

    /// The number of columns that fit `sectionCount` sections into `width`, at least one.
    static func columnCount(
        forWidth width: CGFloat, sectionCount: Int, spacing: CGFloat = AreaSpacing.section
    ) -> Int {
        // An unbounded width (a scroll view measuring its content) or NaN cannot be turned into a
        // column count; `Int(_:)` traps on it.
        guard sectionCount > 1, width.isFinite, width > 0 else { return 1 }
        let fitting = Int((width + spacing) / (minimumColumnWidth + spacing))
        return min(max(fitting, 1), sectionCount)
    }

    /// The width to lay out for when a parent proposes `proposed`: the proposal itself if it is a
    /// usable finite width, otherwise the narrowest column width. A parent proposes no width, an
    /// infinite one or an invalid one while it only measures the content.
    static func usableWidth(proposed: CGFloat?) -> CGFloat {
        guard let proposed, proposed.isFinite, proposed >= 0 else { return minimumColumnWidth }
        return proposed
    }
}

/// Lays its subviews out in equal-width columns, as many as `DetailInfoLayout` fits into the
/// offered width, wrapping to further rows. Every row is as tall as its tallest subview.
struct SectionColumns: Layout {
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
        let width = DetailInfoLayout.usableWidth(proposed: proposal.width)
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
