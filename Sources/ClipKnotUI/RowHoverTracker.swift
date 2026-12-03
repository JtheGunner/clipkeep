import CoreGraphics
import Foundation

/// Remembers which table row the mouse pointer is over, so at most one row is highlighted.
///
/// The hover is purely visual: it never touches the keyboard selection.
public struct RowHoverTracker: Equatable, Sendable {
    /// The row under the pointer, or nil when the pointer is over no row or outside the list.
    public private(set) var hoveredRow: Int?

    public init() {}

    /// Moves the hover to `row` (a negative index means no row). Returns the rows whose
    /// appearance changed, so the caller redraws only those. A row in `excluding` is no entry,
    /// such as a day header, and counts as no row.
    @discardableResult
    public mutating func hover(row: Int, excluding: IndexSet = []) -> [Int] {
        let next = row >= 0 && !excluding.contains(row) ? row : nil
        guard next != hoveredRow else { return [] }
        let changed = [hoveredRow, next].compactMap { $0 }
        hoveredRow = next
        return changed
    }

    /// Clears the hover. Returns the row that lost it.
    @discardableResult
    public mutating func clear() -> [Int] {
        hover(row: -1)
    }

    /// The corner radius of the fill, the same in the palette and in the lists of the main window.
    public static let cornerRadius: CGFloat = 8

    /// How far the fill is drawn in from the sides of a row: as far as the system draws the
    /// selection of an inset table, so hover and selection are equally wide.
    public static let fillInset: CGFloat = 10

    /// The area of the hover and of the palette's selection within a row.
    public static func fillRect(in row: CGRect) -> CGRect {
        row.insetBy(dx: fillInset, dy: 0)
    }

    /// The fill opacity of the selected palette row, clearly stronger than the hover.
    public static let selectionOpacity: Double = 0.2

    /// The fill opacity of a row: only the hovered row that is not selected gets one, because
    /// the selection already has its own, stronger fill.
    public static func fillOpacity(isHovered: Bool, isSelected: Bool) -> Double {
        isHovered && !isSelected ? 0.08 : 0
    }
}
