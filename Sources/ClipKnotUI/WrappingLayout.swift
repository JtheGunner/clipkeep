import SwiftUI

/// Places its subviews left to right and starts a new line when the next one no longer fits, so a
/// row of buttons follows the width of its area instead of running out of it.
struct WrappingLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    /// The subviews of each line, as ranges of indices, for subviews of these `widths`. A subview
    /// wider than `maxWidth` takes a line of its own.
    static func lines(widths: [CGFloat], spacing: CGFloat, maxWidth: CGFloat) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            if index == start {
                used = width
            } else if used + spacing + width > maxWidth {
                result.append(start..<index)
                start = index
                used = width
            } else {
                used += spacing + width
            }
        }
        if start < widths.count { result.append(start..<widths.count) }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let lines = Self.lines(
            widths: sizes.map(\.width), spacing: spacing, maxWidth: proposal.width ?? .infinity)
        let widest = lines.map { lineWidth(sizes[$0]) }.max() ?? 0
        let heights = lines.map { sizes[$0].map(\.height).max() ?? 0 }
        let height = heights.reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: widest, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let lines = Self.lines(widths: sizes.map(\.width), spacing: spacing, maxWidth: bounds.width)
        var y = bounds.minY
        for line in lines {
            var x = bounds.minX
            for index in line {
                subviews[index].place(
                    at: CGPoint(x: x, y: y), anchor: .topLeading,
                    proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += (sizes[line].map(\.height).max() ?? 0) + lineSpacing
        }
    }

    private func lineWidth(_ sizes: ArraySlice<CGSize>) -> CGFloat {
        sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0))
    }
}
