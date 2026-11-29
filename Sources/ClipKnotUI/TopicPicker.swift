import AppKit
import SwiftUI

/// A topic selection that opens right below its button, with a list height that fits the
/// window, scrolling and, for many topics, a search field. Reusable for any topic filter.
///
/// The list lives in an `NSPopover` shown relative to the button's bounds on the lower edge,
/// so it is anchored under the button. Its height is derived from the room left in the window.
struct TopicPicker: View {
    let options: [TopicOption]
    @Binding var selection: String?
    var allLabel = "Alle Themen"

    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(selection ?? allLabel).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
        }
        .background(
            PopoverAnchor(isPresented: $isOpen, options: options) { maxListHeight, close in
                TopicPickerContent(
                    options: options, selection: selection, allLabel: allLabel,
                    maxListHeight: maxListHeight,
                    onChoose: { topic in
                        selection = topic
                        close()
                    },
                    onClose: close)
            })
    }
}

/// Shows `content` in an `NSPopover` below the view it is the background of.
private struct PopoverAnchor<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let options: [TopicOption]
    /// Receives the list height that fits the window and a closure that closes the popover.
    let content: (CGFloat, @escaping () -> Void) -> Content

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.isPresented = $isPresented
        if isPresented, !coordinator.isShown {
            coordinator.show(from: view, options: options) { height, close in
                AnyView(content(height, close))
            }
        } else if !isPresented, coordinator.isShown {
            coordinator.close()
        } else if isPresented {
            coordinator.refresh { height, close in AnyView(content(height, close)) }
        }
    }

    @MainActor final class Coordinator: NSObject, NSPopoverDelegate {
        var isPresented: Binding<Bool>?
        private var popover: NSPopover?
        private var host: NSHostingController<AnyView>?
        private var height: CGFloat = TopicPickerModel.listHeightCap

        var isShown: Bool { popover?.isShown == true }

        func show(
            from view: NSView, options: [TopicOption],
            content: @escaping (CGFloat, @escaping () -> Void) -> AnyView
        ) {
            guard let window = view.window else { return }
            let anchorInWindow = view.convert(view.bounds, to: nil)
            // Window coordinates grow upwards: the room below the button is its minY.
            height = TopicPickerModel.maxListHeight(
                anchorBottom: window.frame.height - anchorInWindow.minY,
                windowHeight: window.frame.height,
                showsSearch: options.count >= TopicPickerModel.searchThreshold)
            let host = NSHostingController(
                rootView: content(height) { [weak self] in self?.close() })
            let popover = NSPopover()
            popover.behavior = .transient
            popover.delegate = self
            popover.contentViewController = host
            self.host = host
            self.popover = popover
            popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        }

        /// Pushes changed topics into the open popover without moving or resizing it.
        func refresh(content: @escaping (CGFloat, @escaping () -> Void) -> AnyView) {
            host?.rootView = content(height) { [weak self] in self?.close() }
        }

        func close() {
            popover?.close()
        }

        func popoverDidClose(_ notification: Notification) {
            popover = nil
            host = nil
            isPresented?.wrappedValue = false
        }
    }
}

private struct TopicPickerContent: View {
    let options: [TopicOption]
    let selection: String?
    let allLabel: String
    let maxListHeight: CGFloat
    let onChoose: (String?) -> Void
    let onClose: () -> Void

    @State private var model: TopicPickerModel
    @FocusState private var focus: Field?

    private enum Field { case search, list }

    init(
        options: [TopicOption], selection: String?, allLabel: String, maxListHeight: CGFloat,
        onChoose: @escaping (String?) -> Void, onClose: @escaping () -> Void
    ) {
        self.options = options
        self.selection = selection
        self.allLabel = allLabel
        self.maxListHeight = maxListHeight
        self.onChoose = onChoose
        self.onClose = onClose
        var model = TopicPickerModel(options: options)
        model.reset(selection: selection)
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 8) {
            if model.offersSearch {
                TextField("Themen durchsuchen", text: $model.searchText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .search)
                    .onChange(of: model.searchText) { model.searchTextChanged() }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        row(title: allLabel, topic: nil, index: 0)
                        ForEach(Array(model.visibleOptions.enumerated()), id: \.element.name) {
                            row(title: "\($1.name) (\($1.count))", topic: $1.name, index: $0 + 1)
                        }
                        if model.visibleOptions.isEmpty {
                            Text("Kein Thema gefunden").foregroundStyle(.secondary).padding(6)
                        }
                    }
                }
                .frame(maxHeight: maxListHeight)
                .fixedSize(horizontal: false, vertical: true)
                .focusable(!model.offersSearch)
                .focused($focus, equals: .list)
                .focusEffectDisabled()
                .onChange(of: model.highlightedRow) { proxy.scrollTo(model.highlightedRow) }
            }
        }
        .padding(10)
        .frame(width: 260)
        .onKeyPress(.downArrow) { handle { model.moveHighlight(by: 1) } }
        .onKeyPress(.upArrow) { handle { model.moveHighlight(by: -1) } }
        .onKeyPress(.return) { handle { onChoose(model.highlightedTopic) } }
        .onKeyPress(.escape) { handle { onClose() } }
        .onChange(of: options) { model.replaceOptions(options) }
        .task { focus = model.offersSearch ? .search : .list }
    }

    private func row(title: String, topic: String?, index: Int) -> some View {
        Button {
            onChoose(topic)
        } label: {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
                if topic == selection { Image(systemName: "checkmark") }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .background(
                index == model.highlightedRow ? Color.accentColor.opacity(0.2) : .clear,
                in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .id(index)
    }

    private func handle(_ action: () -> Void) -> KeyPress.Result {
        action()
        return .handled
    }
}
