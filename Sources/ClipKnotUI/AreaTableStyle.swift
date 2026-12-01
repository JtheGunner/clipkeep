import SwiftUI

/// The metrics of an area table. A view picks a preset and keeps to its columns; the row height,
/// the spacing and the selection come from the style, so every list looks alike.
///
/// - `roomy`: the default for the lists of the areas: a relaxed row, taller still when the first
///   column carries a secondary line.
/// - `compact`: a single dense line, for tables that show many rows at a glance.
struct AreaTableStyle: Equatable {
    /// The height of a row whose first column has one line.
    var rowHeight: CGFloat
    /// The height of a row whose first column has a secondary line under the title.
    var rowHeightWithSubtitle: CGFloat
    /// The gap between the leading symbol and the text, and between two lines of the first column.
    var cellSpacing: CGFloat
    /// The side of the square that holds the leading symbol, tile or dot.
    var leadingSide: CGFloat
    var alternatesRowBackgrounds: Bool

    static let roomy = AreaTableStyle(
        rowHeight: 38, rowHeightWithSubtitle: 52, cellSpacing: 12, leadingSide: 32,
        alternatesRowBackgrounds: false)

    static let compact = AreaTableStyle(
        rowHeight: 28, rowHeightWithSubtitle: 40, cellSpacing: 8, leadingSide: 20,
        alternatesRowBackgrounds: false)

    /// What a `Table` adds above and below the content of a row, measured in the sandbox: the
    /// height of a row is its content plus this, so the cell asks for the rest.
    static let tablePadding: CGFloat = 8

    /// The minimum height the first cell asks for, so the whole row ends up as tall as the style says.
    func cellMinHeight(hasSubtitle: Bool) -> CGFloat {
        rowHeight(hasSubtitle: hasSubtitle) - Self.tablePadding
    }

    /// The shortest a table gets, so a few rows stay visible above a detail; never taller than
    /// the smallest list the area split allows.
    static let minTableHeight: CGFloat = 140

    func rowHeight(hasSubtitle: Bool) -> CGFloat {
        hasSubtitle ? rowHeightWithSubtitle : rowHeight
    }
}

private struct AreaTableStyleKey: EnvironmentKey {
    static let defaultValue = AreaTableStyle.roomy
}

extension EnvironmentValues {
    /// The style of the area table the view is in; `AreaTable` sets it, `AreaPrimaryCell` reads it.
    var areaTableStyle: AreaTableStyle {
        get { self[AreaTableStyleKey.self] }
        set { self[AreaTableStyleKey.self] = newValue }
    }
}
