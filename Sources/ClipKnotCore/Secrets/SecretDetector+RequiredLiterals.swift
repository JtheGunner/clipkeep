import Foundation

/// A cheap test before a rule's regular expression: scanning a long text with it costs far more
/// than looking for a literal that every match holds.
extension SecretDetector {
    /// The UTF-8 bytes of a text with ASCII letters in lower case. Bytes, so that no equivalence
    /// of `String` applies: the expressions know none either.
    struct LiteralIndex {
        private let bytes: [UInt8]

        init(_ text: String) {
            bytes = text.utf8.map { (0x41...0x5A).contains($0) ? $0 | 0x20 : $0 }
        }

        /// Whether every group has a literal that occurs, ignoring the case of ASCII letters.
        /// Literals are written in lower case.
        func holds(_ groups: [[String]]) -> Bool {
            groups.allSatisfy { $0.contains(where: holds) }
        }

        private func holds(_ literal: String) -> Bool {
            bytes.withUnsafeBytes { text in
                Array(literal.utf8).withUnsafeBytes { wanted in
                    memmem(text.baseAddress, text.count, wanted.baseAddress, wanted.count) != nil
                }
            }
        }
    }
}
