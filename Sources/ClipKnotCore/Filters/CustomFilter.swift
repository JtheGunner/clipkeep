import Foundation

/// One step of a custom filter: a built-in filter or a parameterised text edit. There is no
/// scripting; a custom filter is only a chain of these.
public enum FilterStep: Equatable, Sendable {
    case builtIn(TextFilter)
    /// Puts the text in front of the text.
    case prefix(String)
    /// Appends the text.
    case suffix(String)
    /// Replaces every occurrence of `find` (case-sensitive, literal).
    case replace(find: String, with: String)

    public static let maximumParameterLength = 1_000

    public func apply(to text: String) -> String {
        switch self {
        case .builtIn(let filter): filter.apply(to: text)
        case .prefix(let value): value + text
        case .suffix(let value): text + value
        case .replace(let find, let replacement):
            find.isEmpty ? text : text.replacingOccurrences(of: find, with: replacement)
        }
    }

    /// An upper bound for the size of the result in UTF-8 bytes, found without building it.
    func projectedBytes(for text: String) -> Int {
        let size = text.utf8.count
        switch self {
        case .builtIn: return size
        case .prefix(let value), .suffix(let value): return size + value.utf8.count
        case .replace(let find, let replacement):
            guard !find.isEmpty, replacement.utf8.count > find.utf8.count else { return size }
            let matches = text.components(separatedBy: find).count - 1
            return size + matches * (replacement.utf8.count - find.utf8.count)
        }
    }

    /// A short description for lists, in German.
    public var title: String {
        switch self {
        case .builtIn(let filter): filter.title
        case .prefix(let value): "Präfix «\(value)»"
        case .suffix(let value): "Suffix «\(value)»"
        case .replace(let find, let replacement): "Ersetzen «\(find)» durch «\(replacement)»"
        }
    }

    static let prefixName = "prefix"
    static let suffixName = "suffix"
    static let replaceName = "replace"
}

extension FilterStep: Codable {
    private enum Key: String, CodingKey {
        case step, text, find, with
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        let name = try container.decode(String.self, forKey: .step)
        switch name {
        case Self.prefixName: self = .prefix(try container.decode(String.self, forKey: .text))
        case Self.suffixName: self = .suffix(try container.decode(String.self, forKey: .text))
        case Self.replaceName:
            self = .replace(
                find: try container.decode(String.self, forKey: .find),
                with: try container.decode(String.self, forKey: .with))
        default:
            guard let filter = TextFilter(rawValue: name) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .step, in: container, debugDescription: "Unknown step \(name)")
            }
            self = .builtIn(filter)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .builtIn(let filter): try container.encode(filter.rawValue, forKey: .step)
        case .prefix(let value):
            try container.encode(Self.prefixName, forKey: .step)
            try container.encode(value, forKey: .text)
        case .suffix(let value):
            try container.encode(Self.suffixName, forKey: .step)
            try container.encode(value, forKey: .text)
        case .replace(let find, let replacement):
            try container.encode(Self.replaceName, forKey: .step)
            try container.encode(find, forKey: .find)
            try container.encode(replacement, forKey: .with)
        }
    }
}

/// A filter built by the user: a name, an optional group and shortcut, and the steps it runs.
public struct CustomFilter: Equatable, Sendable, Codable, Identifiable {
    public static let defaultGroup = "Eigene"

    public var id: UUID
    public var name: String
    public var group: String
    /// One word of letters, digits, `-` or `_`; compared without regard to case.
    public var shortcut: String?
    public var steps: [FilterStep]

    public init(
        id: UUID = UUID(), name: String, group: String = CustomFilter.defaultGroup,
        shortcut: String? = nil, steps: [FilterStep]
    ) {
        self.id = id
        self.name = name
        self.group = group
        self.shortcut = shortcut
        self.steps = steps
    }

    /// The smallest cap on the size of any intermediate or final result, in UTF-8 bytes.
    public static let minimumOutputLimit = 1_000_000
    /// How many times larger than its input a result may grow, above the minimum.
    public static let growthFactor = 10

    /// Absolute bounds, because filters run synchronously on the main thread: a longer input is
    /// refused and no result may exceed the maximum, whatever the input size. Both are far above
    /// what a clipboard entry that is pasted through a filter usually holds. Refusing is simpler
    /// and more robust than a background run, which would also need cancellation and a paste
    /// that waits.
    public static let maximumInputBytes = 4_000_000
    public static let maximumOutputLimit = 8_000_000

    /// The largest result allowed for an input: ten times the input, at least 1 MB and at most
    /// 8 MB. A pure factor would block small inputs that grow legitimately.
    public static func outputLimit(forInputBytes bytes: Int) -> Int {
        min(max(bytes * growthFactor, minimumOutputLimit), maximumOutputLimit)
    }

    /// Runs the steps in order. Throws `outputTooLarge` as soon as a step would produce more than
    /// `outputLimit(forInputBytes:)`, so a chain of expanding steps (for example from an imported
    /// file) cannot exhaust memory. A replace step is checked before its result is built; the
    /// other steps grow the text by a bounded amount and are checked afterwards.
    public func apply(to text: String) throws -> String {
        guard text.utf8.count <= Self.maximumInputBytes else {
            throw CustomFilterError.inputTooLarge
        }
        let limit = Self.outputLimit(forInputBytes: text.utf8.count)
        var current = text
        for step in steps {
            guard step.projectedBytes(for: current) <= limit else {
                throw CustomFilterError.outputTooLarge
            }
            current = step.apply(to: current)
            guard current.utf8.count <= limit else { throw CustomFilterError.outputTooLarge }
        }
        return current
    }
}
