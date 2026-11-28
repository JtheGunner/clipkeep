import Testing

@testable import ClipKnotCore

@Suite struct TextFilterTests {
    private let long = String(repeating: "ab cd\n", count: 50_000)

    @Test func everyFilterHasATitleAndLeavesEmptyTextEmpty() {
        for filter in TextFilter.allCases {
            #expect(!filter.title.isEmpty)
            #expect(filter.apply(to: "") == "")
        }
    }

    @Test func lowercaseAndUppercaseHandleUnicode() {
        #expect(TextFilter.lowercase.apply(to: "ÄÖÜ ÉCOLE") == "äöü école")
        #expect(TextFilter.uppercase.apply(to: "äöü straße é") == "ÄÖÜ STRASSE É")
        #expect(TextFilter.uppercase.apply(to: "🙂 ok") == "🙂 OK")
    }

    @Test func titleCaseCapitalisesEachWord() {
        #expect(
            TextFilter.titleCase.apply(to: "hELLO  wORLD\nüber uns") == "Hello  World\nÜber Uns")
        #expect(TextFilter.titleCase.apply(to: "🙂 smile") == "🙂 Smile")
    }

    @Test func plainTextStripsTagsAndDecodesEntities() {
        #expect(
            TextFilter.plainText.apply(to: "<p>Tom &amp; <b>Jerry</b></p>\r\nx") == "Tom & Jerry\nx"
        )
        #expect(TextFilter.plainText.apply(to: "&amp;lt;") == "&lt;")
        #expect(TextFilter.plainText.apply(to: "a < b and c > d") == "a < b and c > d")
    }

    @Test func urlEncodeEscapesEverythingButUnreservedCharacters() {
        #expect(TextFilter.urlEncode.apply(to: "a b&c=d/é") == "a%20b%26c%3Dd%2F%C3%A9")
        #expect(TextFilter.urlEncode.apply(to: "A-z_0.~") == "A-z_0.~")
        #expect(TextFilter.urlEncode.apply(to: "🙂") == "%F0%9F%99%82")
    }

    @Test func urlDecodeReversesEncodingAndKeepsInvalidInput() {
        #expect(TextFilter.urlDecode.apply(to: "a%20b%26c%C3%A9") == "a b&cé")
        #expect(TextFilter.urlDecode.apply(to: "100%") == "100%")
        #expect(TextFilter.urlDecode.apply(to: "%FF") == "%FF")
    }

    @Test func listAsHTMLMakesOneItemPerLineAndEscapes() {
        let expected =
            "<ul>\n  <li>one</li>\n  <li>&lt;two&gt;</li>\n  <li>three &amp; more</li>\n"
            + "  <li>plain</li>\n</ul>"
        #expect(
            TextFilter.listAsHTML.apply(to: "- one\n\n2. <two>\n  • three & more\nplain")
                == expected)
        #expect(TextFilter.listAsHTML.apply(to: " \n\n ") == "")
    }

    @Test func paragraphTagWrapsBlocksAndBreaksLines() {
        #expect(
            TextFilter.paragraphTag.apply(to: "a\nb\n\n\n c <d>\r\n")
                == "<p>a<br>b</p>\n<p>c &lt;d&gt;</p>")
        #expect(TextFilter.paragraphTag.apply(to: "\n\n") == "")
    }

    @Test func trimWhitespaceRemovesSurroundingSpacesAndLineBreaks() {
        #expect(TextFilter.trimWhitespace.apply(to: " \n\t a  b \r\n") == "a  b")
        #expect(TextFilter.trimWhitespace.apply(to: "   ") == "")
    }

    @Test func veryLongTextIsProcessedCompletely() {
        #expect(TextFilter.uppercase.apply(to: long).count == long.count)
        #expect(TextFilter.trimWhitespace.apply(to: long).count == long.count - 1)
        #expect(
            TextFilter.listAsHTML.apply(to: long).components(separatedBy: "<li>").count == 50_001)
        #expect(TextFilter.urlDecode.apply(to: TextFilter.urlEncode.apply(to: long)) == long)
    }

    @Test func chainAppliesFiltersInOrder() {
        #expect(
            FilterChain([.trimWhitespace, .uppercase, .urlEncode]).apply(to: "  a b ") == "A%20B")
        #expect(FilterChain([.urlEncode, .trimWhitespace]).apply(to: " a") == "%20a")
        #expect(FilterChain([]).apply(to: " x ") == " x ")
    }
}
