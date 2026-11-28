import Foundation
import Observation
import os

/// Shared settings + Mac registry in iCloud KVS, per-Mac settings in UserDefaults (DESIGN §3).
@MainActor
@Observable
final class SettingsStore {
    static let sharedKey = "settings.v1"
    static let macKeyPrefix = "mac."

    /// Shared across Macs. Assigning writes to iCloud.
    var shared: SharedSettings {
        didSet { if shared != oldValue, !applyingRemote { write(shared, forKey: Self.sharedKey); changed() } }
    }
    /// This Mac only. Assigning writes to UserDefaults.
    var local: LocalSettings {
        didSet { if local != oldValue { saveLocal(); changed() } }
    }
    /// Every registered Mac, this one first, then by name.
    private(set) var macs: [MacRecord] = []
    let thisMacID: String

    /// Called after any change, local or from another Mac.
    @ObservationIgnored var onChange: () -> Void = {}

    @ObservationIgnored private let kvs: KeyValueStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var applyingRemote = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var lastSeenTimer: Timer?
    @ObservationIgnored private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "settings")

    init(kvs: KeyValueStore, defaults: UserDefaults = .standard, thisMacID: String) {
        self.kvs = kvs
        self.defaults = defaults
        self.thisMacID = thisMacID
        shared = Self.decode(SharedSettings.self, kvs.data(forKey: Self.sharedKey)) ?? SharedSettings()
        var local = LocalSettings()
        if defaults.object(forKey: "local.enabled") != nil { local.enabled = defaults.bool(forKey: "local.enabled") }
        if defaults.object(forKey: "local.cooldownMinutes") != nil { local.cooldownMinutes = defaults.integer(forKey: "local.cooldownMinutes") }
        self.local = local
        macs = loadMacs()
    }

    var thisMac: MacRecord? { macs.first { $0.id == thisMacID } }
    var otherMacs: [MacRecord] { macs.filter { $0.id != thisMacID } }
    var conflicts: [String: [String]] { MacRegistry.conflicts(in: macs) }

    var checkConfig: CheckConfig {
        CheckConfig(shared: shared, local: local, thisMac: thisMac, otherMacs: otherMacs)
    }

    // MARK: Lifecycle

    /// Start syncing and register this Mac (call once at launch).
    func start(name: String, model: String, networkName: String) {
        if let kvs = kvs as? UbiquitousKeyValueStore {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: kvs.store, queue: .main
            ) { [weak self] note in
                let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                MainActor.assumeIsolated { self?.reloadFromCloud(reason: reason) }
            }
        }
        kvs.synchronize()
        reloadFromCloud(reason: nil)
        register(name: name, model: model, networkName: networkName)
        lastSeenTimer = Timer.scheduledTimer(withTimeInterval: MacRegistry.lastSeenInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.register(name: ThisMac.computerName, model: model, networkName: ThisMac.localHostName) }
        }
    }

    func register(name: String, model: String, networkName: String, now: Date = .now) {
        let result = MacRegistry.register(existing: thisMac, id: thisMacID, name: name, model: model,
                                          networkName: networkName, now: now)
        if result.changed { save(result.record) }
    }

    /// Re-read everything from iCloud (another Mac changed something).
    func reloadFromCloud(reason: Int?) {
        applyingRemote = true
        defer { applyingRemote = false }
        let remote = Self.decode(SharedSettings.self, kvs.data(forKey: Self.sharedKey)) ?? SharedSettings()
        if remote != shared { shared = remote }
        macs = loadMacs()
        // If this Mac was forgotten from another Mac, put it back.
        if reason != nil, thisMac == nil {
            register(name: ThisMac.computerName, model: ThisMac.model, networkName: ThisMac.localHostName)
        }
        logger.notice("Reloaded settings from iCloud (reason \(reason ?? -1))")
        changed()
    }

    // MARK: Macs and aliases

    func addAlias(_ alias: String, toMac id: String) {
        guard var mac = macs.first(where: { $0.id == id }), MacRegistry.addAlias(alias, to: &mac) else { return }
        save(mac)
    }

    func removeAlias(_ alias: String, fromMac id: String) {
        guard var mac = macs.first(where: { $0.id == id }) else { return }
        mac.aliases.removeAll { $0 == alias }
        save(mac)
    }

    /// Removes another Mac's record (it re-registers if the app runs there again).
    func forgetMac(_ id: String) {
        guard id != thisMacID else { return }
        kvs.removeObject(forKey: Self.macKeyPrefix + id)
        macs.removeAll { $0.id == id }
        changed()
    }

    // MARK: Lists

    func isMonitored(_ list: ListRef) -> Bool {
        shared.monitorAllLists || shared.monitoredLists.contains(list)
    }

    /// Turning "all" off starts from every list ticked, so what's shown never jumps.
    func setMonitorAll(_ on: Bool, available: [ListRef]) {
        var s = shared
        s.monitorAllLists = on
        if !on { s.monitoredLists = available }
        shared = s
    }

    /// Ticking/unticking a list while "all" is on switches "all" off, keeping every other list ticked.
    func setMonitored(_ list: ListRef, _ on: Bool, available: [ListRef]) {
        var s = shared
        if s.monitorAllLists {
            s.monitorAllLists = false
            s.monitoredLists = available
        }
        s.monitoredLists.removeAll { $0 == list }
        if on { s.monitoredLists.append(list) }
        shared = s
    }

    /// Follow renamed lists: each Mac remembers the calendar ID of every monitored list; if a monitored
    /// list disappears but its ID now has another title, the shared choice is updated to the new name.
    func reconcileLists(_ available: [ListInfo]) {
        var ids = (defaults.dictionary(forKey: "listIDs") as? [String: String]) ?? [:]   // id → "account\u{1F}title"
        func key(_ ref: ListRef) -> String { ref.accountTitle + "\u{1F}" + ref.listTitle }
        let byID = Dictionary(available.map { ($0.calendarID, $0.ref) }, uniquingKeysWith: { a, _ in a })
        let current = Set(available.map(\.ref))
        var lists = shared.monitoredLists
        var renamed = false
        for (index, ref) in lists.enumerated() where !current.contains(ref) {
            if let id = ids.first(where: { $0.value == key(ref) })?.key, let now = byID[id], !lists.contains(now) {
                logger.notice("List renamed: \(ref.listTitle, privacy: .private) → \(now.listTitle, privacy: .private)")
                lists[index] = now
                renamed = true
            }
        }
        if renamed { shared.monitoredLists = lists }
        for info in available where !info.calendarID.isEmpty { ids[info.calendarID] = key(info.ref) }
        ids = ids.filter { byID[$0.key] != nil }
        defaults.set(ids, forKey: "listIDs")
    }

    // MARK: Storage

    private func save(_ mac: MacRecord) {
        write(mac, forKey: Self.macKeyPrefix + mac.id)
        macs = loadMacs()
        changed()
    }

    private func loadMacs() -> [MacRecord] {
        kvs.allKeys.filter { $0.hasPrefix(Self.macKeyPrefix) }
            .compactMap { Self.decode(MacRecord.self, kvs.data(forKey: $0)) }
            .sorted { a, b in
                if (a.id == thisMacID) != (b.id == thisMacID) { return a.id == thisMacID }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    private func saveLocal() {
        defaults.set(local.enabled, forKey: "local.enabled")
        defaults.set(local.cooldownMinutes, forKey: "local.cooldownMinutes")
    }

    private func write(_ value: some Encodable, forKey key: String) {
        guard let data = try? Self.encoder.encode(value) else { return }
        kvs.set(data, forKey: key)
    }

    private func changed() { onChange() }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = .sortedKeys
        return e
    }()

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(type, from: data)
    }
}
