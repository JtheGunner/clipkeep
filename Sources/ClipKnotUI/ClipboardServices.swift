import ClipKnotCore
import Foundation

/// The collaborators of the clipboard history area that the database alone cannot build: the secret
/// vault, Bitwarden, the snippet promotion, the note store and the readers for stored images and rich flavours.
/// A missing secret vault or Bitwarden only disables the secret actions.
public struct ClipboardServices: Sendable {
    let secrets: SecretParker?
    let bitwarden: BitwardenSync?
    let promoter: SnippetPromoter?
    let notes: NoteStore?
    let loadImage: @Sendable (Int64) throws -> PasteboardImage?
    let loadFlavours: @Sendable (Int64) throws -> [String: Data]
    let copyWriter: OwnCopyWriter

    public init(
        secrets: SecretParker? = nil, bitwarden: BitwardenSync? = nil,
        promoter: SnippetPromoter? = nil, notes: NoteStore? = nil,
        loadImage: @escaping @Sendable (Int64) throws -> PasteboardImage? = { _ in nil },
        loadFlavours: @escaping @Sendable (Int64) throws -> [String: Data] = { _ in [:] },
        copyWriter: OwnCopyWriter = OwnCopyWriter()
    ) {
        self.secrets = secrets
        self.bitwarden = bitwarden
        self.promoter = promoter
        self.notes = notes
        self.loadImage = loadImage
        self.loadFlavours = loadFlavours
        self.copyWriter = copyWriter
    }
}
