import Foundation

/// The filter the user applied last: a built-in one, or a custom one by its id, so a rename does
/// not lose it.
public enum LastFilter: Equatable, Sendable {
    case builtIn(TextFilter)
    case custom(UUID)

    private static let customPrefix = "custom:"

    /// The text kept in the settings. A built-in filter keeps its bare name, as stored before
    /// custom filters could be remembered.
    var storageValue: String {
        switch self {
        case .builtIn(let filter): filter.rawValue
        case .custom(let id): Self.customPrefix + id.uuidString
        }
    }

    /// Nil for a name that no built-in filter has any more or for a broken custom entry.
    init?(storageValue: String) {
        if storageValue.hasPrefix(Self.customPrefix) {
            let raw = String(storageValue.dropFirst(Self.customPrefix.count))
            guard let id = UUID(uuidString: raw) else { return nil }
            self = .custom(id)
        } else if let filter = TextFilter(rawValue: storageValue) {
            self = .builtIn(filter)
        } else {
            return nil
        }
    }

    /// What the filter does to a text, or nil when it is a custom filter that was deleted since.
    /// The closure throws `CustomFilterError.inputTooLarge` or `.outputTooLarge` like the filter
    /// itself.
    public func transform(using library: CustomFilterLibrary) -> ((String) throws -> String)? {
        switch self {
        case .builtIn(let filter):
            return { filter.apply(to: $0) }
        case .custom(let id):
            guard let filter = library.filters.first(where: { $0.id == id }) else { return nil }
            return { try filter.apply(to: $0) }
        }
    }
}
