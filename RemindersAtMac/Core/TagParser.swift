import Foundation

/// Finds `@tags` in reminder text and normalises tags/aliases for comparison (DESIGN §2.1–2.2).
enum TagParser {
    /// An `@` at the start of a word, followed by letters/digits/`-`/`_`.
    /// `@` inside a word (`anna@example.com`) or after `.`/`@`/`_` is not a tag.
    private static let regex = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_.@])@([\p{L}\p{N}][\p{L}\p{N}_-]*)"#)

    /// The tag bodies (without `@`) in order of appearance, as written.
    static func tags(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    /// Lowercase, then keep only letters and digits. `@MacBook-Pro`, `macbookpro`, `macbook_pro` → `macbookpro`.
    static func normalise(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
