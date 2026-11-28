import Foundation

/// Everything one check needs, flattened from the shared settings, this Mac's settings and the
/// Mac registry. Build it yourself, or with ``init(shared:local:thisMac:otherMacs:)``.
public struct CheckConfig: Sendable, Equatable {
    public var enabled = true
    /// Wait after a trigger before checking (0 = immediately).
    public var delayMinutes = 3
    /// Don't fire the same reminder again on this Mac within this window.
    public var cooldownMinutes = 30
    public var dueRule = DueRule.onlyOnceDue
    public var monitorAllLists = true
    /// Used when ``monitorAllLists`` is false.
    public var monitoredLists: [ListRef] = []
    /// Tags that fire on every Mac.
    public var genericTags = ["@mac", "@computer"]
    public var searchNotes = false
    /// Normalised aliases that mean "this Mac" (including its network name).
    public var thisMacAliases: [String] = []
    /// Normalised aliases of the other Macs (so they can be reported as "not here").
    public var otherMacAliases: [String] = []

    public init() {}

    public var matcher: Matcher {
        Matcher(genericTags: genericTags, thisMacAliases: thisMacAliases, otherMacAliases: otherMacAliases)
    }

    public var qualifier: Qualifier {
        Qualifier(matcher: matcher, dueRule: dueRule, searchNotes: searchNotes, cooldownMinutes: cooldownMinutes)
    }
}
