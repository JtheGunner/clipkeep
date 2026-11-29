import Foundation

/// A search query as the in-memory list searches read it, shared by the snippet explorer and the
/// lists of notes, pasteboards and templates: the input is folded with `SearchText.fold`, split
/// at whitespace, and every term must occur in the folded haystack.
///
/// Folding makes the match case-insensitive with full Unicode rules and treats composed and
/// decomposed characters alike ("u" + U+0308 equals "ü"). It does not remove diacritics, so
/// "uber" does not find "über". An empty or whitespace-only query matches everything.
public struct SearchTerms: Sendable, Equatable {
    public let terms: [String]

    public init(_ query: String) {
        terms = SearchText.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Whether the query has no terms and so matches everything.
    public var isEmpty: Bool { terms.isEmpty }

    /// Whether every term occurs in a haystack that is already folded with `SearchText.fold`.
    public func matches(folded haystack: String) -> Bool {
        terms.allSatisfy { haystack.contains($0) }
    }

    /// Whether every term occurs in the text, folding the text first.
    public func matches(_ text: String) -> Bool {
        isEmpty || matches(folded: SearchText.fold(text))
    }
}
