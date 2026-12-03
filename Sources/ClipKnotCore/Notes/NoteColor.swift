/// The colour of a sticky note. The raw value is what the database stores: 0 to 4 are the five
/// built-in colours, 1000 and up are colours the user created (see `NoteColorLibrary`). Any other
/// stored value falls back to yellow.
public struct NoteColor: Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let yellow = NoteColor(rawValue: 0)
    public static let green = NoteColor(rawValue: 1)
    public static let blue = NoteColor(rawValue: 2)
    public static let pink = NoteColor(rawValue: 3)
    public static let purple = NoteColor(rawValue: 4)

    /// The five built-in colours, in the order new notes cycle through them.
    public static let allCases: [NoteColor] = [.yellow, .green, .blue, .pink, .purple]

    /// The stored values of colours the user created.
    public static let customRange = 1000..<2000

    /// A stored value that is neither a built-in colour nor in the custom range falls back to
    /// yellow.
    public init(storedValue: Int64) {
        guard let value = Int(exactly: storedValue),
            Self.allCases.contains(NoteColor(rawValue: value))
                || Self.customRange.contains(value)
        else {
            self = .yellow
            return
        }
        self.init(rawValue: value)
    }

    public var isCustom: Bool { Self.customRange.contains(rawValue) }

    /// The German name of a built-in colour, shown in the colour menu; empty for a custom one,
    /// whose name the user chose.
    public var builtInName: String {
        switch rawValue {
        case Self.yellow.rawValue: "Gelb"
        case Self.green.rawValue: "Grün"
        case Self.blue.rawValue: "Blau"
        case Self.pink.rawValue: "Rosa"
        case Self.purple.rawValue: "Violett"
        default: ""
        }
    }
}
