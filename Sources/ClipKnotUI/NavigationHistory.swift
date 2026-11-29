/// The areas the user visited, browser style: a list of visits and the one currently shown.
/// Going back and forth moves `index`; a new visit drops everything ahead of it.
struct NavigationHistory: Equatable {
    /// The most visits kept; the oldest are dropped first.
    static let capacity = 50

    private(set) var entries: [AppArea]
    private(set) var index: Int

    /// A history that starts on `area`, the area the window opens with.
    init(startingAt area: AppArea) {
        entries = [area]
        index = 0
    }

    var current: AppArea { entries[index] }

    /// Records a visit to `area`. Visiting the area already shown changes nothing.
    mutating func record(_ area: AppArea) {
        guard area != current else { return }
        entries.removeSubrange((index + 1)...)
        entries.append(area)
        if entries.count > Self.capacity {
            entries.removeFirst(entries.count - Self.capacity)
        }
        index = entries.count - 1
    }

    /// The nearest earlier visit that is offered and differs from the current area. Visits to
    /// areas that are not offered right now are skipped but kept: they count again once offered.
    func backTarget(available: [AppArea]) -> AppArea? {
        backIndex(available: available).map { entries[$0] }
    }

    /// The nearest later visit that is offered and differs from the current area.
    func forwardTarget(available: [AppArea]) -> AppArea? {
        forwardIndex(available: available).map { entries[$0] }
    }

    func canGoBack(available: [AppArea]) -> Bool { backIndex(available: available) != nil }

    func canGoForward(available: [AppArea]) -> Bool { forwardIndex(available: available) != nil }

    /// Steps back to `backTarget` and returns it; nil and no change without a target.
    @discardableResult
    mutating func moveBack(available: [AppArea]) -> AppArea? {
        guard let target = backIndex(available: available) else { return nil }
        index = target
        return entries[target]
    }

    /// Steps forward to `forwardTarget` and returns it; nil and no change without a target.
    @discardableResult
    mutating func moveForward(available: [AppArea]) -> AppArea? {
        guard let target = forwardIndex(available: available) else { return nil }
        index = target
        return entries[target]
    }

    private func backIndex(available: [AppArea]) -> Int? {
        entries.indices.prefix(index).reversed().first { isTarget(entries[$0], available) }
    }

    private func forwardIndex(available: [AppArea]) -> Int? {
        entries.indices.dropFirst(index + 1).first { isTarget(entries[$0], available) }
    }

    private func isTarget(_ area: AppArea, _ available: [AppArea]) -> Bool {
        area != current && available.contains(area)
    }
}
