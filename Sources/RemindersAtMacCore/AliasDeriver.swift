import Foundation

/// Default aliases for a Mac, derived from its names. Results are normalised (no `@`).
public enum AliasDeriver {
    /// From the computer name (System Settings › General › About › Name): drop a leading
    /// possessive, then normalise. `Anna's MacBook Pro` → `macbookpro`; `Studio` → `studio`.
    /// Handles straight and curly apostrophes.
    public static func defaultAlias(computerName: String) -> String {
        let stripped = computerName.replacingOccurrences(
            of: #"^.+?['’]s\s+"#, with: "", options: .regularExpression)
        let alias = TagParser.normalise(stripped)
        return alias.isEmpty ? TagParser.normalise(computerName) : alias
    }

    /// From the network (Bonjour) name: `Annas-MacBook-Pro` → `annasmacbookpro`.
    public static func networkAlias(localHostName: String) -> String {
        TagParser.normalise(localHostName)
    }
}
