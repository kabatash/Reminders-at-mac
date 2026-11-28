import Foundation

/// Finds `@tags` in reminder text and normalises tags and aliases so they can be compared.
///
/// A **tag** is an `@` at the start of a word, followed by letters, digits, `-` or `_`:
///
/// ```swift
/// TagParser.tags(in: "Call bank @mac.")            // ["mac"]   (trailing punctuation dropped)
/// TagParser.tags(in: "Email anna@example.com")     // []        (@ inside a word is not a tag)
/// TagParser.tags(in: "@studio print and @mac")     // ["studio", "mac"]
/// TagParser.normalise("@MacBook-Pro")              // "macbookpro"
/// ```
public enum TagParser {
    /// `@` not preceded by a letter, digit, `_`, `.` or `@`; then a letter/digit; then letters/digits/`_`/`-`.
    private static let regex = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}_.@])@([\p{L}\p{N}][\p{L}\p{N}_-]*)"#)

    /// The tag bodies (without `@`) in order of appearance, exactly as written.
    public static func tags(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    /// Lowercases and keeps only letters and digits, so `@MacBook-Pro`, `macbookpro` and
    /// `macbook_pro` all become `macbookpro`. Used for every tag/alias comparison.
    public static func normalise(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
