import Foundation

/// Turns HTML and RTF into the text a person would read, in several ways, so the secret check
/// sees a token however the markup splits or encodes it. The functions are lossy on purpose;
/// they feed a detector and never reach the pasteboard.
enum MarkupText {
    private static let tagPattern = try! NSRegularExpression(pattern: #"<[^>]*>"#)
    private static let entityPattern = try! NSRegularExpression(
        pattern: #"&(?:#([0-9]{1,7});?|#[xX]([0-9a-fA-F]{1,6});?|([A-Za-z][A-Za-z0-9]{1,31});)"#)
    private static let commentPattern = try! NSRegularExpression(
        pattern: #"<!--(.*?)-->"#, options: [.dotMatchesLineSeparators])

    /// Every named entity that stands for an ASCII character. Any other name stands for a
    /// non-ASCII character, which cannot be part of an ASCII token and is replaced by U+FFFD.
    private static let asciiEntities: [String: String] = [
        "Tab": "\t", "NewLine": "\n", "excl": "!", "quot": "\"", "QUOT": "\"", "num": "#",
        "dollar": "$", "percnt": "%", "amp": "&", "AMP": "&", "apos": "'", "lpar": "(",
        "rpar": ")", "ast": "*", "midast": "*", "plus": "+", "comma": ",", "period": ".",
        "sol": "/", "colon": ":", "semi": ";", "lt": "<", "LT": "<", "equals": "=", "gt": ">",
        "GT": ">", "quest": "?", "commat": "@", "lsqb": "[", "lbrack": "[", "bsol": "\\",
        "rsqb": "]", "rbrack": "]", "Hat": "^", "lowbar": "_", "UnderBar": "_", "grave": "`",
        "DiacriticalGrave": "`", "lcub": "{", "lbrace": "{", "verbar": "|", "vert": "|",
        "VerticalLine": "|", "rcub": "}", "rbrace": "}", "nbsp": " ",
    ]

    /// The text with every numeric, hexadecimal and named entity replaced by its character.
    static func decodingEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let whole = NSRange(text.startIndex..., in: text)
        var result = ""
        var position = text.startIndex
        for match in entityPattern.matches(in: text, range: whole) {
            guard let range = Range(match.range, in: text) else { continue }
            result += text[position..<range.lowerBound]
            result += replacement(for: match, in: text)
            position = range.upperBound
        }
        result += text[position...]
        return result
    }

    private static func replacement(for match: NSTextCheckingResult, in text: String) -> String {
        func group(_ index: Int) -> String? {
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
        let code: UInt32?
        if let decimal = group(1) {
            code = UInt32(decimal)
        } else if let hex = group(2) {
            code = UInt32(hex, radix: 16)
        } else if let name = group(3) {
            return asciiEntities[name] ?? "\u{FFFD}"
        } else {
            code = nil
        }
        return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "\u{FFFD}"
    }

    /// The bodies of the HTML comments, which no tag-stripped variant keeps.
    static func commentBodies(_ text: String) -> String {
        let whole = NSRange(text.startIndex..., in: text)
        return commentPattern.matches(in: text, range: whole).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }.joined(separator: "\n")
    }

    /// The text with every tag replaced by `separator`.
    static func removingTags(_ text: String, separator: String) -> String {
        tagPattern.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text),
            withTemplate: NSRegularExpression.escapedTemplate(for: separator))
    }

    /// The plain text of RTF source with its escapes decoded: `\'hh` and `\uN` become their
    /// characters, raw line breaks (RTF writers wrap long lines) vanish, `\par` and `\line`
    /// become line breaks. Hidden text and destinations stay; a secret there is still a secret.
    static func plainText(ofRTF source: String) -> String {
        let characters = Array(source.unicodeScalars)
        var result = String.UnicodeScalarView()
        var index = 0
        // `\ucN` sets how many characters follow a `\uN` as its fallback; the default is one.
        var fallbackLength = 1
        func isLetter(_ scalar: Unicode.Scalar) -> Bool {
            (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
        }
        func isDigit(_ scalar: Unicode.Scalar) -> Bool { scalar.value >= 48 && scalar.value <= 57 }
        while index < characters.count {
            let scalar = characters[index]
            index += 1
            switch scalar {
            case "{", "}", "\n", "\r":
                continue
            case "\\":
                guard index < characters.count else { break }
                let next = characters[index]
                index += 1
                if next == "'" {
                    let hex = String(
                        String.UnicodeScalarView(
                            characters[index..<min(index + 2, characters.count)]))
                    index = min(index + 2, characters.count)
                    if let value = UInt8(hex, radix: 16), value < 0x80 {
                        result.append(Unicode.Scalar(value))
                    } else {
                        result.append("\u{FFFD}")
                    }
                } else if isLetter(next) {
                    var word = String(next)
                    while index < characters.count, isLetter(characters[index]) {
                        word.unicodeScalars.append(characters[index])
                        index += 1
                    }
                    var number = ""
                    if index < characters.count, characters[index] == "-" {
                        number = "-"
                        index += 1
                    }
                    while index < characters.count, isDigit(characters[index]) {
                        number.unicodeScalars.append(characters[index])
                        index += 1
                    }
                    if index < characters.count, characters[index] == " " { index += 1 }
                    switch word {
                    case "par", "line": result.append("\n")
                    case "tab": result.append("\t")
                    case "uc":
                        // Clamped to the source length: a huge value must not overflow the
                        // index arithmetic below.
                        fallbackLength = min(max(Int(number) ?? 1, 0), characters.count)
                    case "u":
                        if let value = Int32(number) {
                            let code = value < 0 ? Int(value) + 65_536 : Int(value)
                            // RTF stores values above 32767 as negative 16-bit numbers; anything
                            // outside that range is no character.
                            result.append(
                                UInt32(exactly: code).flatMap(Unicode.Scalar.init) ?? "\u{FFFD}")
                        }
                        // The fallback characters after `\uN` (usually "?") are not text.
                        index = min(index + fallbackLength, characters.count)
                    default: break
                    }
                } else {
                    switch next {
                    case "~": result.append(" ")
                    case "_": result.append("-")
                    case "\\", "{", "}": result.append(next)
                    case "\n", "\r": result.append("\n")
                    default: break
                    }
                }
            default:
                result.append(scalar)
            }
        }
        return String(result)
    }

    /// What the system's own RTF reader shows, or nil when it cannot read the data. The HTML
    /// importer is never used: it is built on WebKit and can load resources.
    static func systemText(ofRTF data: Data) -> String? {
        (try? NSAttributedString(
            data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil))?.string
    }
}
