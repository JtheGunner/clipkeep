/// What `CodeLexer` needs to know about one language.
struct CodeSyntax: Sendable {
    /// A string opened by `open`. The longest opening of a language has to come first.
    struct Quote: Sendable {
        let open: [UInt16]
        let close: [UInt16]
        /// The unit that takes the following one literally, if the string has one.
        let escape: UInt16?
        /// Whether a doubled closing quote stands for one quote.
        let doubles: Bool
        /// Whether the string may run over line breaks; otherwise it ends with its line.
        let spansLines: Bool

        init(
            _ open: String, close: String? = nil, escape: String? = "\\", doubles: Bool = false,
            spansLines: Bool = false
        ) {
            self.open = Array(open.utf16)
            self.close = Array((close ?? open).utf16)
            self.escape = escape?.utf16.first
            self.doubles = doubles
            self.spansLines = spansLines
        }
    }

    /// The names that get the key colour: those followed by this separator.
    enum Keys: Sendable {
        case beforeColon
        case beforeEquals
    }

    var keywords: Set<String> = []
    var ignoresCase = false
    var lineComments: [[UInt16]] = []
    var blockComment: (open: [UInt16], close: [UInt16])?
    var nestsBlockComments = false
    var quotes: [Quote] = []
    /// `'x'` and `'\n'` are strings; any other apostrophe is not.
    var hasCharacterLiterals = false
    /// What may precede the `#` marks of a raw string such as `r#"…"#`.
    var rawStringPrefixes: [[UInt16]] = []
    /// Units that start a variable or annotation when a name follows.
    var sigils: Set<UInt16> = []
    /// `#include`, `#if` and the like are keywords.
    var hasHashDirectives = false
    /// `-Name` after a blank is a parameter.
    var hasDashParameters = false
    /// `-` belongs to a name.
    var hasDashedNames = false
    var keys: Keys?
    /// A line that starts with `[` is a section header.
    var hasSectionHeaders = false
    /// `=begin` and `=end` at the start of a line enclose a comment.
    var hasBeginEndComments = false

    var longestKeyword: Int { keywords.reduce(0) { Swift.max($0, $1.utf16.count) } }
}

extension CodeSyntax {
    private static func words(_ list: String) -> Set<String> {
        Set(list.split(separator: " ").map(String.init))
    }

    private static func cStyle(keywords: String) -> CodeSyntax {
        var syntax = CodeSyntax()
        syntax.keywords = words(keywords)
        syntax.lineComments = [Array("//".utf16)]
        syntax.blockComment = (Array("/*".utf16), Array("*/".utf16))
        return syntax
    }

    private static let scriptKeywords =
        "async await break case catch class const continue debugger default delete do else export "
        + "extends false finally for from function if import in instanceof let new null of return "
        + "static super switch this throw true try typeof undefined var void while with yield"

    static let javascript: CodeSyntax = {
        var syntax = cStyle(keywords: scriptKeywords)
        syntax.quotes = [Quote("\""), Quote("'"), Quote("`", spansLines: true)]
        syntax.sigils = [Char.at]
        return syntax
    }()

    static let typescript: CodeSyntax = {
        var syntax = javascript
        syntax.keywords.formUnion(
            words(
                "abstract any as boolean declare enum implements interface keyof namespace never "
                    + "number private protected public readonly satisfies string type unknown"))
        return syntax
    }()

    static let php: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "abstract array as break case catch class clone const continue declare default do "
                + "echo else elseif empty enum extends false final finally fn for foreach function "
                + "global if implements include instanceof interface isset list match namespace "
                + "new null print private protected public readonly require require_once return "
                + "static switch throw trait true try unset use var while yield")
        syntax.ignoresCase = true
        syntax.lineComments.append(Array("#".utf16))
        syntax.quotes = [Quote("\"", spansLines: true), Quote("'", spansLines: true)]
        syntax.sigils = [Char.dollar]
        return syntax
    }()

    static let python: CodeSyntax = {
        var syntax = CodeSyntax()
        syntax.keywords = words(
            "False None True and as assert async await break case class continue def del elif "
                + "else except finally for from global if import in is lambda match nonlocal not "
                + "or pass raise return try while with yield")
        syntax.lineComments = [Array("#".utf16)]
        syntax.quotes = [
            Quote("\"\"\"", spansLines: true), Quote("'''", spansLines: true), Quote("\""),
            Quote("'"),
        ]
        syntax.sigils = [Char.at]
        return syntax
    }()

    static let ruby: CodeSyntax = {
        var syntax = CodeSyntax()
        syntax.keywords = words(
            "BEGIN END alias and begin break case class def defined do else elsif end ensure false "
                + "for if in module next nil not or redo require require_relative rescue retry "
                + "return self super then true undef unless until when while yield")
        syntax.lineComments = [Array("#".utf16)]
        syntax.hasBeginEndComments = true
        syntax.quotes = [Quote("\"", spansLines: true), Quote("'", spansLines: true)]
        syntax.sigils = [Char.at, Char.dollar]
        return syntax
    }()

    static let powershell: CodeSyntax = {
        var syntax = CodeSyntax()
        syntax.keywords = words(
            "begin break catch class continue data do dynamicparam else elseif end enum exit "
                + "filter finally for foreach from function if in param process return switch "
                + "throw trap try until using while")
        syntax.ignoresCase = true
        syntax.lineComments = [Array("#".utf16)]
        syntax.blockComment = (Array("<#".utf16), Array("#>".utf16))
        syntax.quotes = [
            Quote("\"", escape: "`", doubles: true, spansLines: true),
            Quote("'", escape: nil, doubles: true, spansLines: true),
        ]
        syntax.sigils = [Char.dollar]
        syntax.hasDashParameters = true
        syntax.hasDashedNames = true
        return syntax
    }()

    static let go: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "break case chan const continue default defer else fallthrough false for func go "
                + "goto if import interface map nil package range return select struct switch true "
                + "type var")
        syntax.quotes = [Quote("\""), Quote("`", escape: nil, spansLines: true)]
        syntax.hasCharacterLiterals = true
        return syntax
    }()

    static let swift: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "Any Self actor any as associatedtype async await break case catch class continue "
                + "default defer deinit do else enum extension fallthrough false fileprivate for "
                + "func guard if import in init inout internal is let nil nonisolated open "
                + "operator private protocol public repeat rethrows return self some static struct "
                + "subscript super switch throw throws true try typealias var where while")
        syntax.nestsBlockComments = true
        syntax.quotes = [Quote("\"\"\"", spansLines: true), Quote("\"")]
        syntax.rawStringPrefixes = [[]]
        syntax.sigils = [Char.at]
        syntax.hasHashDirectives = true
        return syntax
    }()

    static let java: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "abstract assert boolean break byte case catch char class const continue default "
                + "do double else enum extends false final finally float for goto if implements "
                + "import instanceof int interface long native new null package permits private "
                + "protected public record return sealed short static strictfp super switch "
                + "synchronized this throw throws transient true try var void volatile while yield")
        syntax.quotes = [Quote("\"\"\"", spansLines: true), Quote("\"")]
        syntax.hasCharacterLiterals = true
        syntax.sigils = [Char.at]
        return syntax
    }()

    static let kotlin: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "abstract as break by catch class companion const constructor continue data do "
                + "else enum false final finally for fun if import in init interface internal is "
                + "lateinit null object open operator override package private protected public "
                + "return sealed super suspend this throw true try typealias val var when where "
                + "while")
        syntax.nestsBlockComments = true
        syntax.quotes = [Quote("\"\"\"", escape: nil, spansLines: true), Quote("\"")]
        syntax.hasCharacterLiterals = true
        syntax.sigils = [Char.at]
        return syntax
    }()

    private static let cKeywords =
        "auto break case char const continue default do double else enum extern float for goto if "
        + "inline int long register restrict return short signed sizeof static struct switch "
        + "typedef union unsigned void volatile while bool true false NULL"

    static let c: CodeSyntax = {
        var syntax = cStyle(keywords: cKeywords)
        syntax.quotes = [Quote("\"")]
        syntax.hasCharacterLiterals = true
        syntax.hasHashDirectives = true
        return syntax
    }()

    static let cpp: CodeSyntax = {
        var syntax = c
        syntax.keywords.formUnion(
            words(
                "alignas alignof catch class concept consteval constexpr constinit co_await "
                    + "co_return co_yield decltype delete explicit export final friend mutable "
                    + "namespace new noexcept nullptr operator override private protected public "
                    + "requires static_assert static_cast dynamic_cast reinterpret_cast "
                    + "const_cast template this thread_local throw try typeid typename using "
                    + "virtual"))
        return syntax
    }()

    static let csharp: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "abstract as async await base bool break byte case catch char checked class const "
                + "continue decimal default delegate do double else enum event explicit extern "
                + "false finally fixed float for foreach get goto if implicit in init int "
                + "interface internal is lock long namespace new null object operator out "
                + "override params private protected public readonly record ref return sbyte "
                + "sealed set short sizeof stackalloc static string struct switch this throw true "
                + "try typeof uint ulong unchecked unsafe ushort using var virtual void volatile "
                + "when where while yield")
        syntax.quotes = [
            Quote("$@\"", close: "\"", escape: nil, doubles: true, spansLines: true),
            Quote("@$\"", close: "\"", escape: nil, doubles: true, spansLines: true),
            Quote("@\"", close: "\"", escape: nil, doubles: true, spansLines: true),
            Quote("\"\"\"", escape: nil, spansLines: true),
            Quote("\""),
        ]
        syntax.hasCharacterLiterals = true
        syntax.hasHashDirectives = true
        return syntax
    }()

    static let rust: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "Self as async await break const continue crate dyn else enum extern false fn for "
                + "if impl in let loop match mod move mut pub ref return self static struct super "
                + "trait true type unsafe use where while")
        syntax.nestsBlockComments = true
        syntax.quotes = [Quote("\"", spansLines: true)]
        syntax.hasCharacterLiterals = true
        syntax.rawStringPrefixes = [Array("r".utf16), Array("br".utf16)]
        return syntax
    }()

    static let json: CodeSyntax = {
        // Comments are not JSON, but common in configuration files.
        var syntax = cStyle(keywords: "true false null")
        syntax.quotes = [Quote("\"")]
        syntax.keys = .beforeColon
        return syntax
    }()

    static let hcl: CodeSyntax = {
        var syntax = cStyle(
            keywords:
                "data dynamic else endfor endif false for if in locals module null output provider "
                + "resource terraform true variable")
        syntax.lineComments.append(Array("#".utf16))
        syntax.quotes = [Quote("\"")]
        syntax.hasDashedNames = true
        syntax.keys = .beforeEquals
        return syntax
    }()

    static let toml: CodeSyntax = {
        var syntax = CodeSyntax()
        syntax.keywords = words("true false inf nan")
        syntax.lineComments = [Array("#".utf16)]
        syntax.quotes = [
            Quote("\"\"\"", spansLines: true), Quote("'''", escape: nil, spansLines: true),
            Quote("\""), Quote("'", escape: nil),
        ]
        syntax.hasDashedNames = true
        syntax.keys = .beforeEquals
        syntax.hasSectionHeaders = true
        return syntax
    }()
}
