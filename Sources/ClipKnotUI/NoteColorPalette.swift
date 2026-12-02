import AppKit
import ClipKnotCore
import Observation

/// The colours a note can have: the five built-in ones and the ones the user created in the
/// settings. The note window, its colour menu, the notes list and the settings read it, so a colour
/// created or changed in the settings shows up everywhere.
@MainActor @Observable
public final class NoteColorPalette {
    public static let shared = NoteColorPalette(defaults: .standard)

    @ObservationIgnored private let defaults: UserDefaults
    private var library: NoteColorLibrary

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        library = NoteColorLibrary(defaults: defaults)
    }

    /// The colours the user created, in the order they were added.
    public var customColors: [CustomNoteColor] { library.colors }

    public var canAddColor: Bool { library.canAdd }

    /// Every colour offered in the colour menu: the built-in ones, then the custom ones.
    public var choices: [NoteColor] { NoteColor.allCases + library.colors.map(\.noteColor) }

    /// The name shown in the colour menu; a custom colour without a name reads "Eigene Farbe".
    public func displayName(of color: NoteColor) -> String {
        guard color.isCustom else { return color.builtInName }
        guard let custom = library.color(for: color) else { return NoteColor.yellow.builtInName }
        return custom.name.isEmpty ? "Eigene Farbe" : custom.name
    }

    /// The paper colour of a note. A custom colour that was deleted shows as yellow.
    public func paperColor(of color: NoteColor) -> NSColor {
        if let custom = library.color(for: color) {
            return NSColor(
                srgbRed: custom.red, green: custom.green, blue: custom.blue, alpha: 1)
        }
        return color.isCustom ? NoteColor.yellow.builtInPaperColor : color.builtInPaperColor
    }

    /// Adds a colour; nil when the limit is reached.
    @discardableResult
    public func addColor(name: String, paper: NSColor) -> CustomNoteColor? {
        let rgb = Self.components(of: paper)
        let added = library.add(name: name, red: rgb.red, green: rgb.green, blue: rgb.blue)
        library.save(to: defaults)
        return added
    }

    public func renameColor(id: Int, to name: String) {
        library.update(id: id, name: name)
        library.save(to: defaults)
    }

    public func recolor(id: Int, to paper: NSColor) {
        let rgb = Self.components(of: paper)
        library.update(id: id, red: rgb.red, green: rgb.green, blue: rgb.blue)
        library.save(to: defaults)
    }

    public func removeColor(id: Int) {
        library.remove(id: id)
        library.save(to: defaults)
    }

    private static func components(of color: NSColor) -> (
        red: Double, green: Double, blue: Double
    ) {
        let rgb = color.usingColorSpace(.sRGB) ?? NSColor.systemYellow.usingColorSpace(.sRGB)!
        return (Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent))
    }
}

extension NoteColor {
    /// Pastel paper colours of the built-in colours; the text is always dark, whatever the system
    /// appearance.
    fileprivate var builtInPaperColor: NSColor {
        switch rawValue {
        case NoteColor.green.rawValue: NSColor(srgbRed: 0.79, green: 0.94, blue: 0.71, alpha: 1)
        case NoteColor.blue.rawValue: NSColor(srgbRed: 0.75, green: 0.88, blue: 1.00, alpha: 1)
        case NoteColor.pink.rawValue: NSColor(srgbRed: 1.00, green: 0.79, blue: 0.86, alpha: 1)
        case NoteColor.purple.rawValue: NSColor(srgbRed: 0.86, green: 0.79, blue: 1.00, alpha: 1)
        default: NSColor(srgbRed: 1.00, green: 0.95, blue: 0.64, alpha: 1)
        }
    }

    /// The paper colour of the note, also for a colour the user created.
    @MainActor public var paperColor: NSColor { NoteColorPalette.shared.paperColor(of: self) }

    /// The name shown in the colour menu.
    @MainActor public var displayName: String { NoteColorPalette.shared.displayName(of: self) }
}
