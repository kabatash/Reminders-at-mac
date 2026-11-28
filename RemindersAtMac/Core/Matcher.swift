import Foundation

/// What a reminder's tags mean for this Mac (DESIGN §2.3).
enum MatchDecision: Equatable, Sendable {
    /// A generic tag (`@mac`, `@computer`…) — fires on every Mac.
    case generic(tag: String)
    /// One of this Mac's aliases — fires here.
    case thisMac(tag: String)
    /// Only another Mac's aliases — not here.
    case otherMac(tag: String)
    /// No tag, or only unknown tags (`@home`) — ignored.
    case ignored

    var fires: Bool {
        switch self {
        case .generic, .thisMac: true
        case .otherMac, .ignored: false
        }
    }
}

struct Matcher: Sendable {
    let genericTags: Set<String>
    let thisMacAliases: Set<String>
    let otherMacAliases: Set<String>

    /// Tags/aliases may be given with or without `@`, in any case; they're normalised here.
    init(genericTags: some Sequence<String>, thisMacAliases: some Sequence<String>,
         otherMacAliases: some Sequence<String> = [String]()) {
        func set(_ s: some Sequence<String>) -> Set<String> {
            Set(s.map(TagParser.normalise).filter { !$0.isEmpty })
        }
        self.genericTags = set(genericTags)
        self.thisMacAliases = set(thisMacAliases)
        self.otherMacAliases = set(otherMacAliases)
    }

    func decide(tags: [String]) -> MatchDecision {
        let normalised = tags.map(TagParser.normalise).filter { !$0.isEmpty }
        if let tag = normalised.first(where: genericTags.contains) { return .generic(tag: tag) }
        if let tag = normalised.first(where: thisMacAliases.contains) { return .thisMac(tag: tag) }
        if let tag = normalised.first(where: otherMacAliases.contains) { return .otherMac(tag: tag) }
        return .ignored
    }

    /// Title is always searched; notes only when `searchNotes` is on.
    func decide(title: String, notes: String?, searchNotes: Bool) -> MatchDecision {
        var tags = TagParser.tags(in: title)
        if searchNotes, let notes { tags += TagParser.tags(in: notes) }
        return decide(tags: tags)
    }
}
