/// Rules for credentials that no key names: their position in a URL, command or statement marks
/// them. Each captures the value only. Where a form allows several ways of quoting, each has its
/// own capture group and the unquoted one comes last.
///
/// Quantifiers are bounded, and a command is only searched up to the next command of its name, so
/// text full of near misses stays linear.
extension SecretDetector {
    static let credentialFormRules: [Rule] = [
        // A URL that stands on its own, at the start of a line or behind `=`, `:` or a quote, may
        // hold `; & |` in its password. Elsewhere, as an argument of a command, these end it.
        urlRule(excluded: #"\s/"'<>`"#, standingAlone: true),
        urlRule(excluded: #"\s/"'<>`;&|"#, standingAlone: false),
        Rule(
            kind: .keyValueSecret, confidence: .medium,
            pattern: command("curl", names: "curl")
                // -u, also behind flags without an argument (-sSu), and --user.
                + #"(?:-[sSkvLfgiIN#]{0,6}?u(?:"# + space + #")?+|--user(?:=|"# + space + #"))"#
                + curlCredentials,
            groups: [1, 2, 3, 4, 5, 6], check: .position, trimsLastGroup: true,
            requiredLiterals: [["curl"]]),
        Rule(
            kind: .keyValueSecret, confidence: .medium,
            pattern: command(
                "(?:mysql|mariadb|mysqldump|mysqladmin|mysqlimport)",
                names: "(?:mysql|mariadb|mysqldump|mysqladmin|mysqlimport)")
                + "-p" + shellValue,
            groups: [1, 2, 3], check: .mysqlPassword, trimsLastGroup: true,
            requiredLiterals: [["mysql", "mariadb"]]),
        Rule(
            kind: .keyValueSecret, confidence: .medium,
            // Only sshpass's own options may stand before -p: a later -p belongs to the
            // command it runs.
            pattern: #"(?<![A-Za-z0-9_.\-])sshpass(?:\.exe)?"# + space
                + #"(?:(?:-[vhV]{1,3}|-P(?:"# + space + ")?+" + promptValue + ")" + space
                + #"){0,4}+-[vhV]{0,3}p(?:"# + space + ")?+" + shellValue,
            groups: [1, 2, 3], check: .position, trimsLastGroup: true,
            requiredLiterals: [["sshpass"]]),
        Rule(
            kind: .keyValueSecret, confidence: .medium,
            pattern: #"(?<![A-Za-z0-9_\-])--password"# + space
                // A quote followed by a space closes a string in code: "--password " + value.
                + #"(?:"(?!\s)((?:[^"\\\r\n]|\\.){1,512})"|'(?!\s)([^'\r\n]{1,512})'|"#
                + unquotedValue + ")",
            groups: [1, 2, 3], check: .passwordOption, trimsLastGroup: true,
            requiredLiterals: [["--password"]]),
        Rule(
            kind: .keyValueSecret, confidence: .medium,
            pattern: #"(?i)(?<![A-Za-z0-9_])identified\s{1,16}by\s{1,16}"#
                + #"(?:'((?:[^'\\\r\n]|''|\\.){1,512})'|"((?:[^"\\\r\n]|""|\\.){1,512})")"#,
            groups: [1, 2], check: .position,
            // Not all of "identified": ignoring case, `fi` also matches the ligature "ﬁ".
            requiredLiterals: [["dent"]]),
    ]

    /// A value with spaces in quotes behind a key. It applies only where the key/value rule did
    /// not already match the start of the value.
    static let quotedPhraseRule = Rule(
        kind: .keyValueSecret, confidence: .medium,
        // A closing quote is not followed by a word; otherwise it is the opening quote of the
        // next string, as in `echo "Password: "; echo "…"`.
        pattern: keywordAssignmentPattern
            + #"(?:""# + authorizationSchemePattern
            + #"(?!\s)((?:[^"\\\r\n]|\\.){\#(minimumValueLength),\#(maximumValueLength)})""#
            + #"|'"# + authorizationSchemePattern
            + #"(?!\s)([^'\r\n]{\#(minimumValueLength),\#(maximumValueLength)})')"#
            + #"(?![A-Za-z0-9_$])"#,
        groups: [1, 2], check: .quotedPhrase,
        // Punctuation only: ignoring case, the key words also match letters outside ASCII.
        requiredLiterals: [[":", "="], ["\"", "'"]])

    /// Blank space between arguments, line continuations included.
    private static let space = #"(?:[ \t]|\\\r?\n){1,16}+"#

    /// The prompt text `sshpass -P` waits for.
    private static let promptValue = #"(?:"[^"\r\n]{0,128}"|'[^'\r\n]{0,128}'|[^\s"']{1,128})"#

    private static let unquotedValue = #"((?:[^\s"'`;&|<>\\]|\\[^\r\n]){1,512}+)"#
    /// A value in double quotes, in single quotes or unquoted.
    private static let shellValue =
        #"(?:"((?:[^"\\\r\n]|\\.){1,512})"|'([^'\r\n]{1,512})'|"# + unquotedValue + ")"

    /// `user:password`, quoted as a whole, with a quoted password or unquoted. The user may be
    /// empty.
    private static let curlCredentials =
        #"(?:"[^":\r\n]{0,128}:((?:[^"\\\r\n]|\\.){1,512})""#
        + #"|'[^':\r\n]{0,128}:([^'\r\n]{1,512})'"#
        + #"|[^\s:"'`;&|<>]{0,128}:(?:"((?:[^"\\\r\n]|\\.){1,512})"|'([^'\r\n]{1,512})'|"#
        + #""((?:[^"\\\r\n]|\\.){1,512})|"# + unquotedValue + "))"

    /// `scheme://[user]:password@host`. The password reaches the last `@` before the host; one
    /// behind a `?` or `#` that follows an `@` belongs to the query.
    private static func urlRule(excluded: String, standingAlone: Bool) -> Rule {
        let scheme = #"[A-Za-z][A-Za-z0-9+.\-]{0,31}://"#
        // Looked behind only once `://` was found: at every position of a long text it would
        // cost several times the rest of the scan.
        let position = standingAlone ? #"(?<=(?:\A|[\r\n="':])[ \t]{0,16}"# + scheme + ")" : ""
        return Rule(
            kind: .keyValueSecret, confidence: .medium,
            pattern: #"(?<![A-Za-z0-9+.\-])"# + scheme + position
                + #"[^\s/?#:\[\]"'<>`;&|]{0,256}+:"#
                + "([^\(excluded)@]{0,512}(?:@[^\(excluded)@?#]{0,128}(?=@)){0,4}+)"
                // `image:tag@sha256:…` names a digest, not a host.
                + #"@(?!sha\d{3}:)(?=[^\s/@"'])"#,
            groups: [1], check: .urlPassword, requiredLiterals: [["://"]])
    }

    /// The command name and its arguments up to the option that follows. The arguments stay within
    /// one command: no line break without `\`, no `; & |` outside quotes. They also stop at the
    /// next command of the same name, which is searched on its own.
    private static func command(_ name: String, names: String) -> String {
        #"(?<![A-Za-z0-9_.\-])"# + name + #"(?:\.exe)?(?=[ \t]|\\\r?\n)"#
            + #"(?:[ \t]{1,64}+|\\\r?\n|\\[^\r\n]|[0-9]?+>&[0-9\-]"#
            + #"|(?!"# + names + #"[ \t])[^\s;&|"'\\>]{1,512}+|>(?!&)"#
            + #"|"(?:[^"\\]|\\[\s\S]){0,1024}+"|'[^']{0,1024}+'){0,256}?"#
            + #"(?<=\s)"#
    }
}
