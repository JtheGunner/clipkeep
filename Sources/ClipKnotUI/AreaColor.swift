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
/// | `card` | `controlBackgroundColor` | System Settings groups sit on this colour over the window background. |
/// | `field` | `quaternarySystemFill` | The search field of System Settings is a light fill that works on any background. |
/// | `chip` | `tertiarySystemFill` | A small tag in a row needs a little more contrast than a field. |
/// | `textInput` | `textBackgroundColor` | The standard background of an editable text; matches NSTextView. |
/// | `placeholder` | `quaternarySystemFill` | An empty image area is a neutral fill like a field. |
/// | `separator` | `separatorColor` | The standard hairline of borders and outlines. |
/// | `focusRing` | `keyboardFocusIndicatorColor` | The system's own focus ring colour. |
/// | `highlight` | `unemphasizedSelectedContentBackgroundColor` | A selected row in a popover; keeps text colours readable, unlike the accent selection. |
enum AreaColor: CaseIterable {
    case card, field, chip, textInput, placeholder, separator, focusRing, highlight

    var nsColor: NSColor {
        switch self {
        case .card: .controlBackgroundColor
        case .field: .quaternarySystemFill
        case .chip: .tertiarySystemFill
        case .textInput: .textBackgroundColor
        case .placeholder: .quaternarySystemFill
        case .separator: .separatorColor
        case .focusRing: .keyboardFocusIndicatorColor
        case .highlight: .unemphasizedSelectedContentBackgroundColor
        }
    }

    var color: Color { Color(nsColor: nsColor) }
}
