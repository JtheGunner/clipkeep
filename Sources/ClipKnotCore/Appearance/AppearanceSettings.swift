import Foundation

/// Light, dark or follow the system.
public enum AppearanceMode: String, CaseIterable, Sendable {
    case system, light, dark

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Hell"
        case .dark: "Dunkel"
        }
    }
}

/// The text size of all windows, as a factor on the base font sizes.
public enum TextSize: String, CaseIterable, Sendable {
    case small, standard, large, extraLarge

    public var scale: Double {
        switch self {
        case .small: 0.9
        case .standard: 1.0
        case .large: 1.15
        case .extraLarge: 1.3
        }
    }

    public var title: String {
        switch self {
        case .small: "Klein"
        case .standard: "Standard"
        case .large: "Gross"
        case .extraLarge: "Sehr gross"
        }
    }
}

/// How much vertical room a list row gets.
public enum RowDensity: String, CaseIterable, Sendable {
    case compact, standard, comfortable

    public var scale: Double {
        switch self {
        case .compact: 0.85
        case .standard: 1.0
        case .comfortable: 1.2
        }
    }

    public var title: String {
        switch self {
        case .compact: "Kompakt"
        case .standard: "Standard"
        case .comfortable: "Grosszügig"
        }
    }
}

/// What the user can change about the look of the windows.
public struct AppearanceSettings: Equatable, Sendable {
    public var accent: AccentColor
    public var textSize: TextSize
    public var density: RowDensity
    public var mode: AppearanceMode

    public init(
        accent: AccentColor = .system, textSize: TextSize = .standard,
        density: RowDensity = .standard, mode: AppearanceMode = .system
    ) {
        self.accent = accent
        self.textSize = textSize
        self.density = density
        self.mode = mode
    }

    public static let standard = AppearanceSettings()

    /// Smallest font size that stays readable.
    public static let minimumFontSize = 10.0

    /// A font size scaled by the text size, never below the smallest readable size.
    public func fontSize(_ base: Double) -> Double {
        max(Self.minimumFontSize, (base * textSize.scale).rounded())
    }

    /// A row height scaled by the density and, so larger text never gets clipped, by the text size
    /// where it exceeds the standard.
    public func rowHeight(_ base: Double) -> Double {
        (base * density.scale * max(1, textSize.scale)).rounded()
    }
}
