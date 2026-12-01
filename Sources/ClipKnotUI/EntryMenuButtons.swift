import AppKit
import SwiftUI

/// The shared build of the context menu of a list row: the actions of the entry first, each with
/// an icon, then the destructive action last behind a divider. Every area builds its menu from
/// these two, so the menus look and order the same.
struct EntryMenuButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
    }
}

/// The destructive action of a row menu: always the last item, set off by a divider.
struct EntryDeleteMenuButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey = "Löschen …", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Divider()
        Button(title, systemImage: "trash", role: .destructive, action: action)
    }
}

/// An action of one list entry as an icon button at the trailing edge of its row. Borderless,
/// with the title as tooltip and accessibility label. The secondary style is adapted by the
/// system on a selected row, so the symbol stays legible on the selection highlight. Under the
/// pointer the button gets a rounded fill, a stronger symbol and the pointing-hand cursor.
struct EntryRowButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var role: ButtonRole?
    let action: () -> Void

    /// Side of the square that holds the symbol and takes the click and the hover fill.
    static let hitSide: CGFloat = 24

    /// How strongly the fill shows; none while the pointer is elsewhere.
    static func hoverFillOpacity(isHovered: Bool) -> Double { isHovered ? 0.15 : 0 }

    @State private var isHovered = false

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: Self.hitSide, height: Self.hitSide)
                .background(
                    Color.primary.opacity(Self.hoverFillOpacity(isHovered: isHovered)),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { inside in
            guard inside != isHovered else { return }
            isHovered = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onDisappear {
            // The row can go away under the pointer; the cursor must not stay a hand.
            if isHovered {
                isHovered = false
                NSCursor.pop()
            }
        }
        .help(title)
        .accessibilityLabel(title)
    }
}
