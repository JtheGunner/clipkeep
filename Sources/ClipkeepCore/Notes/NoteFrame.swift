import Foundation

/// Position and size of a note in screen coordinates (origin bottom left, as in AppKit).
public struct NoteFrame: Sendable, Equatable {
    public static let minimumWidth = 160.0
    public static let minimumHeight = 110.0
    public static let maximumSide = 4_000.0
    public static let standard = NoteFrame(x: 120, y: 120, width: 260, height: 220)

    /// How much of a note must lie on a screen for it to count as reachable.
    static let reachableWidth = 60.0
    static let reachableHeight = 40.0
    static let margin = 40.0

    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var maxX: Double { x + width }
    var maxY: Double { y + height }

    /// A frame that is usable on one of `screens` (their visible areas): every field that is not
    /// a finite number falls back to the standard, the size is kept within its limits and within
    /// the first screen, and a note that is hardly on any screen (a display was unplugged) moves
    /// onto the first one. Without screens only the numbers are repaired.
    public func sanitised(screens: [NoteFrame]) -> NoteFrame {
        let standard = Self.standard
        var result = NoteFrame(
            x: x.isFinite ? x : standard.x, y: y.isFinite ? y : standard.y,
            width: width.isFinite ? width : standard.width,
            height: height.isFinite ? height : standard.height)
        result.width = min(max(result.width, Self.minimumWidth), Self.maximumSide)
        result.height = min(max(result.height, Self.minimumHeight), Self.maximumSide)
        guard let first = screens.first else { return result }

        result.width = min(result.width, max(first.width, Self.minimumWidth))
        result.height = min(result.height, max(first.height, Self.minimumHeight))
        if screens.contains(where: { result.isReachable(on: $0) }) { return result }
        result.x = min(first.x + Self.margin, first.maxX - result.width)
        result.y = max(first.y, first.maxY - result.height - Self.margin)
        return result
    }

    private func isReachable(on screen: NoteFrame) -> Bool {
        let overlapWidth = min(maxX, screen.maxX) - max(x, screen.x)
        let overlapHeight = min(maxY, screen.maxY) - max(y, screen.y)
        return overlapWidth >= Self.reachableWidth && overlapHeight >= Self.reachableHeight
    }
}
