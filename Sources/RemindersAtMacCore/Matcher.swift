import Foundation

/// What a reminder's tags mean for the Mac doing the check.
public enum MatchDecision: Equatable, Sendable {
    /// A generic tag (`@mac`, `@computer`, …): fires on every Mac.
    case generic(tag: String)
    /// One of this Mac's aliases: fires here.
    case thisMac(tag: String)
    /// Only another Mac's aliases: not here.
    case otherMac(tag: String)
    /// No tag, or only unknown tags such as `@home`: ignored, so other uses of `@` don't interfere.
    case ignored

    /// True for `.generic` and `.thisMac`.
    public var fires: Bool {
        switch self {
        case .generic, .thisMac: true
        case .otherMac, .ignored: false
        }
    }
}

/// Decides whether a reminder's tags match this Mac.
///
/// Order of precedence: a generic tag wins, then one of this Mac's aliases, then another Mac's alias.
/// All comparisons use ``TagParser/normalise(_:)``, so case, spaces, `-` and `_` don't matter.
///
/// ```swift
/// let m = Matcher(genericTags: ["@mac"], thisMacAliases: ["macmini"], otherMacAliases: ["studio"])
/// m.decide(title: "Back up @Mac-Mini", notes: nil, searchNotes: false)  // .thisMac(tag: "macmini")
/// ```
public struct Matcher: Sendable {
    public let genericTags: Set<String>
    public let thisMacAliases: Set<String>
    public let otherMacAliases: Set<String>

    /// Tags/aliases may be given with or without `@`, in any case; they're normalised here.
    public init(genericTags: some Sequence<String>, thisMacAliases: some Sequence<String>,
                otherMacAliases: some Sequence<String> = [String]()) {
        func set(_ s: some Sequence<String>) -> Set<String> {
            Set(s.map(TagParser.normalise).filter { !$0.isEmpty })
        }
        self.genericTags = set(genericTags)
        self.thisMacAliases = set(thisMacAliases)
        self.otherMacAliases = set(otherMacAliases)
    }

    /// Decision for an already-extracted list of tags (as returned by ``TagParser/tags(in:)``).
    public func decide(tags: [String]) -> MatchDecision {
        let normalised = tags.map(TagParser.normalise).filter { !$0.isEmpty }
        if let tag = normalised.first(where: genericTags.contains) { return .generic(tag: tag) }
        if let tag = normalised.first(where: thisMacAliases.contains) { return .thisMac(tag: tag) }
        if let tag = normalised.first(where: otherMacAliases.contains) { return .otherMac(tag: tag) }
        return .ignored
    }

    /// Decision for a reminder. The title is always searched; the notes only when `searchNotes` is true.
    public func decide(title: String, notes: String?, searchNotes: Bool) -> MatchDecision {
        var tags = TagParser.tags(in: title)
        if searchNotes, let notes { tags += TagParser.tags(in: notes) }
        return decide(tags: tags)
    }
}
