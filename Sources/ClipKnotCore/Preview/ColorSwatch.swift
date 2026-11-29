import Foundation

/// A colour read from the text of a "Farbe" entry: what the swatch shows and the hex value
/// printed next to it. Understands `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA` and the functions
/// `rgb()`, `rgba()`, `hsl()` and `hsla()` in the comma and the space syntax.
public struct ColorSwatch: Sendable, Equatable {
    /// Each component from 0 to 1.
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
        self.alpha = Self.clamp(alpha)
    }

    public init?(parsing text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 64 else { return nil }
        let parsed = trimmed.hasPrefix("#") ? Self.hex(trimmed) : Self.function(trimmed)
        guard let parsed else { return nil }
        self = parsed
    }

    /// `#RRGGBB`, or `#RRGGBBAA` when the colour is not fully opaque; always upper case.
    public var hex: String {
        let components = [red, green, blue] + (alpha < 1 ? [alpha] : [])
        return "#" + components.map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    private static func hex(_ text: String) -> ColorSwatch? {
        var digits = Array(text.dropFirst())
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 || digits.count == 4 {
            digits = digits.flatMap { [$0, $0] }
        }
        guard digits.count == 6 || digits.count == 8 else { return nil }
        let bytes = stride(from: 0, to: digits.count, by: 2).compactMap {
            UInt8(String(digits[$0...($0 + 1)]), radix: 16)
        }
        guard bytes.count == digits.count / 2 else { return nil }
        return ColorSwatch(
            red: Double(bytes[0]) / 255, green: Double(bytes[1]) / 255,
            blue: Double(bytes[2]) / 255, alpha: bytes.count == 4 ? Double(bytes[3]) / 255 : 1)
    }

    private static func function(_ text: String) -> ColorSwatch? {
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")") else { return nil }
        let name = text[..<open].lowercased()
        guard ["rgb", "rgba", "hsl", "hsla"].contains(name) else { return nil }
        let body = text[text.index(after: open)..<text.index(before: text.endIndex)]
        let values = body.split { $0 == "," || $0 == "/" || $0.isWhitespace }.map(String.init)
        guard values.count == 3 || values.count == 4 else { return nil }
        let alpha = values.count == 4 ? fraction(values[3]) : 1
        guard let alpha else { return nil }
        if name.hasPrefix("rgb") {
            guard let red = channel(values[0]), let green = channel(values[1]),
                let blue = channel(values[2])
            else { return nil }
            return ColorSwatch(red: red, green: green, blue: blue, alpha: alpha)
        }
        guard let hue = angle(values[0]), let saturation = fraction(values[1]),
            let lightness = fraction(values[2])
        else { return nil }
        return fromHSL(hue: hue, saturation: saturation, lightness: lightness, alpha: alpha)
    }

    /// An `rgb` channel: 0 to 255, or a percentage.
    private static func channel(_ text: String) -> Double? {
        if text.hasSuffix("%") { return Double(text.dropLast()).map { $0 / 100 } }
        return Double(text).map { $0 / 255 }
    }

    /// A percentage or a plain 0 to 1 number.
    private static func fraction(_ text: String) -> Double? {
        if text.hasSuffix("%") { return Double(text.dropLast()).map { $0 / 100 } }
        return Double(text)
    }

    private static func angle(_ text: String) -> Double? {
        Double(text.hasSuffix("deg") ? String(text.dropLast(3)) : text)
    }

    private static func fromHSL(hue: Double, saturation: Double, lightness: Double, alpha: Double)
        -> ColorSwatch
    {
        let s = clamp(saturation)
        let l = clamp(lightness)
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(
            dividingBy: 360)
        let chroma = s * min(l, 1 - l)
        func component(_ offset: Double) -> Double {
            let k = (offset + h / 30).truncatingRemainder(dividingBy: 12)
            return l - chroma * max(-1, min(k - 3, 9 - k, 1))
        }
        return ColorSwatch(
            red: component(0), green: component(8), blue: component(4), alpha: alpha)
    }
}
