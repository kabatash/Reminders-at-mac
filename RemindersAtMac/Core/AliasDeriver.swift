import Foundation

/// Default aliases for a Mac (DESIGN §2.4). Returned normalised (no `@`).
enum AliasDeriver {
    /// From the computer name: drop a leading possessive, then normalise.
    /// `Rob's MacBook Pro` → `macbookpro`; `Studio` → `studio`.
    static func defaultAlias(computerName: String) -> String {
        let stripped = computerName.replacingOccurrences(
            of: #"^.+?['’]s\s+"#, with: "", options: .regularExpression)
        let alias = TagParser.normalise(stripped)
        return alias.isEmpty ? TagParser.normalise(computerName) : alias
    }

    /// From the network (Bonjour) name: `Robs-MacBook-Pro` → `robsmacbookpro`.
    static func networkAlias(localHostName: String) -> String {
        TagParser.normalise(localHostName)
    }
}
