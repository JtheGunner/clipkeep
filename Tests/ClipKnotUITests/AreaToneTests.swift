import ClipKnotCore
import Testing

@testable import ClipKnotUI

@Suite struct AreaToneTests {
    private static let tones: [AreaTone] = [.success, .failure, .warning, .info, .pinned, .secret]

    @Test func everyToneHasItsOwnIcon() {
        let symbols = Set(Self.tones.map(\.symbolName))
        #expect(symbols.count == Self.tones.count)
    }

    @Test func secretsAndStackTracesStandOutFromPlainText() {
        #expect(AreaTone.color(for: .secret) == AreaTone.secret.color)
        #expect(AreaTone.color(for: .stacktrace) == AreaTone.warning.color)
        #expect(AreaTone.color(for: .text) != AreaTone.color(for: .url))
    }
}
