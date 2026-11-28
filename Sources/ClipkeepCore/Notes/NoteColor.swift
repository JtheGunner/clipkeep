/// The five colours that tell sticky notes apart. The raw value is what the database stores.
public enum NoteColor: Int, Sendable, CaseIterable {
    case yellow = 0
    case green = 1
    case blue = 2
    case pink = 3
    case purple = 4

    /// A stored value that is not one of the five colours falls back to yellow.
    public init(storedValue: Int64) {
        self = Int(exactly: storedValue).flatMap(NoteColor.init(rawValue:)) ?? .yellow
    }

    /// The German name shown in the colour menu.
    public var displayName: String {
        switch self {
        case .yellow: "Gelb"
        case .green: "Grün"
        case .blue: "Blau"
        case .pink: "Rosa"
        case .purple: "Violett"
        }
    }
}
