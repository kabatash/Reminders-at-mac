import Foundation

/// Settings shared by all Macs via iCloud (KVS key `settings.v1`, DESIGN §3).
/// Decoding tolerates missing keys so older/newer versions of the app can share one record.
struct SharedSettings: Codable, Equatable, Sendable {
    var delayMinutes = 3
    var dueRule = DueRule.onlyOnceDue
    var monitorAllLists = true
    var monitoredLists: [ListRef] = []
    var genericTags = ["@mac", "@computer"]
    var searchNotes = false

    static let delayOptions = [0, 1, 2, 3, 5, 10, 15]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SharedSettings()
        delayMinutes = (try? c.decodeIfPresent(Int.self, forKey: .delayMinutes)) ?? d.delayMinutes
        dueRule = (try? c.decodeIfPresent(DueRule.self, forKey: .dueRule)) ?? d.dueRule
        monitorAllLists = (try? c.decodeIfPresent(Bool.self, forKey: .monitorAllLists)) ?? d.monitorAllLists
        monitoredLists = (try? c.decodeIfPresent([ListRef].self, forKey: .monitoredLists)) ?? d.monitoredLists
        genericTags = (try? c.decodeIfPresent([String].self, forKey: .genericTags)) ?? d.genericTags
        searchNotes = (try? c.decodeIfPresent(Bool.self, forKey: .searchNotes)) ?? d.searchNotes
    }
}

/// Settings for this Mac only (UserDefaults, never synced).
struct LocalSettings: Equatable, Sendable {
    var enabled = true
    var cooldownMinutes = 30

    static let cooldownOptions = [15, 30, 60, 120, 240]
}

/// One registered Mac (KVS key `mac.<id>`, DESIGN §2.4).
struct MacRecord: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String
    var model: String
    /// User-editable aliases, normalised, without `@`.
    var aliases: [String]
    /// Bonjour name; always matches and can't be removed.
    var networkName: String
    var lastSeen: Date

    /// Everything that matches this Mac, normalised.
    var matchingAliases: [String] {
        var all = aliases.map(TagParser.normalise)
        let network = TagParser.normalise(networkName)
        if !network.isEmpty { all.append(network) }
        return all.filter { !$0.isEmpty }
    }
}

enum MacRegistry {
    static let lastSeenInterval: TimeInterval = 3600

    /// This Mac's record after (re)registering. `changed` says whether it needs writing to iCloud
    /// (new record, name/model/network name changed, or lastSeen more than an hour old).
    static func register(existing: MacRecord?, id: String, name: String, model: String,
                         networkName: String, now: Date) -> (record: MacRecord, changed: Bool) {
        guard var record = existing else {
            let alias = AliasDeriver.defaultAlias(computerName: name)
            let network = AliasDeriver.networkAlias(localHostName: networkName)
            let aliases = alias.isEmpty || alias == network ? [] : [alias]
            return (MacRecord(id: id, name: name, model: model, aliases: aliases,
                              networkName: networkName, lastSeen: now), true)
        }
        var changed = false
        // The network name always matches, so an alias equal to it is just a duplicate chip.
        let network = AliasDeriver.networkAlias(localHostName: networkName)
        if record.aliases.contains(network) { record.aliases.removeAll { $0 == network }; changed = true }
        if record.name != name { record.name = name; changed = true }
        if record.model != model { record.model = model; changed = true }
        if record.networkName != networkName { record.networkName = networkName; changed = true }
        if changed || now.timeIntervalSince(record.lastSeen) >= lastSeenInterval {
            record.lastSeen = now
            changed = true
        }
        return (record, changed)
    }

    /// Normalised aliases claimed by more than one Mac → the IDs of those Macs.
    static func conflicts(in macs: [MacRecord]) -> [String: [String]] {
        var owners: [String: [String]] = [:]
        for mac in macs {
            for alias in Set(mac.matchingAliases) { owners[alias, default: []].append(mac.id) }
        }
        return owners.filter { $0.value.count > 1 }
    }

    /// Adds a normalised alias; returns false if it's empty or already there.
    static func addAlias(_ alias: String, to record: inout MacRecord) -> Bool {
        let normalised = TagParser.normalise(alias)
        guard !normalised.isEmpty, !record.matchingAliases.contains(normalised) else { return false }
        record.aliases.append(normalised)
        return true
    }
}

extension CheckConfig {
    /// Builds a check configuration from the shared + per-Mac settings and the registry.
    init(shared: SharedSettings, local: LocalSettings, thisMac: MacRecord?, otherMacs: [MacRecord]) {
        self.init()
        enabled = local.enabled
        cooldownMinutes = local.cooldownMinutes
        delayMinutes = shared.delayMinutes
        dueRule = shared.dueRule
        monitorAllLists = shared.monitorAllLists
        monitoredLists = shared.monitoredLists
        genericTags = shared.genericTags
        searchNotes = shared.searchNotes
        thisMacAliases = thisMac?.matchingAliases ?? []
        otherMacAliases = otherMacs.flatMap(\.matchingAliases)
    }
}
