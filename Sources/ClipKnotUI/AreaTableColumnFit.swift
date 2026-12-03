import AppKit
import SwiftUI

/// Makes the content column of a table take every change of the table's width.
///
/// The system's own column autoresizing only passes a width change on while the columns fit the
/// table. A stored width of a wider window makes them overflow, and from then on no column gives
/// way and the last ones stay out of sight. So this turns the system's autoresizing off on the
/// `NSTableView` behind the table and sizes the content column itself, when the table appears and
/// whenever its visible width or its set of shown columns changes. A column resized by hand keeps
/// its width; only when the content column cannot make enough room does it give up width above
/// its minimum.
///
/// The visible width is not the width of the clip view: next to the sidebar of the main window the
/// system lays the scroll view under that sidebar and covers the difference with a content inset.
private struct AreaTableColumnFit: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ColumnFitProbe() }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? ColumnFitProbe)?.tableChanged()
    }
}

extension View {
    /// Fits the content column of the table to its width; see `AreaTableColumnFit`.
    func tableContentColumnFit() -> some View {
        background(AreaTableColumnFit().frame(width: 0, height: 0))
    }
}

/// A zero-size view that sits behind the table, finds its `NSTableView` and fits the columns.
@MainActor
private final class ColumnFitProbe: NSView {
    private var table: NSTableView?
    private var observers: [NSObjectProtocol] = []
    private var visibilityObservations: [NSKeyValueObservation] = []
    /// What the columns were last fitted to: the visible width and the shown columns.
    private var fitted: (width: CGFloat, shown: IndexSet)?
    private var attachScheduled = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            detach()
        } else {
            scheduleAttach()
        }
    }

    // The probe sits in the middle of the table, so it moves when the table is laid out.
    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        if table == nil { scheduleAttach() }
    }

    /// Called whenever SwiftUI updates the table, which may have replaced it.
    func tableChanged() {
        if let table, table.window == nil { detach() }
        if let table {
            table.columnAutoresizingStyle = .noColumnAutoresizing
        } else {
            scheduleAttach()
        }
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
            let found = TableLocator.table(near: self, in: root),
            let clip = found.enclosingScrollView?.contentView
        else { return }
        table = found
        found.columnAutoresizingStyle = .noColumnAutoresizing
        // A new content inset, as after the sidebar was dragged, moves the bounds of the clip view
        // and leaves its frame as it is.
        clip.postsFrameChangedNotifications = true
        clip.postsBoundsChangedNotifications = true
        observers = [NSView.frameDidChangeNotification, NSView.boundsDidChangeNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: clip, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.scheduleFit() }
            }
        }
        // The header menu shows and hides columns without changing the width of the table.
        visibilityObservations = found.tableColumns.map { column in
            column.observe(\.isHidden) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.scheduleFit() }
            }
        }
        scheduleFit()
    }

    private func detach() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        visibilityObservations = []
        table = nil
        fitted = nil
    }

    /// Fits after the current layout pass, so the columns are not changed in the middle of it.
    private func scheduleFit() {
        DispatchQueue.main.async { [weak self] in self?.fit() }
    }

    /// Gives the content column the width the other columns leave. The content column is the one
    /// without a maximum width, wherever the user moved it. Once it is at its minimum, the other
    /// columns give back what they have above theirs; what still does not fit scrolls sideways.
    private func fit() {
        guard let table, let clip = table.enclosingScrollView?.contentView else { return }
        let width = clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right
        let shown = IndexSet(
            table.tableColumns.indices.filter { !table.tableColumns[$0].isHidden })
        guard width > 0, width != fitted?.width || shown != fitted?.shown else { return }
        let columns = shown.map { table.tableColumns[$0] }
        guard let first = shown.first, let last = shown.last,
            let content = columns.max(by: { $0.maxWidth < $1.maxWidth })
        else { return }
        fitted = (width, shown)
        // The inset before the first column is also the one after the last.
        let used = table.rect(ofColumn: last).maxX + table.rect(ofColumn: first).minX
        let wanted = content.width + width - used
        content.width = max(content.minWidth, wanted)
        var excess = content.minWidth - wanted
        for column in columns.reversed() where column !== content && excess > 0 {
            let givenBack = min(excess, column.width - column.minWidth)
            column.width -= givenBack
            excess -= givenBack
        }
    }
}
