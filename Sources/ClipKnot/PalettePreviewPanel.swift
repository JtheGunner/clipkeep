import AppKit
import ClipKnotCore
import ClipKnotUI

/// The table of the palette. It reports which row the mouse is over, so the palette can show a
/// larger preview of an image next to it and highlight that row; the row index is -1 when the
/// mouse is over no row or has left the table.
///
/// The hover follows the row that is really under the pointer, also after the list scrolled or
/// was reloaded without the mouse moving. It never changes the keyboard selection.
final class PaletteTableView: NSTableView {
    var onHover: ((Int) -> Void)?
    private var hover = RowHoverTracker()
    nonisolated(unsafe) private var scrollObserver: NSObjectProtocol?

    /// The row that currently shows the hover highlight.
    var hoveredRow: Int? { hover.hoveredRow }

    deinit {
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        guard let clip = superview as? NSClipView else { return }
        clip.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshHoverFromPointer() }
        }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        setHover(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setHover(-1)
    }

    override func reloadData() {
        super.reloadData()
        hover.clear()
        refreshHoverFromPointer()
    }

    /// Takes the row under the pointer as the hovered one, after a scroll or a reload.
    private func refreshHoverFromPointer() {
        guard let window, window.isVisible else { return setHover(-1) }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        setHover(visibleRect.contains(point) ? row(at: point) : -1)
    }

    private func setHover(_ index: Int) {
        let changed = hover.hover(row: index)
        guard !changed.isEmpty else { return }
        for row in changed {
            (rowView(atRow: row, makeIfNecessary: false) as? PaletteRowView)?.isHovered =
                row == hover.hoveredRow
        }
        onHover?(index)
    }
}

/// A palette row that fills softly while the mouse is over it and the row is not selected, and
/// more strongly while it is selected. It draws the selection itself: the system's fill covers the
/// whole row with square corners here.
final class PaletteRowView: IconAwareRowView {
    var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        let opacity = RowHoverTracker.fillOpacity(isHovered: isHovered, isSelected: isSelected)
        guard opacity > 0 else { return }
        fill(opacity: opacity)
    }

    override func drawSelection(in dirtyRect: NSRect) {
        fill(opacity: RowHoverTracker.selectionOpacity)
    }

    private func fill(opacity: Double) {
        NSColor.labelColor.withAlphaComponent(opacity).setFill()
        let radius = RowHoverTracker.cornerRadius
        NSBezierPath(
            roundedRect: RowHoverTracker.fillRect(in: bounds), xRadius: radius, yRadius: radius
        ).fill()
    }
}

/// A larger preview of an image entry, shown beside the palette while the mouse is over its row.
/// It never takes focus or mouse events, so the palette keeps working underneath it.
@MainActor
final class PalettePreviewPanel {
    /// The longest side of the preview, in points.
    private static let side: CGFloat = 360
    private static let gap: CGFloat = 8

    private let panel: NSPanel
    private let preview: PreviewIconView
    private var shownContentID: Int64?

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.side, height: Self.side),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true

        // Twice the points keeps the preview sharp on a Retina screen.
        preview = PreviewIconView(maxPixel: Int(Self.side) * 2)
        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Metrics.Radius.panel
        background.layer?.masksToBounds = true
        background.addSubview(preview)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(
                equalTo: background.topAnchor, constant: Metrics.Space.s),
            preview.bottomAnchor.constraint(
                equalTo: background.bottomAnchor, constant: -Metrics.Space.s),
            preview.leadingAnchor.constraint(
                equalTo: background.leadingAnchor, constant: Metrics.Space.s),
            preview.trailingAnchor.constraint(
                equalTo: background.trailingAnchor, constant: -Metrics.Space.s),
        ])
        panel.contentView = background
    }

    var isVisible: Bool { panel.isVisible }

    /// Shows the image of `contentID` to the left of `anchor`, or to its right when the screen
    /// has no room on the left. Showing the same image again changes nothing.
    func show(
        contentID: Int64, loadImage: @escaping (Int64) throws -> PasteboardImage?,
        beside anchor: NSRect
    ) {
        if shownContentID != contentID {
            shownContentID = contentID
            preview.show(.image, contentID: contentID, loadImage: loadImage)
        }
        panel.setFrame(frame(beside: anchor), display: true)
        panel.orderFront(nil)
    }

    func hide() {
        shownContentID = nil
        panel.orderOut(nil)
    }

    private func frame(beside anchor: NSRect) -> NSRect {
        let screen =
            NSScreen.screens.first {
                NSMouseInRect(NSPoint(x: anchor.midX, y: anchor.midY), $0.frame, false)
            }
            ?? NSScreen.main
        let area = screen?.visibleFrame ?? anchor
        let size = NSSize(width: Self.side, height: Self.side)
        var x = anchor.minX - Self.gap - size.width
        if x < area.minX { x = anchor.maxX + Self.gap }
        let y = min(max(anchor.maxY - size.height, area.minY), area.maxY - size.height)
        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }
}
