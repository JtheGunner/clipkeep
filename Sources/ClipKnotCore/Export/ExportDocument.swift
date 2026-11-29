import Foundation

/// Everything ClipKnot stores for the user, as one value: the shape of the backup file and of the
/// JSON export. Secrets are never part of it, see `DataExporter`.
public struct ExportDocument: Codable, Sendable, Equatable {
    /// Marks the file as a ClipKnot export.
    public static let formatName = "clipknot-export"
    /// Bumped when the shape changes in a way an older reader cannot handle.
    public static let currentVersion = 1

    public var format = Self.formatName
    public var version = Self.currentVersion
    public var exportedAt: Date
    /// Entries and snippets left out because they hold or stand for a secret.
    public var withheldSecrets: Int
    public var clipboard: [Entry]
    public var snippets: [Snippet]
    public var notes: [Note]
    public var pasteboards: [Pasteboard]
    public var templates: [Template]

    /// One clipboard entry with every time it was copied.
    public struct Entry: Codable, Sendable, Equatable {
        public var hash: String
        public var text: String
        public var kind: String
        public var pinned: Bool
        public var starred: Bool
        public var copies: [Copy]
        /// The encoded image, only in the backup.
        public var imageData: Data?
    }

    public struct Copy: Codable, Sendable, Equatable {
        public var copiedAt: Date
        public var appBundleID: String?
        public var appName: String?
        public var windowTitle: String?
        public var url: String?
    }

    public struct Snippet: Codable, Sendable, Equatable {
        public var language: String
        public var origin: String
        public var appName: String?
        public var comment: String?
        /// The topic the user chose; absent in backups from before topics could be edited.
        public var topic: String?
        public var createdAt: Date
        public var variants: [Variant]
    }

    public struct Variant: Codable, Sendable, Equatable {
        public var text: String
        public var origin: String
        public var appName: String?
        public var createdAt: Date
        public var lastCopiedAt: Date
        public var copyCount: Int
    }

    public struct Note: Codable, Sendable, Equatable {
        public var text: String
        public var color: Int
        public var isOpen: Bool
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var createdAt: Date
        public var updatedAt: Date
        /// The formatted text, only in the backup.
        public var rtf: Data?
    }

    public struct Pasteboard: Codable, Sendable, Equatable {
        public var name: String
        public var createdAt: Date
        public var entries: [PasteboardEntry]
    }

    /// An entry of a pasteboard, named by the hash of its clipboard entry.
    public struct PasteboardEntry: Codable, Sendable, Equatable {
        public var hash: String
        public var shortcut: String?
        public var addedAt: Date
    }

    public struct Template: Codable, Sendable, Equatable {
        public var name: String
        public var body: String
        public var createdAt: Date
        public var updatedAt: Date
    }
}
