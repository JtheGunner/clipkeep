import SwiftUI

/// How the list and the detail of an area sit next to each other.
enum AreaSplitAxis {
    /// The list on the left, the detail on the right; the divider is vertical.
    case horizontal
    /// The list on top, the detail below; the divider is horizontal.
    case vertical

    /// The sizes the list may take along the axis.
    var range: ClosedRange<CGFloat> {
        switch self {
        case .horizontal: 200...520
        case .vertical: 140...600
        }
    }

    var defaultSize: CGFloat { 260 }

    /// The size the detail keeps along the axis.
    var minimumDetailSize: CGFloat {
        switch self {
        case .horizontal: 320
        case .vertical: 200
        }
    }

    /// The defaults key suffix; the axes never share a stored value, so an old width is not read
    /// as a height.
    var defaultsKeySuffix: String {
        switch self {
        case .horizontal: "listWidth"
        case .vertical: "listHeight"
        }
    }
}

/// The two parts of an area, a list and its detail, with a divider the user can drag. The size of
/// the list along the axis is remembered per area; the detail takes the rest. An area without
/// entries shows one empty state over the full area instead of two parts that both say there is
/// nothing.
struct AreaColumns<Empty: View, ListColumn: View, Detail: View>: View {
    let area: String
    let axis: AreaSplitAxis
    let isEmpty: Bool
    @ViewBuilder let empty: Empty
    @ViewBuilder let list: ListColumn
    @ViewBuilder let detail: Detail

    static var widthRange: ClosedRange<CGFloat> { AreaSplitAxis.horizontal.range }
    static var defaultWidth: CGFloat { AreaSplitAxis.horizontal.defaultSize }
    static var minimumDetailWidth: CGFloat { AreaSplitAxis.horizontal.minimumDetailSize }

    @State private var dragStartSize: CGFloat?
    @State private var storedSize: CGFloat?

    init(
        area: String, axis: AreaSplitAxis = .horizontal, isEmpty: Bool,
        @ViewBuilder empty: () -> Empty, @ViewBuilder list: () -> ListColumn,
        @ViewBuilder detail: () -> Detail
    ) {
        self.area = area
        self.axis = axis
        self.isEmpty = isEmpty
        self.empty = empty()
        self.list = list()
        self.detail = detail()
    }

    static func defaultsKey(area: String, axis: AreaSplitAxis = .horizontal) -> String {
        "areaColumns.\(area).\(axis.defaultsKeySuffix)"
    }

    private var defaultsKey: String { Self.defaultsKey(area: area, axis: axis) }

    private var listSize: CGFloat {
        storedSize.map { Self.clamped($0, axis: axis) }
            ?? Self.restoredWidth(area: area, axis: axis, defaults: .standard)
    }

    /// The list size remembered for an area, or the default when none is stored yet. For the
    /// horizontal axis this is the width, for the vertical axis the height.
    static func restoredWidth(
        area: String, axis: AreaSplitAxis = .horizontal, defaults: UserDefaults
    ) -> CGFloat {
        let stored = CGFloat(defaults.double(forKey: defaultsKey(area: area, axis: axis)))
        return clamped(stored > 0 ? stored : axis.defaultSize, axis: axis)
    }

    /// The width below which the columns cannot both keep their minimum. Narrower, the list keeps
    /// its minimum and the detail takes what is left, so nothing overflows.
    static var minimumTotalWidth: CGFloat { widthRange.lowerBound + minimumDetailWidth }

    /// The width the detail gets next to a list of `listWidth` in `available` points.
    static func detailWidth(
        available: CGFloat, listWidth: CGFloat, axis: AreaSplitAxis = .horizontal
    ) -> CGFloat {
        max(0, available - min(listWidth, widestList(available: available, axis: axis)))
    }

    /// Keeps a size inside the allowed range, also when a stored value is damaged.
    static func clamped(_ size: CGFloat, axis: AreaSplitAxis = .horizontal) -> CGFloat {
        guard size.isFinite else { return axis.defaultSize }
        return min(max(size, axis.range.lowerBound), axis.range.upperBound)
    }

    /// The largest the list may get when `available` points are shared with the detail; never
    /// below the smallest list.
    static func widestList(available: CGFloat, axis: AreaSplitAxis = .horizontal) -> CGFloat {
        max(
            axis.range.lowerBound,
            min(axis.range.upperBound, available - axis.minimumDetailSize))
    }

    /// The list size while dragging: the size at the start of the drag moved by the drag
    /// distance, kept inside the range the window leaves room for.
    static func draggedWidth(
        start: CGFloat, translation: CGFloat, available: CGFloat,
        axis: AreaSplitAxis = .horizontal
    ) -> CGFloat {
        min(
            max(start + translation, axis.range.lowerBound),
            widestList(available: available, axis: axis))
    }

    var body: some View {
        if isEmpty {
            empty
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { proxy in
                switch axis {
                case .horizontal:
                    HStack(spacing: 0) {
                        list.frame(width: shownListSize(available: proxy.size.width))
                        divider(available: proxy.size.width)
                        detail.frame(maxWidth: .infinity)
                    }
                case .vertical:
                    VStack(spacing: 0) {
                        list.frame(height: shownListSize(available: proxy.size.height))
                        divider(available: proxy.size.height)
                        detail.frame(maxHeight: .infinity)
                    }
                }
            }
        }
    }

    /// The list size within what the window leaves room for next to the detail's minimum.
    private func shownListSize(available: CGFloat) -> CGFloat {
        min(listSize, Self.widestList(available: available, axis: axis))
    }

    private func divider(available: CGFloat) -> some View {
        Divider()
            .overlay {
                ResizeHandle(
                    axis: axis,
                    onDrag: { translation in
                        let start = dragStartSize ?? listSize
                        dragStartSize = start
                        storedSize = Self.draggedWidth(
                            start: start, translation: translation, available: available,
                            axis: axis)
                    },
                    onEnd: {
                        dragStartSize = nil
                        if let storedSize {
                            UserDefaults.standard.set(Double(storedSize), forKey: defaultsKey)
                        }
                    })
            }
    }
}

extension AreaColumns where Empty == EmptyView {
    /// An area that always has entries to show and so needs no empty state.
    init(
        area: String, axis: AreaSplitAxis = .horizontal, @ViewBuilder list: () -> ListColumn,
        @ViewBuilder detail: () -> Detail
    ) {
        self.init(
            area: area, axis: axis, isEmpty: false, empty: { EmptyView() }, list: list,
            detail: detail)
    }
}

/// The strip over a divider that shows the resize cursor and reports drags. The cursor is pushed
/// once when the pointer enters and popped once when it leaves or the strip goes away, also in
/// the middle of a drag, so the cursor stack stays balanced.
private struct ResizeHandle: View {
    let axis: AreaSplitAxis
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void
    @State private var isHovering = false
    @State private var isDragging = false

    private var cursor: NSCursor {
        axis == .horizontal ? .resizeLeftRight : .resizeUpDown
    }

    var body: some View {
        Color.clear
            .frame(
                width: axis == .horizontal ? 9 : nil, height: axis == .vertical ? 9 : nil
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
                        onDrag(axis == .horizontal ? $0.translation.width : $0.translation.height)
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

/// A search field for the toolbar whose width never changes: the system search field grows when
/// it gets the focus and pushes the other toolbar items aside.
struct ToolbarSearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        InputField(
            text: $text, prompt: prompt, systemImage: "magnifyingglass",
            showsClearButton: true, clearTitle: "Suche löschen", focus: $isFocused
        )
        .frame(minWidth: 120, idealWidth: 200, maxWidth: 200)
        .background {
            // ⌘F reaches the field like it does for the system search field.
            Button("Suchen") { isFocused = true }
                .keyboardShortcut("f")
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}
