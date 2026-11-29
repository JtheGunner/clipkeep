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

    private var defaultsKey: String { "areaColumns.\(area).listWidth" }

    private var listWidth: CGFloat {
        let stored = storedWidth ?? UserDefaults.standard.double(forKey: defaultsKey)
        return Self.clamped(stored > 0 ? stored : Self.defaultWidth)
    }

    /// Keeps a width inside the allowed range, also when a stored value is damaged.
    static func clamped(_ width: CGFloat) -> CGFloat {
        guard width.isFinite else { return defaultWidth }
        return min(max(width, widthRange.lowerBound), widthRange.upperBound)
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
                        .frame(minWidth: Self.minimumDetailWidth, maxWidth: .infinity)
                }
            }
        }
    }

    private func divider(available: CGFloat) -> some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = dragStartWidth ?? listWidth
                                dragStartWidth = start
                                let widest = max(
                                    Self.widthRange.lowerBound,
                                    min(
                                        Self.widthRange.upperBound,
                                        available - Self.minimumDetailWidth))
                                storedWidth = min(
                                    max(
                                        start + value.translation.width, Self.widthRange.lowerBound),
                                    widest)
                            }
                            .onEnded { _ in
                                dragStartWidth = nil
                                if let storedWidth {
                                    UserDefaults.standard.set(
                                        Double(storedWidth), forKey: defaultsKey)
                                }
                            }
                    )
                    .accessibilityHidden(true)
            }
    }
}

/// A search field for the toolbar whose width never changes: the system search field grows when
/// it gets the focus and pushes the other toolbar items aside.
struct ToolbarSearchField: View {
    @Binding var text: String
    let prompt: String
    var width: CGFloat = 240
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .accessibilityLabel(prompt)
            if !text.isEmpty {
                Button("Suche löschen", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(width: width)
        .background(.quaternary.opacity(0.5), in: Capsule())
        .background {
            // ⌘F reaches the field like it does for the system search field.
            Button("Suchen") { isFocused = true }
                .keyboardShortcut("f")
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}
