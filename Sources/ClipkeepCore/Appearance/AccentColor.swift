import Foundation

/// An sRGB colour with components from 0 to 1.
public struct RGBColor: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let white = RGBColor(1, 1, 1)

    /// Relative luminance as defined by WCAG 2.
    public var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio between two colours, from 1 to 21.
    public func contrast(with other: RGBColor) -> Double {
        let lighter = max(luminance, other.luminance)
        let darker = min(luminance, other.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }
}

/// The accent colours on offer. `system` follows the macOS accent colour; the others carry one
/// colour per appearance, chosen so the accent stays readable on the window background.
public enum AccentColor: String, CaseIterable, Sendable {
    case system, blue, purple, green, orange, red

    public var title: String {
        switch self {
        case .system: "System"
        case .blue: "Blau"
        case .purple: "Violett"
        case .green: "Grün"
        case .orange: "Orange"
        case .red: "Rot"
        }
    }

    /// The fixed colour for light and dark windows, or nil for the system accent.
    public func color(isDark: Bool) -> RGBColor? {
        switch self {
        case .system: nil
        case .blue: isDark ? RGBColor(0.40, 0.65, 1.00) : RGBColor(0.00, 0.35, 0.85)
        case .purple: isDark ? RGBColor(0.75, 0.55, 1.00) : RGBColor(0.50, 0.20, 0.80)
        case .green: isDark ? RGBColor(0.35, 0.80, 0.45) : RGBColor(0.08, 0.45, 0.20)
        case .orange: isDark ? RGBColor(1.00, 0.65, 0.25) : RGBColor(0.70, 0.31, 0.00)
        case .red: isDark ? RGBColor(1.00, 0.45, 0.42) : RGBColor(0.75, 0.10, 0.10)
        }
    }

    /// Background of a light or a dark window, which an accent has to stand out from.
    public static func background(isDark: Bool) -> RGBColor {
        isDark ? RGBColor(0.12, 0.12, 0.12) : .white
    }

    /// Smallest contrast an accent must have against the background (WCAG 2 for graphics).
    public static let minimumContrast = 3.0

    /// Whether the macOS accent colour may be used as it is: it must reach the minimum contrast
    /// against the window background. Otherwise (for example yellow or graphite) the caller falls
    /// back to a neutral label colour.
    public static func isReadable(system: RGBColor, isDark: Bool) -> Bool {
        system.contrast(with: background(isDark: isDark)) >= minimumContrast
    }
}
