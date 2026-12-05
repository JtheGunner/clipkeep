import Foundation
import Testing

@testable import ClipKnotCore

/// Fake credentials are assembled at runtime so no secret-shaped literal sits in the repository.
private enum Fake {
    /// Short and without digits: only the position it stands in marks it as a secret.
    static let short = "zq" + "vkw"
    static let mixed = "Qx7" + "KpMmZw"
    static let symbols = "Qx7!" + "Kp#Mm:Zw"
    static let phrase = "correct " + "Hj4Dfg" + " horse"
}

/// A text and the part of it the detector has to match, no more and no less.
private struct Form: Sendable, CustomTestStringConvertible {
    let text: String
    let value: String

    init(_ prefix: String, _ value: String, _ suffix: String = "") {
        text = prefix + value + suffix
        self.value = value
    }

    var testDescription: String { text }
}

private let urlForms: [Form] = [
    Form("postgres://admin:", Fake.short, "@db.local/app"),
    Form("redis://:", Fake.mixed, "@cache:6379/0"),
    Form("mongodb+srv://app:", Fake.symbols, "@cluster.example.net"),
    Form("jdbc:mysql://root:", Fake.mixed, "@127.0.0.1:3306/db"),
    Form("DATABASE_URL=postgres://admin:", Fake.short, "@db.local/app"),
    Form("git clone https://x-access-token:", Fake.mixed, "@github.com/org/repo.git"),
    Form("amqp://guest:", "p@" + Fake.short, "@broker"),
    Form("ftp://me@example.com:", Fake.short, "@files.example.com"),
    Form("psql 'postgres://admin:", "a&b;" + Fake.short, "@db/app'"),
    Form("postgres://admin:", "ab#c?" + Fake.short, "@db/app"),
    Form("https://admin:", Fake.short, "@<host>/path"),
]

private let curlForms: [Form] = [
    Form("curl -u admin:", Fake.short, " https://example.com"),
    Form("curl --user admin:", Fake.symbols),
    Form("curl --user=admin:", Fake.mixed, " url"),
    Form("curl -uadmin:", Fake.mixed, " url"),
    Form("curl -sSu admin:", Fake.mixed, " url"),
    Form("curl -u :", Fake.short, " url"),
    Form("curl -u \"admin:", Fake.phrase, "\" url"),
    Form("curl -u 'admin:", "a;b|" + Fake.short, "' url"),
    Form("curl --user=\"admin:", Fake.short, "\""),
    Form("curl -u admin:\"", Fake.phrase, "\" url"),
    Form("curl -u\"admin:", Fake.short, "\" url"),
    Form("curl -X POST \\\n  -H 'Accept: a; b' \\\n  -u admin:", Fake.short, " \\\n  url"),
    Form("curl -u \\\n  admin:", Fake.short),
    Form("curl \"https://example.com/?a=1&b=2\" -u admin:", Fake.short),
    Form("curl -d '{\n \"a\": 1\n}' -u admin:", Fake.short),
    Form("curl url 2>&1 -u admin:", Fake.short),
    Form("echo $(curl -u admin:", Fake.short, ")"),
    Form("/usr/bin/curl -u admin:", Fake.short, "; echo done"),
]

private let mysqlForms: [Form] = [
    Form("mysql -u root -p", Fake.short, " app"),
    Form("mariadb -p", Fake.mixed),
    Form("mysqldump -h db -p", Fake.symbols, " app > dump.sql"),
    Form("mysqladmin -p", Fake.short, " status"),
    Form("mysqlimport -p", Fake.short, " app data.txt"),
    Form("mysql -p'", Fake.phrase, "' app"),
    Form("mysql -p\"", "a;b " + Fake.short, "\" app"),
    Form("mysql -uroot \\\n  -p", Fake.short, " app"),
    Form("sudo mysql -p", "ab\\;" + Fake.short),
]

private let sshpassForms: [Form] = [
    Form("sshpass -p ", Fake.short, " ssh user@host"),
    Form("sshpass -p", Fake.mixed, " ssh user@host"),
    Form("sshpass -p '", Fake.phrase, "' ssh -p 22 host"),
    Form("sshpass -p \"", Fake.symbols, "\" scp a host:b"),
    Form("sshpass -v -p ", Fake.short, " ssh host"),
    Form("sshpass -P 'assphrase' -p ", Fake.short, " ssh host"),
    Form("sshpass \\\n  -p ", Fake.short),
]

private let passwordOptionForms: [Form] = [
    Form("tool login --password ", Fake.mixed),
    Form("tool --password ", Fake.symbols, " --verbose"),
    Form("tool --password \"", Fake.phrase, "\""),
    Form("tool --password '", Fake.mixed, "'"),
    Form("tool --password \\\n  ", Fake.mixed),
    Form("tool --password ", Fake.mixed, "; echo done"),
]

private let sqlForms: [Form] = [
    Form("CREATE USER app IDENTIFIED BY '", Fake.short, "';"),
    Form("alter user app identified by \"", Fake.mixed, "\""),
    Form("GRANT ALL ON *.* TO app Identified By '", Fake.phrase, "';"),
    Form("SET x IDENTIFIED BY '", Fake.short + "''s " + Fake.short, "';"),
    Form("CREATE USER app IDENTIFIED\n  BY '", Fake.short, "'"),
]

private let keyForms: [Form] = [
    Form("password: ", "Ab3(x)" + "Yz9kq"),
    Form("DB_PASSWORD=", "Xk9)" + "mP2vLq"),
    Form("password: ", "ab(cd)" + "Ef9gh"),
    Form("password: \"", Fake.phrase, "\""),
    Form("PASSWORD='", "abc " + "defgh1234", "'"),
    Form("{\"password\": \"", "my pass " + "w0rd!x", "\"}"),
    Form("password = \"", "open " + "se$ame now", "\""),
    Form("\"Authorization\": \"Bearer ", "abc " + Fake.mixed, "\""),
    Form("password: ", "password" + "1234X"),
    Form("password: ", "null" + "X9!abcd"),
    Form("token=", "changeme" + "2024X"),
    Form("api_key: ", "<VALUE>" + "Rest9abc"),
    Form("secret=", "$Ab3Cd" + "9Ef7Gh"),
    Form("secret=", "${VAR}" + "Rest9abc"),
]

private let positionPlaceholders = [
    "changeme", "password", "PASSWORD", "null", "none", "example", "your_db_password",
    "${DB_PASS}", "{{pw}}", "{{ pw }}", "$DB_PASSWORD", "$db_password", "$(cat file)",
    "***", "xxx", "XXXXXXXX", "...", "${DB_PASS:-}", "changeme.",
]

private let positions: [(prefix: String, suffix: String)] = [
    ("postgres://user:", "@h/db"),
    ("curl -u user:", " url"),
    ("curl -u \"user:", "\" url"),
    ("mysql -p", " app"),
    ("mysql -p\"", "\" app"),
    ("sshpass -p ", " ssh host"),
    ("sshpass -p \"", "\" ssh host"),
    ("CREATE USER a IDENTIFIED BY '", "';"),
]

private let urlNegatives = [
    "https://host:8080/a@b",
    "https://host:8080?mail=a@b",
    "https://example.com:443#team@b",
    "ssh://git@host:22/x",
    "git@host:org/repo",
    "http://[::1]:8080/a@b",
    "postgres://user:${DB_PASS}@h",
    "https://user:<password>@h",
    "https://x-access-token:${GITHUB_TOKEN}@github.com/org/repo.git",
    "https://x-access-token:$GITHUB_TOKEN@github.com/org/repo.git",
    "https://x-token-auth:<token>@bitbucket.org/org/repo.git",
    "https://user@example.com/a:b",
    "mailto:someone@example.com",
]

private let commandNegatives = [
    "curl -u admin",
    "curl -u admin https://example.com",
    "docker run -u 1000:1000 image",
    "curl url | docker run -u 1000:1000 image",
    "curl url && docker run -u 1000:1000 image",
    "curl url; docker run -u 1000:1000 image",
    "curl url\ndocker run -u 1000:1000 image",
    "curl -H 'x: -u a:b' url",
    "curl -u user:<password> url",
    "libcurl -u 1000:1000",
    "mysql -p dbname",
    "mysql -P3306 -h db",
    "mkdir -p dir",
    "ssh -p22 host",
    "mysql -e 'select 1' | mkdir -pv dir",
    "docker run --name mysql -p3306:3306 mysql:8",
    "mysql -p",
    "sshpass -e ssh host",
    "sshpass -e ssh -p 22 host",
    "sshpass -f file ssh -p22 host",
    "sshpass -p \"$SSHPASS\" ssh host",
    "sshpass -p <password> ssh host",
]

private let passwordOptionNegatives = [
    "docker login --password-stdin",
    "tool --password --verbose",
    "tool --password -Abc12345x",
    "tool --password STRING",
    "use --password to set it",
    "the --password authentication is required",
    "tool --password \"$DB_PASSWORD\"",
    "tool --password <your password>",
    "tool --password $(cat /run/secrets/pw)",
    "args = \"--password \" + value1 + \" now\"",
    "tool --db-password " + Fake.mixed,
]

private let sqlNegatives = [
    "the user is identified by the server",
    "IDENTIFIED BY '<password>'",
    "identified by \"changeme\"",
    "IDENTIFIED BY ''",
]

private let keyNegatives = [
    "token = request.headers.get(\"Authorization\")",
    "let secret = KeychainSecretStore()",
    "let secret = KeychainStore<String>()",
    "token = this.config?.token(for9).value",
    "token = $this->config->getToken();",
    "token = (user.token2 ?? fallback)",
    "token = \\(accessToken)&x",
    "token: getToken(1)}",
    "try client.login(password: masterPassword)",
    "let x = Session(token: refreshToken2).start()",
    "run(Client(secret: config.clientSecret))",
    "`Parker(secret: SecretDetector())`",
    "send([\"password\": masterPassword])",
    "password: \"Enter your password\"",
    "\"password\": \"Mindestens 8 Zeichen\"",
    "password: \"Neues Passwort (optional)\"",
    "password: \"Enter your password!\"",
    "echo \"Password: \"; read x; echo \"a1 b\"",
    "password: changeme",
    "password: password",
    "password: null",
    "secret: none,",
    "password: \"null\"",
    "token=${GITHUB_TOKEN}",
    "token={{access_token}}",
    "token={{ access_token }}",
    "api_key: <your key>",
    "api_key: <insert-your-key here>",
    "password: \"<your key>\"",
    "DB_PASSWORD=$DB_PASSWORD",
    "token=$(cat file)",
    "token=$(security find-generic-password -w)",
    "api_key=your_api_key_here",
    "<add key=\"x\" value=\"password=<VALUE></add>\"/>",
    "url?password=<VALUE>&user=x",
]

/// Passwords that start like a port in front of a query or fragment.
private let portLikeForms: [Form] = [
    Form("redis://:", "2024#" + Fake.short, "@host"),
    Form("redis://:", "123?db=" + Fake.short, "@db.local"),
    Form("postgres://admin:", "123?" + Fake.short, "@db"),
    Form("postgres://admin:", "2024#" + Fake.short, "@db"),
]

/// Quoted passwords that hold the characters concatenation is written with.
private let operatorForms: [Form] = [
    Form("mysql -p\"", "+" + Fake.short + "+", "\" app"),
    Form("sshpass -p '", "a + " + Fake.short, "' ssh host"),
    Form("IDENTIFIED BY '", "&" + Fake.short + "&", "';"),
    Form("curl -u \"admin:", "." + Fake.short + ".", "\" url"),
]

/// Values that look a little like code or a variable but are none.
private let nearCodeForms: [Form] = [
    Form("password: ", "password" + "1234X"),
    Form("password: ", "null" + "X9!abcd"),
    Form("password: ", "Summer" + "2024!"),
    Form("password: ", "Ab[3]" + "xYz9kq"),
    Form("password: ", "{pw}" + "Rest9abc"),
    Form("password: ", "%s" + "Rest9abcd"),
    Form("password: ", "${HOME}" + "Rest9abc"),
    Form("mysql -p", "$1" + "$abc"),
]

private let templateNegatives = [
    "url = f\"postgresql://{user}:{password}@{host}/db\"",
    "url = f\"postgresql://{cfg.user}:{cfg.password}@{cfg.host}/db\"",
    "\"mongodb://%s:%s@%s\" % (user, pw, host)",
    "\"mongodb://%(user)s:%(password)s@%(host)s\" % config",
    "let url = \"postgres://\\(user):\\(pw)@host\"",
    "let url = \"postgres://\\(user):\\(config.password(for: user))@host\"",
    "url = \"postgres://app:#{pw}@db\"",
    "mysql -u root -p\"$1\"",
    "mysql -p$1 app",
    "curl -u \"admin:$2\" url",
    "sshpass -p \"$1\" ssh host",
    "cursor.execute(\"CREATE USER x IDENTIFIED BY '%s'\" % pw)",
    "IDENTIFIED BY '{password}'",
    "tool --password \"{password}\"",
    "DB_PASSWORD={db_password}",
    "url?password={password}&user={user}",
    "password=%(db_password)s",
]

private let concatenationNegatives = [
    "\"CREATE USER x IDENTIFIED BY '\" + pw + \"'\"",
    "'CREATE USER x IDENTIFIED BY \"' + pw + '\"'",
    "\"CREATE USER x IDENTIFIED BY '\"+pw+\"'\"",
    "\"CREATE USER x IDENTIFIED BY '\" . $pw . \"'\"",
    "\"mysql -u root -p\" + pw + \" db\"",
    "\"mysql -u root -p\"+pw+\" db\"",
    "\"mysql -u root -p\" + getPassword(\"x\")",
    "\"sshpass -p \" + pw + \" ssh host\"",
    "\"sshpass -p\" + pw + \" ssh \" + host",
    "\"curl -u admin:\" + pw + \" url\"",
    "\"curl -u admin:\"+pw+\" url\"",
    "'curl -u admin:' + pw + ' url'",
    "\"curl -u \\\"admin:\" + pw + \"\\\" url\"",
]

private let nameChainNegatives = [
    "const body = { password: passwordRef.current?.value }",
    "password: passwordRef.current?.value,",
    "password: passwordController.text!,",
    "password: passwordController.text!)",
    "password: passwords[index]",
    "{ password: passwords[index] }",
    "token = tokens[0].value",
    "secret: this.secrets?.[name]",
    "token: session!.accessToken",
]

private let variablePathNegatives = [
    "GOOGLE_APPLICATION_CREDENTIALS=${HOME}/.aws/credentials",
    "GOOGLE_APPLICATION_CREDENTIALS=\"${HOME}/keys/service account 1.json\"",
    "TOKEN_FILE=${XDG_RUNTIME_DIR}/token",
    "TOKEN_FILE=$XDG_RUNTIME_DIR/token",
    "TOKEN_FILE=$HOME/.config/token",
    "export SECRET_PATH=\"$(pwd)/secrets/token.json\"",
]

/// Unquoted URLs with shell separators in the password, where the URL stands on its own.
private let separatorURLForms: [Form] = [
    Form("postgres://admin:", "Ab3&" + "xy9;Qz", "@db/app"),
    Form("DATABASE_URL=postgres://admin:", "Ab3&" + "xy9", "@db/app"),
    Form("export DATABASE_URL=amqp://guest:", "a|" + Fake.short, "@broker"),
    Form("db:\n  url: postgres://admin:", "a;" + Fake.short, "@db/app"),
    Form("# local\n  redis://:", "a&" + Fake.short, "@cache:6379"),
    Form("\"jdbc:mysql://root:", "a&" + Fake.short, "@db/app\""),
    Form("url=jdbc:postgresql://root:", "123&" + Fake.short, "@db/app"),
]

/// Words that stay detected behind `--password`.
private let passwordOptionWordForms: [Form] = [
    Form("tool --password ", "Sommer2024" + "!"),
    Form("tool --password ", "correct-horse-" + "42", " run"),
]

/// Passwords shaped like a member or element: with digits, in quotes or not named like a
/// variable.
private let chainShapedForms: [Form] = [
    Form("password: ", "Hallo." + "Welt2024!"),
    Form("DB_PASSWORD=", "Max." + "Power2024!"),
    Form("password: \"", "Hallo." + "Welt2024!", "\""),
    Form("password: ", "Hallo." + "Welt!"),
    Form("password: ", "hallo." + "welt2024!"),
    Form("password: ", "meine." + "katze!"),
    Form("password: ", "Passwort." + "Welt2024!"),
    Form("password: ", "Pass" + "[2024]"),
    Form("password: ", "geheim" + "[2024]"),
    Form("password: ", "Geheim" + "[Welt]"),
    Form("password: \"", "geheim" + "[welt]x", "\""),
    Form("password: '", "geheim?." + "welt", "'"),
    Form("password: ", "iloveyou." + "Mom!"),
    Form("password: ", "correct.Horse." + "battery!"),
    Form("password: ", "$ecure" + "$ystem1"),
    Form("password: ", "$$ecure" + "$$ystem1"),
    Form("password: ", "{}!}" + "Ab3xyz9"),
    Form("password: ", "%d|" + "Ab3xyz9q"),
]

/// Literals that start with `$`: a `!` or `?` behind the name, single quotes or further words
/// make them more than a variable.
private let dollarPasswordForms: [Form] = [
    Form("password: ", "$ecret" + "123!"),
    Form("DB_PASSWORD='", "$ummer" + "2024!", "'"),
    Form("PASSWORD=", "$WINTER" + "2024!"),
    Form("password: ", "$winter" + "2024?"),
    Form("PASSWORD=", "$$ummer" + "2024!"),
    Form("password='", "$unshine" + "2024", "'"),
    Form("{\"password\": '", "$UNSHINE" + "2024", "'}"),
    Form("password='", "$$unshine" + "2024", "'"),
    Form("password='", "$unshine." + "$ummer", "'"),
    Form("sshpass -p '", "$unshine" + "2024", "' ssh host"),
    Form("password: \"", "$ecret123" + " horse battery", "\""),
    Form("PASSWORD='", "$unshine," + " horse battery", "'"),
]

private let positiveForms: [Form] = [
    urlForms, curlForms, mysqlForms, sshpassForms, passwordOptionForms, sqlForms, keyForms,
    portLikeForms, operatorForms, nearCodeForms, separatorURLForms,
    passwordOptionWordForms, chainShapedForms, dollarPasswordForms,
].flatMap { $0 }

@Suite struct SecretDetectorFormTests {
    private let detector = SecretDetector()

    private func values(_ text: String) -> [String] {
        detector.detect(in: text).map { String(text[$0.range]) }
    }

    @Test(arguments: positiveForms)
    fileprivate func matchesExactlyTheValue(form: Form) {
        let matches = detector.detect(in: form.text)

        #expect(matches.map { String(form.text[$0.range]) } == [form.value])
        #expect(matches.map(\.kind) == [.keyValueSecret])
        #expect(matches.map(\.confidence) == [.medium])
    }

    @Test(arguments: [urlNegatives, commandNegatives].flatMap { $0 })
    func ignoresURLsAndCommandsWithoutAPassword(text: String) {
        #expect(values(text) == [])
    }

    @Test(arguments: [passwordOptionNegatives, sqlNegatives].flatMap { $0 })
    func ignoresOptionsAndStatementsWithoutAPassword(text: String) {
        #expect(values(text) == [])
    }

    @Test(arguments: keyNegatives)
    func ignoresCodeProseAndPlaceholdersBehindAKey(text: String) {
        #expect(values(text) == [])
    }

    @Test(arguments: [templateNegatives, concatenationNegatives].flatMap { $0 })
    func ignoresTemplatesAndConcatenation(text: String) {
        #expect(values(text) == [])
    }

    @Test(arguments: [nameChainNegatives, variablePathNegatives].flatMap { $0 })
    func ignoresNameChainsAndVariablePaths(text: String) {
        #expect(values(text) == [])
        #expect(SnippetAnonymizer().anonymize(text) == text)
    }

    @Test(arguments: positionPlaceholders)
    func ignoresPlaceholdersAndMasksInUnambiguousPositions(placeholder: String) {
        for position in positions {
            let text = position.prefix + placeholder + position.suffix

            #expect(values(text) == [], "\(text)")
        }
    }

    @Test func aTokenKeepsItsOwnKindInsideAURL() {
        let token = "gh" + "p_" + String(repeating: "aB3dE5fG7hJ9", count: 3)
        let text = "https://user:\(token)@github.com/o/r"

        #expect(detector.detect(in: text).map(\.kind) == [.githubToken])
        #expect(values(text) == [token])
    }

    @Test func theRestOfAPasswordAroundATokenIsMatchedToo() {
        let token = "gh" + "p_" + String(repeating: "aB3dE5fG7hJ9", count: 3)
        let rest = "!" + Fake.short

        #expect(values("sshpass -p \(token)\(rest) ssh host") == [token, rest])
    }

    @Test func aValueTheUserAllowedStaysAllowed() {
        let allowing = SecretDetector(allowedHashes: [ContentHashing.exactHash(Fake.mixed)])

        #expect(allowing.detect(in: "mysql -p\(Fake.mixed) app").isEmpty)
        #expect(allowing.detect(in: "https://u:\(Fake.mixed)@h").isEmpty)
    }

    /// Further back than the quotes are counted, their parity says nothing.
    @Test func aPasswordFarDownALongLineIsStillFound() {
        let filler = "'" + String(repeating: "a", count: 2_000) + "' "
        let value = "+" + Fake.short

        #expect(values(filler + "sshpass -p '\(value)' ssh host") == [value])
        for padding in 0..<8 {
            let text = String(repeating: " ", count: padding) + filler
            let line = String(repeating: "sshpass -p '\(value)' ", count: 200)

            #expect(values(text + line).count == 200)
        }
    }

    @Test func formsAreFoundWithoutEntropyTokens() {
        #expect(detector.containsSecret(in: "mysql -p\(Fake.short)", includingEntropyTokens: false))
    }

    @Test(arguments: [
        String(repeating: "curl ", count: 40_000),
        String(repeating: "curl -s url ", count: 15_000),
        "curl " + String(repeating: "-H x ", count: 40_000),
        String(repeating: "curl \"", count: 30_000),
        String(repeating: "mysql ", count: 30_000),
        "mysql " + String(repeating: "\\\n", count: 60_000),
        String(repeating: "sshpass -v ", count: 15_000),
        String(repeating: "://", count: 60_000),
        String(repeating: "a://b:", count: 30_000),
        String(repeating: "a://b:c@", count: 25_000),
        String(repeating: "--password ", count: 15_000),
        String(repeating: "identified by '", count: 12_000),
        String(repeating: "password: \"a b ", count: 12_000),
        String(repeating: "password=a(", count: 15_000),
        "password=a" + String(repeating: "(", count: 100_000),
        String(repeating: "password=$(abcdefg ", count: 10_000),
        String(repeating: "sshpass -p '+x' ", count: 10_000),
        String(repeating: "password=a[", count: 15_000),
        String(repeating: "password=$a/", count: 15_000),
        // Long ordinary text: no rule may do costly work at every position.
        String(repeating: "some ordinary words in a line.\n", count: 29_000),
    ])
    func staysFastOnLargeInput(text: String) {
        let elapsed = ContinuousClock().measure { _ = detector.detect(in: text) }

        #expect(elapsed < .seconds(PerformanceBudget.limit(1)))
    }

    @Test(arguments: positiveForms)
    fileprivate func anonymisingLeavesNoPartOfTheValue(form: Form) {
        let anonymizer = SnippetAnonymizer()
        let once = anonymizer.anonymize(form.text)

        for fragment in [Fake.short, Fake.mixed, "Hj4Dfg", form.value] {
            #expect(!once.contains(fragment), "\(once)")
        }
        #expect(anonymizer.anonymize(once) == once)
        #expect(detector.detect(in: once).isEmpty, "\(once)")
    }

    @Test(arguments: [
        (
            "postgres://admin:\(Fake.short)@db.local/app",
            "postgres://admin:<VALUE>@db.local/app"
        ),
        ("curl -u admin:\(Fake.short) url", "curl -u admin:<VALUE> url"),
        ("curl -u \"admin:\(Fake.phrase)\" url", "curl -u \"admin:<VALUE>\" url"),
        ("mysql -u root -p\(Fake.short) app", "mysql -u root -p<VALUE> app"),
        ("sshpass -p '\(Fake.phrase)' ssh host", "sshpass -p '<VALUE>' ssh host"),
        ("tool --password \(Fake.mixed) run", "tool --password <VALUE> run"),
        ("IDENTIFIED BY '\(Fake.short)''s';", "IDENTIFIED BY '<VALUE>';"),
        ("password: \"\(Fake.phrase)\"", "password: \"<VALUE>\""),
    ])
    func anonymisingKeepsTheSurroundingCommand(input: String, expected: String) {
        #expect(SnippetAnonymizer().anonymize(input) == expected)
    }

    @Test(arguments: [urlNegatives, commandNegatives].flatMap { $0 })
    func anonymisingLeavesURLsAndCommandsWithoutAPasswordAlone(text: String) {
        #expect(SnippetAnonymizer().anonymize(text) == text)
    }
}
