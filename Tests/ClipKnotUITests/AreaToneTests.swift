import Testing

@testable import ClipKnotUI

@Suite struct AreaToneTests {
    private static let tones: [AreaTone] = [.success, .failure, .warning, .info, .pinned, .secret]

    @Test func everyToneHasItsOwnIcon() {
        let symbols = Set(Self.tones.map(\.symbolName))
        #expect(symbols.count == Self.tones.count)
    }

    @Test func secretsAndStackTracesStandOutFromPlainText() {
        #expect(AreaTone.color(forKind: "secret") == AreaTone.secret.color)
        #expect(AreaTone.color(forKind: "stacktrace") == AreaTone.warning.color)
        #expect(AreaTone.color(forKind: "text") != AreaTone.color(forKind: "url"))
    }
}
