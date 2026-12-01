import SwiftUI

/// Shared measures of a list row, so rows of every type are equally tall and their text starts at
/// the same place: the type icon, colour swatch and image thumbnail all fill one square column.
public enum EntryRowMetrics {
    /// Side of the leading square that holds a type icon, colour swatch or image thumbnail.
    public static let iconSide: CGFloat = AreaTableStyle.roomy.leadingSide
    /// Smallest height of an entry row: as tall as the two-line row of the roomy tables, so the
    /// lists and the tables look alike. A list adds its own padding around it, like a table does.
    public static let rowHeight: CGFloat = AreaTableStyle.roomy.cellMinHeight(hasSubtitle: true)
    /// Smallest height of a row with one line of text, like the rows of the single-line tables.
    public static let singleLineRowHeight: CGFloat = AreaTableStyle.roomy.cellMinHeight(
        hasSubtitle: false)
    /// Gap between the leading square and the text block.
    public static let spacing: CGFloat = 8
}

/// The one row building block of the lists: a leading square and a text block, both centred
/// vertically, in a row of at least `EntryRowMetrics.rowHeight`.
struct EntryRowLayout<Leading: View, Content: View>: View {
    var iconSide: CGFloat = EntryRowMetrics.iconSide
    var minHeight: CGFloat = EntryRowMetrics.rowHeight
    @ViewBuilder let leading: Leading
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .center, spacing: EntryRowMetrics.spacing) {
            leading.frame(width: iconSide, height: iconSide)
            content
        }
        .frame(minHeight: minHeight, alignment: .leading)
    }
}
