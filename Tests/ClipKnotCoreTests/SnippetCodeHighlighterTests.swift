import Foundation
import Testing

@testable import ClipKnotCore

private struct Sample: Sendable, CustomTestStringConvertible {
    let language: SnippetLanguage
    let text: String
    let expected: [(String, SnippetTokenKind)]

    init(_ language: SnippetLanguage, _ text: String, _ expected: [(String, SnippetTokenKind)]) {
        self.language = language
        self.text = text
        self.expected = expected
    }

    var testDescription: String { "\(language.rawValue): \(text.prefix(30))" }
}

private let scriptSamples: [Sample] = [
    Sample(
        .javascript, "const a = 'x' + 42 // c\n/* d */ `t\n${a}`",
        [
            ("const", .keyword), ("'x'", .string), ("42", .number), ("// c", .comment),
            ("/* d */", .comment), ("`t\n${a}`", .string), ("+", .op),
        ]),
    Sample(
        .typescript, "interface A { b: string }",
        [("interface", .keyword), ("string", .keyword), ("{", .punctuation)]),
    Sample(
        .php, "<?php\nFOREACH ($items as $item) { echo \"a\"; } # c",
        [
            ("FOREACH", .keyword), ("$items", .variable), ("echo", .keyword), ("\"a\"", .string),
            ("# c", .comment),
        ]),
    Sample(
        .python, "@cached\ndef f(x):\n    \"\"\"Doc\n    \"here\"\"\"\n    return None  # c",
        [
            ("@cached", .variable), ("def", .keyword), ("\"\"\"Doc\n    \"here\"\"\"", .string),
            ("return", .keyword), ("None", .keyword), ("# c", .comment),
        ]),
    Sample(
        .ruby, "=begin\nx\n=end\ndef f\n  @a = 'b' # c\nend",
        [
            ("=begin\nx\n=end", .comment), ("def", .keyword), ("@a", .variable), ("'b'", .string),
            ("# c", .comment), ("end", .keyword),
        ]),
    Sample(
        .powershell, "<# a #>\nForEach ($f in Get-ChildItem -Recurse) { 'x' } # c",
        [
            ("<# a #>", .comment), ("ForEach", .keyword), ("$f", .variable),
            ("-Recurse", .variable), ("'x'", .string), ("# c", .comment),
        ]),
]

private let compiledSamples: [Sample] = [
    Sample(
        .go, "func main() { s := `a\nb` // c\n}",
        [("func", .keyword), ("`a\nb`", .string), ("// c", .comment)]),
    Sample(
        .swift, "/* a /* b */ c */ let s = #\"q \"x\" q\"# // d",
        [
            ("/* a /* b */ c */", .comment), ("let", .keyword), ("#\"q \"x\" q\"#", .string),
            ("// d", .comment),
        ]),
    Sample(
        .java, "@Override public int f() { return 'a'; }",
        [
            ("@Override", .variable), ("public", .keyword), ("return", .keyword),
            ("'a'", .string),
        ]),
    Sample(
        .kotlin, "val s = \"\"\"a \"b\" c\"\"\" // d",
        [("val", .keyword), ("\"\"\"a \"b\" c\"\"\"", .string), ("// d", .comment)]),
    Sample(
        .c, "#include <stdio.h>\nint x = 7; /* c */",
        [("#include", .keyword), ("int", .keyword), ("7", .number), ("/* c */", .comment)]),
    Sample(
        .cpp, "template <class T> auto f() -> T { return nullptr; }",
        [("template", .keyword), ("auto", .keyword), ("nullptr", .keyword)]),
    Sample(
        .csharp, "var p = @\"c:\\\"\"x\"; // d",
        [("var", .keyword), ("@\"c:\\\"\"x\"", .string), ("// d", .comment)]),
    Sample(
        .rust, "fn f<'a>(s: &'a str) -> char { let r = r#\"a\"b\"#; 'x' }",
        [("fn", .keyword), ("let", .keyword), ("r#\"a\"b\"#", .string), ("'x'", .string)]),
]

private let dataSamples: [Sample] = [
    Sample(
        .json, "{\"a\": \"b\", \"n\": 12, \"t\": true}",
        [
            ("\"a\"", .key), ("\"b\"", .string), ("\"n\"", .key), ("12", .number),
            ("true", .keyword), (",", .punctuation),
        ]),
    Sample(
        .hcl, "resource \"aws_s3_bucket\" \"logs\" {\n  count = 2 # c\n}",
        [
            ("resource", .keyword), ("\"logs\"", .string), ("count", .key), ("2", .number),
            ("# c", .comment),
        ]),
    Sample(
        .toml, "[server]\nport = 80 # c\nname = \"\"\"a\nb\"\"\"\non = true",
        [
            ("[server]", .keyword), ("port", .key), ("80", .number), ("# c", .comment),
            ("name", .key), ("\"\"\"a\nb\"\"\"", .string), ("true", .keyword),
        ]),
    Sample(
        .ini, "; c\n[core]\nname = it's here\nsize=10",
        [
            ("; c", .comment), ("[core]", .keyword), ("name", .key), ("size", .key),
            ("10", .number),
        ]),
    Sample(
        .dockerfile,
        "# c\nFROM node:20 AS build\nCOPY --from=a $SRC \"/app\"\nrun echo \\\n  from",
        [
            ("# c", .comment), ("FROM", .keyword), ("AS", .keyword), ("COPY", .keyword),
            ("--from", .variable), ("$SRC", .variable), ("\"/app\"", .string), ("run", .keyword),
        ]),
]

private let markupSamples: [Sample] = [
    Sample(
        .html, "<!-- c --><!DOCTYPE html><a href=\"/x\" hidden>it's &amp;</a>",
        [
            ("<!-- c -->", .comment), ("<!DOCTYPE html>", .keyword), ("a", .keyword),
            ("href", .key), ("\"/x\"", .string), ("hidden", .key), ("&amp;", .variable),
        ]),
    Sample(
        .html, "<script>if (a<b) {}</script><p>", [("script", .keyword), ("p", .keyword)]),
    Sample(
        .xml, "<?xml version='1.0'?><n:a><![CDATA[<b>]]></n:a>",
        [
            ("xml", .keyword), ("version", .key), ("'1.0'", .string), ("n:a", .keyword),
            ("<![CDATA[<b>]]>", .string),
        ]),
    Sample(
        .css, "/* c */\na:hover { color: #fff; margin: 10px !important }\n@media print {}",
        [
            ("/* c */", .comment), ("a", .keyword), ("color", .key), ("#fff", .number),
            ("margin", .key), ("10px", .number), ("!important", .keyword), ("@media", .keyword),
        ]),
    Sample(
        .scss,
        "$gap: 4px; // c\n.card { .title { padding: $gap; } background: url(http://x/y) }",
        [
            ("$gap", .variable), ("4px", .number), ("// c", .comment), (".card", .variable),
            (".title", .variable), ("padding", .key), ("background", .key),
        ]),
    Sample(
        .markdown, "# Title\n> quote\n- see `ls` and [docs](http://x)\n```\ncode\n```",
        [
            ("# Title", .keyword), ("> quote", .comment), ("-", .punctuation), ("`ls`", .string),
            ("docs", .key), ("http://x", .variable), ("code", .string),
        ]),
]

private let allSamples = scriptSamples + compiledSamples + dataSamples + markupSamples

/// The colouring of the languages beyond shell, SQL and YAML.
@Suite struct SnippetCodeHighlighterTests {
    private func tokens(_ text: String, _ language: SnippetLanguage) -> [(String, SnippetTokenKind)]
    {
        let utf16 = text as NSString
        return SnippetHighlighter.tokens(in: text, language: language).map {
            (utf16.substring(with: $0.range), $0.kind)
        }
    }

    @Test(arguments: allSamples)
    fileprivate func colorsTheConstructs(sample: Sample) {
        let found = tokens(sample.text, sample.language)
        for (piece, kind) in sample.expected {
            #expect(
                found.contains { $0.0 == piece && $0.1 == kind },
                "\(piece) as \(kind) in \(found)")
        }
    }

    @Test func everyLanguageButPlainTextHasASample() {
        let covered = Set(allSamples.map(\.language)).union([.shell, .sql, .yaml])
        #expect(covered == Set(SnippetLanguage.allCases).subtracting([.plaintext]))
    }

    @Test func plainTextStaysUncoloured() {
        #expect(tokens("select \"a\" # 1 // <b>", .plaintext).isEmpty)
    }

    @Test func rawTextAndLifetimesDoNotStartAString() {
        #expect(!tokens("<script>x = \"<a b='1'>\"</script>", .html).contains { $0.1 == .string })
        #expect(!tokens("fn f<'a, 'b>()", .rust).contains { $0.1 == .string })
        #expect(!tokens("name = it's here", .ini).contains { $0.1 == .string })
        #expect(!tokens("it's `fine`", .markdown).contains { $0.0.hasPrefix("'") })
    }

    @Test func aLineStringDoesNotSwallowTheNextLine() {
        let found = tokens("x = /\"/\nconst y", .javascript)
        #expect(found.contains { $0.0 == "const" && $0.1 == .keyword })
    }

    /// One closer far behind many openers must not be searched for once per opener.
    @Test(.serialized, arguments: ["](", "\"a\" ", "/* ", "a: "])
    func aCloserAtTheEndOfOneLongLineStaysLinear(piece: String) {
        let length = SnippetHighlighter.maximumUTF16Length
        let text = String(repeating: piece, count: length / piece.utf8.count) + ")*/{"
        for language in SnippetLanguage.allCases {
            let start = Date()
            _ = SnippetHighlighter.scan(text, language: language)
            #expect(
                Date().timeIntervalSince(start) < PerformanceBudget.limit(1.0),
                "\(language.rawValue)")
        }
    }

    /// Openers that are never closed, repeated: a lexer that searches again from every one of
    /// them is quadratic and takes minutes here.
    @Test(
        .serialized,
        arguments: [
            "/*", "<!--", "<![CDATA[", "<a ", "<a b=\"", "<script>", "</", "&", "\"\"\"", "'''",
            "r#", "#", "#\"", "@\"", "$\"", "<#", "=begin\n", "`", "``` `` `", "[", "](", "[](",
            "{", "a{", "a:", "a: ", "--", "-", "$", "${", "#{", "@", "'", "'a ", "\\", "\"\\",
            "<<", "[a]\n", "= ", "\"a\" ", "😀",
        ])
    func repeatedOpenersStayLinear(piece: String) {
        let text = String(repeating: piece, count: 65_536 / piece.utf8.count)
        for language in SnippetLanguage.allCases {
            let start = Date()
            let tokens = SnippetHighlighter.scan(text, language: language)
            #expect(
                Date().timeIntervalSince(start) < PerformanceBudget.limit(1.0),
                "\(language.rawValue)")
            var previousEnd = 0
            var isOrdered = true
            for token in tokens {
                isOrdered = isOrdered && token.range.location >= previousEnd
                isOrdered = isOrdered && token.range.length > 0
                previousEnd = NSMaxRange(token.range)
            }
            #expect(isOrdered && previousEnd <= text.utf16.count, "\(language.rawValue)")
        }
    }
}
