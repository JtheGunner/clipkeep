/// The language of a snippet. The raw value is stored in the database and in backups. The cases
/// are declared in the order of their display names, which is the order of `allCases`, of the
/// menus and of sorting by language.
public enum SnippetLanguage: String, Sendable, CaseIterable {
    case c
    case csharp
    case cpp
    case css
    case dockerfile
    case go
    case hcl
    case html
    case ini
    case java
    case javascript
    case json
    case plaintext
    case kotlin
    case markdown
    case php
    case powershell
    case python
    case ruby
    case rust
    case scss
    case shell
    case sql
    case swift
    case toml
    case typescript
    case xml
    case yaml

    /// The languages a selection offers first, apart from the long rest.
    public static let common: [SnippetLanguage] = [.shell, .sql, .yaml, .json, .plaintext]

    /// Every language that is not in `common`.
    public static let others: [SnippetLanguage] = allCases.filter { !common.contains($0) }

    public var displayName: String {
        switch self {
        case .c: "C"
        case .csharp: "C#"
        case .cpp: "C++"
        case .css: "CSS"
        case .dockerfile: "Dockerfile"
        case .go: "Go"
        case .hcl: "HCL (Terraform)"
        case .html: "HTML"
        case .ini: "INI"
        case .java: "Java"
        case .javascript: "JavaScript"
        case .json: "JSON"
        case .plaintext: "Klartext"
        case .kotlin: "Kotlin"
        case .markdown: "Markdown"
        case .php: "PHP"
        case .powershell: "PowerShell"
        case .python: "Python"
        case .ruby: "Ruby"
        case .rust: "Rust"
        case .scss: "SCSS"
        case .shell: "Shell"
        case .sql: "SQL"
        case .swift: "Swift"
        case .toml: "TOML"
        case .typescript: "TypeScript"
        case .xml: "XML"
        case .yaml: "YAML"
        }
    }

    /// The short code on the tile in front of a snippet.
    public var shortCode: String {
        switch self {
        case .c: "C"
        case .csharp: "C#"
        case .cpp: "C++"
        case .css: "CSS"
        case .dockerfile: "DOCK"
        case .go: "GO"
        case .hcl: "HCL"
        case .html: "HTML"
        case .ini: "INI"
        case .java: "JAVA"
        case .javascript: "JS"
        case .json: "JSON"
        case .plaintext: "TXT"
        case .kotlin: "KT"
        case .markdown: "MD"
        case .php: "PHP"
        case .powershell: "PS"
        case .python: "PY"
        case .ruby: "RB"
        case .rust: "RS"
        case .scss: "SCSS"
        case .shell: "SH"
        case .sql: "SQL"
        case .swift: "SW"
        case .toml: "TOML"
        case .typescript: "TS"
        case .xml: "XML"
        case .yaml: "YML"
        }
    }
}
