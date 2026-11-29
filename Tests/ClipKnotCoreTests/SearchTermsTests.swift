import Testing

@testable import ClipKnotCore

@Suite struct SearchTermsTests {
    @Test func matchesCaseInsensitively() {
        #expect(SearchTerms("MILCH").matches("Einkauf: milch und Brot"))
        #expect(SearchTerms("milch").matches("MILCH"))
    }

    @Test func everyTermMustOccurInAnyOrder() {
        let terms = SearchTerms("brot milch")
        #expect(terms.matches("Milch und Brot"))
        #expect(!terms.matches("Milch und Käse"))
    }

    @Test func anEmptyOrBlankQueryMatchesEverything() {
        #expect(SearchTerms("").isEmpty)
        #expect(SearchTerms("  \t\n ").isEmpty)
        #expect(SearchTerms("   ").matches("irgendwas"))
        #expect(SearchTerms("").matches(""))
    }

    @Test func aTermThatIsNowhereFindsNothing() {
        #expect(!SearchTerms("xyz").matches("Milch und Brot"))
    }

    @Test func composedAndDecomposedLettersAreEqual() {
        #expect(SearchTerms("ü").matches("u\u{0308}ber"))
        #expect(SearchTerms("u\u{0308}").matches("Über"))
    }

    @Test func diacriticsAreNotRemoved() {
        #expect(!SearchTerms("uber").matches("über"))
    }

    @Test func foldedHaystackIsMatchedAsGiven() {
        #expect(SearchTerms("Milch").matches(folded: "milch"))
    }
}
