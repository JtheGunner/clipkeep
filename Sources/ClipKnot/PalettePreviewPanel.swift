import AppKit
import ClipKnotCore

/// The table of the palette. It reports which row the mouse is over, so the palette can show a
/// larger preview of an image next to it; the row index is -1 when the mouse is over no row or
/// has left the table.
final class PaletteTableView: NSTableView {
    var onHover: ((Int) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onHover?(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(-1)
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
