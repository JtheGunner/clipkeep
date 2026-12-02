import AppKit
import SwiftUI

/// Highlights the row of the table under the mouse pointer.
///
/// SwiftUI's `Table` has no hover state per row, so this finds the `NSTableView` behind the table
/// and lays one soft, mouse-transparent fill over the hovered row. The fill never touches the
/// selection, clicks, the context menu or the buttons inside a row. It follows the row that is
/// really under the pointer, also after the list scrolled, was searched or sorted.
private struct AreaTableHover: NSViewRepresentable {
    /// The rows that are no entries, such as day headers; they get no hover.
    let excludedRows: IndexSet

    func makeNSView(context: Context) -> NSView { HoverProbe() }

    func updateNSView(_ view: NSView, context: Context) {
        guard let probe = view as? HoverProbe else { return }
        probe.excludedRows = excludedRows
        probe.rowsChanged()
    }
}

extension View {
    /// Highlights the table row under the mouse pointer; see `AreaTableHover`.
    func tableRowHover(excluding excludedRows: IndexSet = []) -> some View {
        background(AreaTableHover(excludedRows: excludedRows).frame(width: 0, height: 0))
    }
}

/// A zero-size view that sits behind the table, finds its `NSTableView` and drives the highlight.
@MainActor
private final class HoverProbe: NSView {
    var excludedRows: IndexSet = []
    private var table: NSTableView?
    private let fill = HoverFillView()
    private var tracker = RowHoverTracker()
    private var observers: [NSObjectProtocol] = []
    private var trackingArea: NSTrackingArea?
    private var attachScheduled = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            detach()
        } else {
            scheduleAttach()
        }
    }

    /// Called whenever SwiftUI updates the table, so rows, sort order or the table itself changed.
    func rowsChanged() {
        if let table, table.window == nil {
            detach()
        }
        if table == nil {
            scheduleAttach()
            return
        }
        // The table lays out its new rows after this update, so look at the pointer afterwards.
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    private func scheduleAttach() {
        guard !attachScheduled else { return }
        attachScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            attachScheduled = false
            attach()
        }
    }

    private func attach() {
        guard table == nil, let root = window?.contentView,
            let found = TableLocator.table(near: self, in: root)
        else { return }
        table = found
        found.addSubview(fill)

        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        found.addTrackingArea(area)
        trackingArea = area

        let center = NotificationCenter.default
        if let clip = found.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            observers.append(
                center.addObserver(
                    forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
                ) {
                    [weak self] _ in MainActor.assumeIsolated { self?.refresh() }
                })
        }
        observers.append(
            center.addObserver(
                forName: NSTableView.selectionDidChangeNotification, object: found, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } })
        found.postsFrameChangedNotifications = true
        observers.append(
            center.addObserver(
                forName: NSView.frameDidChangeNotification, object: found, queue: .main
            ) {
                [weak self] _ in MainActor.assumeIsolated { self?.refresh() }
            })
    }

    private func detach() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        if let table, let trackingArea { table.removeTrackingArea(trackingArea) }
        trackingArea = nil
        fill.removeFromSuperview()
        table = nil
        tracker = RowHoverTracker()
    }

    override func mouseMoved(with event: NSEvent) { refresh() }

    override func mouseExited(with event: NSEvent) { apply(row: -1) }

    /// Takes the row under the pointer as the hovered one.
    private func refresh() {
        guard let table, let window, window.isVisible else { return apply(row: -1) }
        let point = table.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        apply(row: table.visibleRect.contains(point) ? table.row(at: point) : -1)
    }

    private func apply(row: Int) {
        tracker.hover(row: row, excluding: excludedRows)
        guard let table, let hovered = tracker.hoveredRow, hovered < table.numberOfRows else {
            fill.isHidden = true
            return
        }
        let selected = table.selectedRowIndexes.contains(hovered)
        let opacity = RowHoverTracker.fillOpacity(isHovered: true, isSelected: selected)
        // Rows that appeared after the fill was added would cover it, so lift it above them.
        if table.subviews.last !== fill {
            table.addSubview(fill, positioned: .above, relativeTo: nil)
        }
        fill.frame = table.rect(ofRow: hovered)
        fill.opacity = opacity
        fill.isHidden = opacity == 0
    }
}

/// The fill over the hovered row. It lets every click and mouse event through.
private final class HoverFillView: NSView {
    var opacity: Double = 0 { didSet { needsDisplay = true } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard opacity > 0 else { return }
        NSColor.labelColor.withAlphaComponent(opacity).setFill()
        let radius = RowHoverTracker.cornerRadius
        NSBezierPath(
            roundedRect: RowHoverTracker.fillRect(in: bounds), xRadius: radius, yRadius: radius
        ).fill()
    }
}

/// Finds the table that belongs to a probe view.
enum TableLocator {
    /// The `NSTableView` of the smallest scroll view whose frame, seen from the window, contains the
    /// probe. A probe is a background of its own table, so that one wins over any list around it.
    @MainActor
    static func table(near probe: NSView, in root: NSView) -> NSTableView? {
        let origin = probe.convert(probe.bounds.origin, to: nil)
        var best: (table: NSTableView, area: CGFloat)?
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            stack.append(contentsOf: view.subviews)
            guard let table = view as? NSTableView, let scroll = table.enclosingScrollView else {
                continue
            }
            let frame = scroll.convert(scroll.bounds, to: nil).insetBy(dx: -2, dy: -2)
            guard frame.contains(origin) else { continue }
            let area = frame.width * frame.height
            if best == nil || area < best!.area { best = (table, area) }
        }
        return best?.table
    }
}
