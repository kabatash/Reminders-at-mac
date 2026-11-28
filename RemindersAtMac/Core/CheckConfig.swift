import Foundation

/// Everything a check needs. Phase 2: defaults (and a few per-Mac debug overrides);
/// Phase 3 builds this from the synced SettingsStore.
struct CheckConfig: Sendable, Equatable {
    var enabled = true
    var delayMinutes = 3
    var cooldownMinutes = 30
    var dueRule = DueRule.onlyOnceDue
    var monitorAllLists = true
    var monitoredLists: [ListRef] = []
    var genericTags = ["@mac", "@computer"]
    var searchNotes = false
    var thisMacAliases: [String] = []
    var otherMacAliases: [String] = []

    var matcher: Matcher {
        Matcher(genericTags: genericTags, thisMacAliases: thisMacAliases, otherMacAliases: otherMacAliases)
    }

    var qualifier: Qualifier {
        Qualifier(matcher: matcher, dueRule: dueRule, searchNotes: searchNotes, cooldownMinutes: cooldownMinutes)
    }
}
