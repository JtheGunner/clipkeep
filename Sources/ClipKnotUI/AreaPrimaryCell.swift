import SwiftUI

/// What stands in front of the title of a row of an area table.
enum AreaListLeading: Equatable {
    case none
    /// A symbol of the system symbol set.
    case symbol(String)
    /// A small coloured dot, like the paper colour of a note.
    case dot(Color)
    /// A rounded square with a short text in it, like the language code of a snippet.
    case tile(String)
}

/// What stands in front of the title, drawn in a square of the given side so every row's text
/// starts at the same place.
struct AreaLeadingView: View {
    let leading: AreaListLeading
    let side: CGFloat

    /// Side of the colour dot of a note; it sits centred in the leading square.
    static let dotSize: CGFloat = 12

    var body: some View {
        switch leading {
        case .none:
            Color.clear.frame(width: 0, height: 0)
        case .symbol(let name):
            Image(systemName: name)
                .foregroundStyle(.secondary)
                .frame(width: side, height: side)
        case .dot(let color):
            Circle()
                .fill(color)
                .overlay(Circle().stroke(AreaColor.separator.color))
                .frame(width: Self.dotSize, height: Self.dotSize)
                .frame(width: side, height: side)
        case .tile(let text):
            Text(text)
                .font(AreaFont.codeLabel)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: side, height: side)
                .background(
                    Color.secondary.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: AreaShape.cornerRadius - 1))
        }
    }
}

/// The layout of the first column of an area table: something in front of the title (drawn by the
/// caller), the title and, when there is one, a secondary line under it. The row is as tall as the
/// style says for that case; a long title or subtitle is cut to one line and never changes the
/// height. The text has a tooltip with `fullText` (the title without one), see `AreaTooltip`.
/// `AreaPrimaryCell` uses it with the standard leading views; a table whose first column leads
/// with something else, such as a thumbnail, uses it directly.
struct AreaPrimaryLayout<Leading: View>: View {
    let hasLeading: Bool
    let title: String
    var subtitle: String?
    var titleStyle: AreaTextCell.Style = .primary
    /// What the title is cut from, such as the stored text of an entry.
    var fullText: String?
    /// True when the secondary line may be cut, such as a topic or the marks of an entry.
    var tooltipIncludesSubtitle = false
    @ViewBuilder let leading: Leading
    @Environment(\.areaTableStyle) private var style

    /// Whether a subtitle gets its own line: not for nothing and not for blank text.
    static func hasSubtitle(_ subtitle: String?) -> Bool {
        guard let subtitle else { return false }
        return !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var tooltip: String {
        AreaTooltip.primary(
            title: title, fullText: fullText, subline: tooltipIncludesSubtitle ? subtitle : nil)
    }

    var body: some View {
        let hasSubtitle = Self.hasSubtitle(subtitle)
        HStack(spacing: style.cellSpacing - 4) {
            if hasLeading { leading }
            VStack(alignment: .leading, spacing: 2) {
                AreaTextCell(text: title, style: titleStyle)
                if hasSubtitle, let subtitle {
                    Text(subtitle)
                        .font(AreaFont.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            // On the text only: a leading view keeps its own tooltip.
            .help(tooltip)
        }
        .frame(minHeight: style.cellMinHeight(hasSubtitle: hasSubtitle), alignment: .leading)
    }
}

/// The first column of an area table with a standard leading symbol, tile or dot.
struct AreaPrimaryCell: View {
    var leading: AreaListLeading = .none
    let title: String
    var subtitle: String?
    var titleStyle: AreaTextCell.Style = .primary
    var fullText: String?
    var tooltipIncludesSubtitle = false
    @Environment(\.areaTableStyle) private var style

    /// Whether a subtitle gets its own line: not for nothing and not for blank text.
    static func hasSubtitle(_ subtitle: String?) -> Bool {
        AreaPrimaryLayout<EmptyView>.hasSubtitle(subtitle)
    }

    var body: some View {
        AreaPrimaryLayout(
            hasLeading: leading != .none, title: title, subtitle: subtitle, titleStyle: titleStyle,
            fullText: fullText, tooltipIncludesSubtitle: tooltipIncludesSubtitle
        ) {
            AreaLeadingView(leading: leading, side: style.leadingSide)
        }
    }
}
