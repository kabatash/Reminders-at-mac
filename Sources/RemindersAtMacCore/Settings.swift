import Foundation

/// Settings shared by all of a user's Macs (the app syncs them through iCloud as `settings.v1`).
///
/// Decoding tolerates missing and unknown keys, so older and newer versions can share one record.
public struct SharedSettings: Codable, Equatable, Sendable {
    public var delayMinutes = 3
    public var dueRule = DueRule.onlyOnceDue
    public var monitorAllLists = true
    public var monitoredLists: [ListRef] = []
    public var genericTags = ["@mac", "@computer"]
    public var searchNotes = false

    public static let delayOptions = [0, 1, 2, 3, 5, 10, 15]

    public init() {}

    public init(from decoder: Decoder) throws {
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

/// Settings for one Mac only (never synced).
public struct LocalSettings: Equatable, Sendable {
    public var enabled = true
    public var cooldownMinutes = 30

    public static let cooldownOptions = [15, 30, 60, 120, 240]

    public init(enabled: Bool = true, cooldownMinutes: Int = 30) {
        self.enabled = enabled
        self.cooldownMinutes = cooldownMinutes
    }
}

/// One registered Mac (the app syncs one record per Mac as `mac.<id>`).
///
/// Apple doesn't expose the list of Macs on an Apple ID, so each Mac running the app registers itself.
public struct MacRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var model: String
    /// User-editable aliases, normalised, without `@`.
    public var aliases: [String]
    /// Bonjour name; always matches and can't be removed.
    public var networkName: String
    public var lastSeen: Date

    public init(id: String, name: String, model: String, aliases: [String], networkName: String, lastSeen: Date) {
        self.id = id
        self.name = name
        self.model = model
        self.aliases = aliases
        self.networkName = networkName
        self.lastSeen = lastSeen
    }

    /// Everything that matches this Mac, normalised: its aliases plus its network name.
    public var matchingAliases: [String] {
        var all = aliases.map(TagParser.normalise)
        let network = TagParser.normalise(networkName)
        if !network.isEmpty { all.append(network) }
        return all.filter { !$0.isEmpty }
    }
}

/// Pure rules for the Mac registry.
public enum MacRegistry {
    /// `lastSeen` is refreshed at most this often (keeps well inside iCloud key-value rate limits).
    public static let lastSeenInterval: TimeInterval = 3600

    /// This Mac's record after (re)registering, and whether it needs writing.
    ///
    /// A new Mac gets a default alias from its name (unless that's the same as its network name).
    /// An existing record keeps the user's aliases; name, model and network name are refreshed, and
    /// an alias that duplicates the network name is dropped.
    public static func register(existing: MacRecord?, id: String, name: String, model: String,
                                networkName: String, now: Date) -> (record: MacRecord, changed: Bool) {
        let network = AliasDeriver.networkAlias(localHostName: networkName)
        guard var record = existing else {
            let alias = AliasDeriver.defaultAlias(computerName: name)
            let aliases = alias.isEmpty || alias == network ? [] : [alias]
            return (MacRecord(id: id, name: name, model: model, aliases: aliases,
                              networkName: networkName, lastSeen: now), true)
        }
        var changed = false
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
    public static func conflicts(in macs: [MacRecord]) -> [String: [String]] {
        var owners: [String: [String]] = [:]
        for mac in macs {
            for alias in Set(mac.matchingAliases) { owners[alias, default: []].append(mac.id) }
        }
        return owners.filter { $0.value.count > 1 }
    }

    /// Adds a normalised alias; returns false if it's empty or already matches this Mac.
    public static func addAlias(_ alias: String, to record: inout MacRecord) -> Bool {
        let normalised = TagParser.normalise(alias)
        guard !normalised.isEmpty, !record.matchingAliases.contains(normalised) else { return false }
        record.aliases.append(normalised)
        return true
    }
}

extension CheckConfig {
    /// Flattens the shared settings, this Mac's settings and the registry into one check configuration.
    public init(shared: SharedSettings, local: LocalSettings, thisMac: MacRecord?, otherMacs: [MacRecord]) {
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
