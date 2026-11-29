import AppKit
import SwiftUI

/// The neutral colours of the main window, by role. Every neutral surface, stroke and highlight in
/// the areas takes its colour from here, so the window matches the system apps (System Settings)
/// in light, dark and increased contrast. Accents (AreaTone, note colours) are not part of this.
///
/// All roles are dynamic AppKit system colours: they follow appearance and accessibility settings
/// without any hard-coded RGB, grey or opacity value. The deployment target is macOS 14, where the
/// fill and background colours below all exist.
///
/// | Role | System colour | Why |
/// | --- | --- | --- |
/// | `card` | `quaternarySystemFill` | The groups of System Settings are a light fill on the window background; in dark mode this fill measures within one level of them (8-bit sRGB). `controlBackgroundColor` is darker than the window in dark mode, so it does not match. |
/// | `field` | `quaternarySystemFill` | The search field of System Settings is a light fill that works on any background. |
/// | `chip` | `secondarySystemFill` | A small tag needs a little more contrast than a field or a card. |
/// | `textInput` | `textBackgroundColor` | The standard background of an editable text; matches NSTextView. |
/// | `placeholder` | `quaternarySystemFill` | An empty image area is a neutral fill like a field. |
/// | `separator` | `separatorColor` | The standard hairline of borders and outlines. |
/// | `focusRing` | `keyboardFocusIndicatorColor` | The system's own focus ring colour. |
/// | `highlight` | `unemphasizedSelectedContentBackgroundColor` | A selected row in a popover; keeps text colours readable, unlike the accent selection. |
///
/// Areas without a role of their own, checked and found free of own neutral colours:
/// - Sidebar: the system List look, no own colour.
/// - Buttons: the system button styles, no own colour.
/// - Text: the semantic `.primary`, `.secondary` and `.tertiary` styles.
///
/// The one accent exception is `tintedCard(_:)`: a card surface washed with an accent colour. The
/// accent itself is out of scope for the neutral roles, but its strength lives only there.
enum AreaColor: CaseIterable {
    case card, field, chip, textInput, placeholder, separator, focusRing, highlight

    /// How strongly an accent colour washes a tinted card. The only opacity mix of a surface.
    private static let tintedCardStrength = 0.08

    /// A card surface in the colour of an accent, for blocks that carry their own category colour.
    static func tintedCard(_ tint: Color) -> Color {
        tint.opacity(tintedCardStrength)
    }

    var nsColor: NSColor {
        switch self {
        case .card: .quaternarySystemFill
        case .field: .quaternarySystemFill
        case .chip: .secondarySystemFill
        case .textInput: .textBackgroundColor
        case .placeholder: .quaternarySystemFill
        case .separator: .separatorColor
        case .focusRing: .keyboardFocusIndicatorColor
        case .highlight: .unemphasizedSelectedContentBackgroundColor
        }
    }

    var color: Color { Color(nsColor: nsColor) }
}
