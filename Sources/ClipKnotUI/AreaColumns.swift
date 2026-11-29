import SwiftUI

/// The two columns of an area, a list and its detail, with a divider the user can drag. The width
/// of the list is remembered per area; the detail takes the rest. An area without entries shows
/// one empty state over the full width instead of two columns that both say there is nothing.
struct AreaColumns<Empty: View, ListColumn: View, Detail: View>: View {
    let area: String
    let isEmpty: Bool
    @ViewBuilder let empty: Empty
    @ViewBuilder let list: ListColumn
    @ViewBuilder let detail: Detail

    static var widthRange: ClosedRange<CGFloat> { 200...520 }
    static var defaultWidth: CGFloat { 260 }
    static var minimumDetailWidth: CGFloat { 320 }

    @State private var dragStartWidth: CGFloat?
    @State private var storedWidth: CGFloat?

    init(
        area: String, isEmpty: Bool,
        @ViewBuilder empty: () -> Empty, @ViewBuilder list: () -> ListColumn,
        @ViewBuilder detail: () -> Detail
    ) {
        self.area = area
        self.isEmpty = isEmpty
        self.empty = empty()
        self.list = list()
        self.detail = detail()
    }

    static func defaultsKey(area: String) -> String { "areaColumns.\(area).listWidth" }

    private var defaultsKey: String { Self.defaultsKey(area: area) }

    private var listWidth: CGFloat {
        storedWidth.map(Self.clamped)
            ?? Self.restoredWidth(area: area, defaults: .standard)
    }

    /// The list width remembered for an area, or the default when none is stored yet.
    static func restoredWidth(area: String, defaults: UserDefaults) -> CGFloat {
        let stored = CGFloat(defaults.double(forKey: defaultsKey(area: area)))
        return clamped(stored > 0 ? stored : defaultWidth)
    }

    /// The width below which the columns cannot both keep their minimum. Narrower, the list keeps
    /// its minimum and the detail takes what is left, so nothing overflows.
    static var minimumTotalWidth: CGFloat { widthRange.lowerBound + minimumDetailWidth }

    /// The width the detail gets next to a list of `listWidth` in `available` points.
    static func detailWidth(available: CGFloat, listWidth: CGFloat) -> CGFloat {
        max(0, available - min(listWidth, widestList(available: available)))
    }

    /// Keeps a width inside the allowed range, also when a stored value is damaged.
    static func clamped(_ width: CGFloat) -> CGFloat {
        guard width.isFinite else { return defaultWidth }
        return min(max(width, widthRange.lowerBound), widthRange.upperBound)
    }

    /// The widest the list may get when `available` points are shared with the detail; never
    /// below the narrowest list.
    static func widestList(available: CGFloat) -> CGFloat {
        max(widthRange.lowerBound, min(widthRange.upperBound, available - minimumDetailWidth))
    }

    /// The list width while dragging: the width at the start of the drag moved by the drag
    /// distance, kept inside the range the window leaves room for.
    static func draggedWidth(start: CGFloat, translation: CGFloat, available: CGFloat) -> CGFloat {
        min(max(start + translation, widthRange.lowerBound), widestList(available: available))
    }

    var body: some View {
        if isEmpty {
            empty
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    list
                        .frame(
                            width: min(
                                listWidth,
                                max(
                                    Self.widthRange.lowerBound,
                                    proxy.size.width - Self.minimumDetailWidth)))
                    divider(available: proxy.size.width)
                    detail
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func divider(available: CGFloat) -> some View {
        Divider()
            .overlay {
                ResizeHandle(
                    onDrag: { translation in
                        let start = dragStartWidth ?? listWidth
                        dragStartWidth = start
                        storedWidth = Self.draggedWidth(
                            start: start, translation: translation, available: available)
                    },
                    onEnd: {
                        dragStartWidth = nil
                        if let storedWidth {
                            UserDefaults.standard.set(Double(storedWidth), forKey: defaultsKey)
                        }
                    })
            }
    }
}

extension AreaColumns where Empty == EmptyView {
    /// An area that always has entries to show and so needs no empty state.
    init(
        area: String, @ViewBuilder list: () -> ListColumn, @ViewBuilder detail: () -> Detail
    ) {
        self.init(area: area, isEmpty: false, empty: { EmptyView() }, list: list, detail: detail)
    }
}

/// The strip over a divider that shows the resize cursor and reports drags. The cursor is pushed
/// once when the pointer enters and popped once when it leaves or the strip goes away, also in
/// the middle of a drag, so the cursor stack stays balanced.
private struct ResizeHandle: View {
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void
    @State private var isHovering = false
    @State private var isDragging = false

    var body: some View {
        Color.clear
            .frame(width: 9)
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != isHovering else { return }
                // While dragging the pointer may leave the strip; the cursor stays until the end.
                if inside {
                    isHovering = true
                    NSCursor.resizeLeftRight.push()
                } else if !isDragging {
                    isHovering = false
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged {
                        isDragging = true
                        onDrag($0.translation.width)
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
