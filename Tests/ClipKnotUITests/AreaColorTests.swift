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

    /// The roles of the doc table, each with the system colour it documents.
    @Test func theRoleTableIsComplete() {
        let documented: [AreaColor: NSColor] = [
            .card: .controlBackgroundColor,
            .field: .quaternarySystemFill,
            .chip: .tertiarySystemFill,
            .textInput: .textBackgroundColor,
            .placeholder: .quaternarySystemFill,
            .separator: .separatorColor,
            .focusRing: .keyboardFocusIndicatorColor,
            .highlight: .unemphasizedSelectedContentBackgroundColor,
        ]
        #expect(Set(AreaColor.allCases) == Set(documented.keys))
        for (role, systemColour) in documented {
            #expect(role.nsColor == systemColour)
        }
    }

    @Test func aTintedCardIsNotThePlainCard() {
        #expect(AreaColor.tintedCard(.blue) != AreaColor.card.color)
    }

    @Test func surfacesAreToldApartFromTheirContent() {
        #expect(AreaColor.card.nsColor != AreaColor.textInput.nsColor)
        #expect(AreaColor.field.nsColor != AreaColor.chip.nsColor)
        #expect(AreaColor.separator.nsColor != AreaColor.focusRing.nsColor)
    }
}
