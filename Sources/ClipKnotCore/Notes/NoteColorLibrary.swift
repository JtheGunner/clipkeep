import Foundation

/// A colour the user created for notes: a name and the paper colour as sRGB components.
public struct CustomNoteColor: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public var name: String
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(id: Int, name: String, red: Double, green: Double, blue: Double) {
        self.id = id
        self.name = name
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var noteColor: NoteColor { NoteColor(rawValue: id) }

    /// The WCAG contrast ratio of the always-dark note text on this paper colour. Below
    /// `NoteColorLibrary.readableContrast` the text is hard to read.
    public var contrastWithNoteText: Double {
        func channel(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let paper = 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
        let text = Self.noteTextLuminance
        return (max(paper, text) + 0.05) / (min(paper, text) + 0.05)
    }

    /// The relative luminance of the dark text colour of notes (sRGB 0.1, 0.1, 0.1).
    private static let noteTextLuminance = 0.01
}

/// The colours the user created for notes, kept in the user defaults as JSON. The stored value of
/// a note refers to a colour by its id; ids are never reused, so deleting a colour never turns
/// its notes into another colour.
public struct NoteColorLibrary: Sendable {
    /// How many colours the user may create.
    public static let limit = 12
    /// The longest name of a colour.
    public static let maximumNameLength = 30
    /// The contrast ratio from which the note text counts as readable.
    public static let readableContrast = 4.5

    private static let colorsKey = "noteCustomColors"
    private static let nextIDKey = "noteCustomColorNextID"

    public private(set) var colors: [CustomNoteColor]
    private var nextID: Int

    /// Reads the library from `defaults`; a damaged value gives an empty library.
    public init(defaults: UserDefaults) {
        let stored =
            defaults.data(forKey: Self.colorsKey)
            .flatMap { try? JSONDecoder().decode([CustomNoteColor].self, from: $0) } ?? []
        colors = stored.filter { NoteColor.customRange.contains($0.id) }
        let highest = (colors.map(\.id).max() ?? NoteColor.customRange.lowerBound - 1) + 1
        nextID = max(defaults.integer(forKey: Self.nextIDKey), highest)
    }

    public var canAdd: Bool {
        colors.count < Self.limit && nextID < NoteColor.customRange.upperBound
    }

    public func color(for noteColor: NoteColor) -> CustomNoteColor? {
        colors.first { $0.id == noteColor.rawValue }
    }

    /// Adds a colour and returns it, or nil when the limit is reached.
    @discardableResult
    public mutating func add(name: String, red: Double, green: Double, blue: Double)
        -> CustomNoteColor?
    {
        guard canAdd else { return nil }
        let color = CustomNoteColor(
            id: nextID, name: Self.cleaned(name), red: Self.clamp(red), green: Self.clamp(green),
            blue: Self.clamp(blue))
        nextID += 1
        colors.append(color)
        return color
    }

    /// Changes the name and/or the colour of the colour with `id`; unknown ids change nothing.
    public mutating func update(
        id: Int, name: String? = nil, red: Double? = nil, green: Double? = nil,
        blue: Double? = nil
    ) {
        guard let index = colors.firstIndex(where: { $0.id == id }) else { return }
        // The name is only shortened here, so a space typed at the end is not lost while typing;
        // `add` trims it.
        if let name { colors[index].name = String(name.prefix(Self.maximumNameLength)) }
        if let red { colors[index].red = Self.clamp(red) }
        if let green { colors[index].green = Self.clamp(green) }
        if let blue { colors[index].blue = Self.clamp(blue) }
    }

    public mutating func remove(id: Int) {
        colors.removeAll { $0.id == id }
    }

    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(colors) {
            defaults.set(data, forKey: Self.colorsKey)
        }
        defaults.set(nextID, forKey: Self.nextIDKey)
    }

    private static func cleaned(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumNameLength))
    }

    private static func clamp(_ component: Double) -> Double {
        component.isFinite ? min(max(component, 0), 1) : 0
    }
}
