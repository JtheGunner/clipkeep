import SwiftUI

/// The sidebar icon of an area: a white symbol on a rounded, coloured square, like the icon tiles
/// of the system settings.
struct AreaIconTile: View {
    static let side: CGFloat = 22
    static let cornerRadius: CGFloat = 5.5

    let area: AppArea

    var body: some View {
        Image(systemName: area.symbolName)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: Self.side, height: Self.side)
            .background(
                area.tileColor.color.gradient,
                in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
            )
            // The title next to the tile is what VoiceOver reads.
            .accessibilityHidden(true)
    }
}

extension AreaTileColor {
    /// Adaptive system colours keep the white symbol readable in light and dark appearance.
    var color: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .green: .green
        case .orange: .orange
        case .pink: .pink
        case .gray: .gray
        }
    }
}
