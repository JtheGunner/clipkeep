import SwiftUI

/// The fonts of the main window's areas, by role. Every area takes its text styles from here, so
/// a list row, a hint or a heading looks the same wherever it appears.
enum AreaFont {
    /// A hint, a count, a secondary line under a row title.
    static let detail = Font.caption
    /// A note or message that explains the controls next to it.
    static let note = Font.callout
    /// The title of a block or sheet.
    static let heading = Font.headline
    /// Code, patterns and other text where the exact characters matter.
    static let code = Font.system(.body, design: .monospaced)
    /// A short code label such as a shortcut.
    static let codeLabel = Font.caption.monospaced()
}

/// The shape of the cards and editors in the areas.
enum AreaShape {
    static let cornerRadius: CGFloat = 8
}

/// The gaps between the blocks of an area.
enum AreaSpacing {
    /// The inset of a block from the edge of its pane.
    static let inset: CGFloat = 12
    /// The gap between two blocks stacked or set side by side.
    static let section: CGFloat = 12
    /// The gap between the top of a pane and its first block.
    static let paneTop: CGFloat = 8
    /// The gap between a block's heading and its lines.
    static let heading: CGFloat = 6
}

extension View {
    /// A card on the area background: the text editors, code views and notes of every area.
    func areaCard(_ fill: some ShapeStyle = .background.secondary) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: AreaShape.cornerRadius))
    }
}
