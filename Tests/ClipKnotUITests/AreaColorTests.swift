import AppKit
import Testing

@testable import ClipKnotUI

/// The colour values come from the system and are checked by eye (see the manual checklist); the
/// tests only guard the table itself.
@Suite struct AreaColorTests {
    @Test func everyRoleResolvesInLightAndDark() throws {
        for role in AreaColor.allCases {
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                let appearance = try #require(NSAppearance(named: name))
                appearance.performAsCurrentDrawingAppearance {
                    #expect(role.nsColor.usingColorSpace(.sRGB) != nil)
                }
            }
        }
    }

    @Test func surfacesAreToldApartFromTheirContent() {
        #expect(AreaColor.card.nsColor != AreaColor.textInput.nsColor)
        #expect(AreaColor.field.nsColor != AreaColor.chip.nsColor)
        #expect(AreaColor.separator.nsColor != AreaColor.focusRing.nsColor)
    }
}
