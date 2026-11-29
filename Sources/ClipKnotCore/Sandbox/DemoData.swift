import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Sample data for a sandbox run: copies of every kind, snippets with several variants, notes,
/// pasteboards and templates. The texts include the cases that went wrong in practice, so a
/// screenshot shows them.
public enum DemoData {
    /// The texts that become clipboard entries, newest first.
    static let copies: [(text: String, app: String)] = [
        ("#f78da7", "Google Chrome"),
        ("0799115566", "Contacts"),
        ("+41 79 911 55 66", "Contacts"),
        ("https://github.com/anthropics/claude-code", "Safari"),
        ("ansible-playbook playbooks/infra_alerts.yml --check --diff -k", "PhpStorm"),
        ("cd ~/Projects/infra-core/ansible", "PhpStorm"),
        (
            "ssh-keyscan -p 4444 -t ed25519 10.0.1.10 | ssh-keygen -lf -", "PhpStorm"
        ),
        ("ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub", "PhpStorm"),
        ("jeffry@example.com", "Mail"),
        ("/Users/jeffry/Projects/clipknot/Package.swift", "Finder"),
        ("{\"name\": \"ClipKnot\", \"version\": \"0.1.0\"}", "PhpStorm"),
        ("Dies ist ein längerer Text, der mehrere Wörter enthält.", "Notes"),
        ("func greet(name: String) -> String {\n    \"Hello, \\(name)\"\n}", "Xcode"),
        ("42", "Calculator"),
    ]

    static let snippets: [(text: String, language: SnippetLanguage)] = [
        ("docker compose up -d", .shell),
        ("docker compose up -d --build", .shell),
        ("docker compose up -d --force-recreate", .shell),
        ("git status", .shell),
        ("SELECT * FROM users WHERE id = 1;", .sql),
        ("SELECT * FROM users WHERE id = 2;", .sql),
        ("name: build\non: push", .yaml),
    ]

    static let templates: [(name: String, body: String)] = [
        ("Begrüssung", "Guten Tag {{name}}\n\nFreundliche Grüsse\n{{absender}}"),
        ("Bug-Report", "Titel: {{titel}}\nSchritte: {{schritte}}"),
    ]

    public static func seed(_ database: Database, now: Date = Date()) throws {
        let store = ContentStore(database: database)
        var ids: [Int64] = []
        for (index, copy) in copies.enumerated().reversed() {
            let recorded = try store.record(
                text: copy.text, copiedAt: now.addingTimeInterval(-Double(index) * 90),
                context: CopyContext(appName: copy.app))
            ids.append(recorded.contentID)
        }
        let image = try store.recordImage(
            PasteboardImage(data: try samplePNG(), format: .png),
            copiedAt: now.addingTimeInterval(-45), context: CopyContext(appName: "Preview"))

        let snippetStore = SnippetStore(database: database)
        for snippet in snippets {
            _ = try snippetStore.add(
                text: snippet.text, language: snippet.language, origin: .manual,
                appName: nil, at: now)
        }

        let templateStore = TemplateStore(database: database)
        for template in templates {
            _ = try templateStore.add(name: template.name, body: template.body, at: now)
        }

        let noteStore = NoteStore(database: database)
        _ = try noteStore.create(color: .yellow, now: now)
        _ = try noteStore.create(color: .blue, now: now)
        try noteStore.setOpen(id: try noteStore.all().first?.id ?? 0, false)

        let pasteboards = PasteboardStore(database: database)
        let work = try pasteboards.create(name: "Arbeit", now: now)
        _ = try pasteboards.create(name: "Leer", now: now)
        try pasteboards.add(contentID: image.contentID, to: work.id, now: now)
        if let first = ids.first { try pasteboards.add(contentID: first, to: work.id, now: now) }
    }

    /// A small coloured PNG, enough for a thumbnail and a preview.
    static func samplePNG(width: Int = 240, height: Int = 160) throws -> Data {
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw DemoDataError.imageEncodingFailed }
        context.setFillColor(CGColor(red: 0.25, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 1, green: 0.8, blue: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: 60, y: 30, width: 100, height: 100))
        let output = NSMutableData()
        guard let image = context.makeImage(),
            let destination = CGImageDestinationCreateWithData(
                output, UTType.png.identifier as CFString, 1, nil)
        else { throw DemoDataError.imageEncodingFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw DemoDataError.imageEncodingFailed
        }
        return output as Data
    }
}

public enum DemoDataError: Error, Equatable {
    case imageEncodingFailed
}
