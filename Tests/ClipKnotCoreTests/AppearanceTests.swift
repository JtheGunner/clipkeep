import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct AppearanceSettingsTests {
    @Test func standardLeavesSizesUnchanged() {
        let standard = AppearanceSettings.standard
        #expect(standard.fontSize(13) == 13)
        #expect(standard.rowHeight(44) == 44)
    }

    @Test func textSizeScalesFonts() {
        #expect(AppearanceSettings(textSize: .large).fontSize(12) == 14)
        #expect(AppearanceSettings(textSize: .extraLarge).fontSize(12) == 16)
    }

    @Test func fontsNeverGetUnreadablySmall() {
        for base in [8.0, 10, 11] {
            #expect(AppearanceSettings(textSize: .small).fontSize(base) >= 10)
        }
    }

    @Test func densityScalesRows() {
        #expect(AppearanceSettings(density: .compact).rowHeight(40) == 34)
        #expect(AppearanceSettings(density: .comfortable).rowHeight(40) == 48)
    }

    @Test func largeTextKeepsCompactRowsTallEnough() {
        let large = AppearanceSettings(textSize: .extraLarge, density: .compact)
        #expect(large.rowHeight(40) >= 40)
    }

    @Test func smallTextDoesNotShrinkRows() {
        #expect(AppearanceSettings(textSize: .small).rowHeight(40) == 40)
    }
}

@Suite struct AccentContrastTests {
    @Test func contrastMatchesKnownValues() {
        #expect(abs(RGBColor.white.contrast(with: RGBColor(0, 0, 0)) - 21) < 0.001)
        #expect(abs(RGBColor.white.contrast(with: .white) - 1) < 0.001)
    }

    @Test(arguments: AccentColor.allCases, [false, true])
    func everyAccentIsReadableOnItsBackground(accent: AccentColor, isDark: Bool) {
        guard let color = accent.color(isDark: isDark) else { return }
        let background = AccentColor.background(isDark: isDark)
        #expect(color.contrast(with: background) >= AccentColor.minimumContrast)
    }

    @Test(arguments: [false, true])
    func lowContrastSystemAccentIsRejected(isDark: Bool) {
        let background = AccentColor.background(isDark: isDark)
        #expect(!AccentColor.isReadable(system: background, isDark: isDark))
        let yellowOnLight = RGBColor(1.0, 0.8, 0.0)
        #expect(!AccentColor.isReadable(system: yellowOnLight, isDark: false))
        let graphiteOnDark = RGBColor(0.2, 0.2, 0.22)
        #expect(!AccentColor.isReadable(system: graphiteOnDark, isDark: true))
    }

    @Test func readableSystemAccentIsKept() {
        #expect(AccentColor.isReadable(system: RGBColor(0.0, 0.35, 0.85), isDark: false))
        #expect(AccentColor.isReadable(system: RGBColor(1.0, 0.8, 0.0), isDark: true))
    }

    @Test(arguments: AccentColor.allCases, [false, true])
    func iconIsReadableForEveryAccentSelectionAndAppearance(
        accent: AccentColor, isDark: Bool
    ) {
        guard let color = accent.color(isDark: isDark) else { return }
        for isSelected in [false, true] {
            let icon = AccentColor.iconColor(accent: color, isSelected: isSelected)
            let background = AccentColor.iconBackground(isSelected: isSelected, isDark: isDark)
            #expect(icon.contrast(with: background) >= AccentColor.minimumContrast)
        }
    }

    @Test func selectedRowUsesWhiteInsteadOfTheAccent() {
        let blue = RGBColor(0.0, 0.35, 0.85)
        #expect(AccentColor.iconColor(accent: blue, isSelected: true) == .white)
        #expect(AccentColor.iconColor(accent: blue, isSelected: false) == blue)
    }

    @Test func systemAccentHasNoFixedColour() {
        #expect(AccentColor.system.color(isDark: false) == nil)
        #expect(AccentColor.system.color(isDark: true) == nil)
    }
}

@Suite struct AppearanceStoreTests {
    private func store(_ temp: TemporaryDatabase) throws -> (AppearanceStore, SettingsStore) {
        let settings = SettingsStore(database: try temp.open())
        return (AppearanceStore(settings: settings), settings)
    }

    @Test func defaultsWhenNothingIsStored() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        #expect(try store(temp).0.load() == .standard)
    }

    @Test func valuesSurviveARestart() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let chosen = AppearanceSettings(
            accent: .purple, textSize: .large, density: .compact, mode: .dark)
        try store(temp).0.save(chosen)
        #expect(try store(temp).0.load() == chosen)
    }

    @Test func resetRestoresTheStandard() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let (appearance, _) = try store(temp)
        try appearance.save(AppearanceSettings(accent: .red, mode: .light))
        #expect(try appearance.reset() == .standard)
        #expect(try appearance.load() == .standard)
    }

    @Test func unknownValuesFallBackPerField() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let (appearance, settings) = try store(temp)
        try settings.set("magenta", for: AppearanceStore.Key.accent)
        try settings.set("large", for: AppearanceStore.Key.textSize)
        #expect(try appearance.load() == AppearanceSettings(textSize: .large))
    }
}
