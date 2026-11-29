import Foundation

/// How the two parts of a `ResizableSplit` sit next to each other.
enum SplitAxis {
    /// The first part on top, the second below; the divider is horizontal.
    case stacked
    /// The first part on the left, the second on the right; the divider is vertical.
    case sideBySide
}

/// The sizes of a split: how large the first part may get, where it starts and how much room the
/// second part keeps. The arithmetic lives here, apart from the views, so it can be tested.
struct SplitLayout: Equatable {
    let axis: SplitAxis
    /// The sizes the first part may take along the axis.
    let range: ClosedRange<CGFloat>
    let defaultSize: CGFloat
    /// The size the second part keeps along the axis.
    let minimumRest: CGFloat
    /// The defaults key suffix; each layout has its own, so a stored size is never read as another
    /// kind of size.
    let defaultsKeySuffix: String

    /// The list of an area above its detail.
    static let listAboveDetail = SplitLayout(
        axis: .stacked, range: 140...600, defaultSize: 260, minimumRest: 200,
        defaultsKeySuffix: "listHeight")

    /// The parts of a detail next to each other, for example an entry's text and its info.
    static let detailParts = SplitLayout(
        axis: .sideBySide, range: 200...2_000, defaultSize: 460, minimumRest: 240,
        defaultsKeySuffix: "detailPartWidth")

    func defaultsKey(area: String) -> String {
        "areaColumns.\(area).\(defaultsKeySuffix)"
    }

    /// Keeps a size inside the allowed range, also when a stored value is damaged.
    func clamped(_ size: CGFloat) -> CGFloat {
        guard size.isFinite else { return defaultSize }
        return min(max(size, range.lowerBound), range.upperBound)
    }

    /// The size remembered for an area, or the default when none is stored yet.
    func restoredSize(area: String, defaults: UserDefaults) -> CGFloat {
        let stored = CGFloat(defaults.double(forKey: defaultsKey(area: area)))
        return clamped(stored > 0 ? stored : defaultSize)
    }

    /// The largest the first part may get when `available` points are shared with the second;
    /// never below the smallest first part.
    func largest(available: CGFloat) -> CGFloat {
        max(range.lowerBound, min(range.upperBound, available - minimumRest))
    }

    /// The first part's size within what the available room leaves next to the second part's
    /// minimum.
    func shown(_ size: CGFloat, available: CGFloat) -> CGFloat {
        min(clamped(size), largest(available: available))
    }

    /// The size while dragging: the size at the start of the drag moved by the drag distance,
    /// kept inside the range the available room allows.
    func dragged(start: CGFloat, translation: CGFloat, available: CGFloat) -> CGFloat {
        min(max(start + translation, range.lowerBound), largest(available: available))
    }
}
