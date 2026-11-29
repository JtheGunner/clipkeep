import SwiftUI

/// Two parts with a divider the user can drag. The size of the first part along the axis is
/// remembered per area, the second part takes the rest and keeps its minimum size.
struct ResizableSplit<First: View, Second: View>: View {
    let area: String
    let layout: SplitLayout
    @ViewBuilder let first: First
    @ViewBuilder let second: Second

    @State private var dragStartSize: CGFloat?
    @State private var storedSize: CGFloat?

    private var firstSize: CGFloat {
        storedSize.map(layout.clamped)
            ?? layout.restoredSize(area: area, defaults: .standard)
    }

    var body: some View {
        GeometryReader { proxy in
            switch layout.axis {
            case .stacked:
                VStack(spacing: 0) {
                    first.frame(height: layout.shown(firstSize, available: proxy.size.height))
                    divider(available: proxy.size.height)
                    second.frame(maxHeight: .infinity)
                }
            case .sideBySide:
                HStack(spacing: 0) {
                    first.frame(width: layout.shown(firstSize, available: proxy.size.width))
                    divider(available: proxy.size.width)
                    second.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func divider(available: CGFloat) -> some View {
        Divider()
            .overlay {
                ResizeHandle(
                    axis: layout.axis,
                    onDrag: { translation in
                        let start = dragStartSize ?? firstSize
                        dragStartSize = start
                        storedSize = layout.dragged(
                            start: start, translation: translation, available: available)
                    },
                    onEnd: {
                        dragStartSize = nil
                        if let storedSize {
                            UserDefaults.standard.set(
                                Double(storedSize), forKey: layout.defaultsKey(area: area))
                        }
                    })
            }
    }
}

/// The strip over a divider that shows the resize cursor and reports drags. The cursor is pushed
/// once when the pointer enters and popped once when it leaves or the strip goes away, also in
/// the middle of a drag, so the cursor stack stays balanced.
private struct ResizeHandle: View {
    let axis: SplitAxis
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void
    @State private var isHovering = false
    @State private var isDragging = false

    private var cursor: NSCursor {
        axis == .sideBySide ? .resizeLeftRight : .resizeUpDown
    }

    var body: some View {
        Color.clear
            .frame(
                width: axis == .sideBySide ? 9 : nil, height: axis == .stacked ? 9 : nil
            )
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != isHovering else { return }
                // While dragging the pointer may leave the strip; the cursor stays until the end.
                if inside {
                    isHovering = true
                    cursor.push()
                } else if !isDragging {
                    isHovering = false
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged {
                        isDragging = true
                        onDrag(axis == .sideBySide ? $0.translation.width : $0.translation.height)
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEnd()
                    }
            )
            .onDisappear {
                if isHovering {
                    isHovering = false
                    NSCursor.pop()
                }
            }
            .accessibilityHidden(true)
    }
}
