/// The segments of the palette's mode switcher: the available modes in order, which one is
/// active, and which mode a click on a segment selects.
public struct PaletteSwitcher<Mode: Equatable & Sendable>: Sendable {
    /// The modes shown as segments, in display order.
    public let segments: [Mode]
    private let active: Mode

    public init(order: [Mode], active: Mode, isAvailable: (Mode) -> Bool) {
        segments = order.filter(isAvailable)
        self.active = active
    }

    /// The segment to highlight, or -1 when the active mode has no segment.
    public var selectedIndex: Int { segments.firstIndex(of: active) ?? -1 }

    /// The mode to switch to after a click on the segment at index; nil when the click is out
    /// of range or hits the already active mode.
    public func target(forClickedSegment index: Int) -> Mode? {
        guard segments.indices.contains(index), segments[index] != active else { return nil }
        return segments[index]
    }
}
