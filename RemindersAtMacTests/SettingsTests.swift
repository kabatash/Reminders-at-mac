import XCTest
@testable import RemindersAtMac

final class SharedSettingsTests: XCTestCase {
    func testDefaults() {
        let s = SharedSettings()
        XCTAssertEqual(s.delayMinutes, 3)
        XCTAssertEqual(s.dueRule, .onlyOnceDue)
        XCTAssertFalse(s.monitorAllLists)
        XCTAssertEqual(s.monitoredLists, [])
        XCTAssertEqual(s.genericTags, ["@mac", "@computer"])
        XCTAssertFalse(s.searchNotes)
    }

    func testMissingAndUnknownKeysTolerated() throws {
        let json = #"{"delayMinutes": 5, "someFutureSetting": true}"#
        let s = try JSONDecoder().decode(SharedSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.delayMinutes, 5)
        XCTAssertEqual(s.genericTags, ["@mac", "@computer"])
    }

    func testRoundTrip() throws {
        var s = SharedSettings()
        s.monitoredLists = [ListRef(listTitle: "Home", accountTitle: "iCloud")]
        s.dueRule = .anyTime
        XCTAssertEqual(try JSONDecoder().decode(SharedSettings.self, from: JSONEncoder().encode(s)), s)
    }
}

final class MacRegistryTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNewMacGetsDefaultAlias() {
        let (record, changed) = MacRegistry.register(existing: nil, id: "a", name: "Rob's MacBook Pro",
                                                     model: "Mac15,7", networkName: "Robs-MacBook-Pro", now: now)
        XCTAssertTrue(changed)
        XCTAssertEqual(record.aliases, ["macbookpro"])
        XCTAssertEqual(record.matchingAliases, ["macbookpro", "robsmacbookpro"])
    }

    func testExistingMacKeepsEditedAliasesAndOnlyTouchesLastSeenHourly() {
        var existing = MacRegistry.register(existing: nil, id: "a", name: "Rob's Mac mini", model: "Mac16,11",
                                            networkName: "Robs-Mac-mini", now: now).record
        existing.aliases = ["mini", "desk"]
        let soon = MacRegistry.register(existing: existing, id: "a", name: "Rob's Mac mini", model: "Mac16,11",
                                        networkName: "Robs-Mac-mini", now: now.addingTimeInterval(600))
        XCTAssertFalse(soon.changed)
        let later = MacRegistry.register(existing: existing, id: "a", name: "Rob's Mac mini", model: "Mac16,11",
                                         networkName: "Robs-Mac-mini", now: now.addingTimeInterval(3601))
        XCTAssertTrue(later.changed)
        XCTAssertEqual(later.record.aliases, ["mini", "desk"])
        XCTAssertEqual(later.record.lastSeen, now.addingTimeInterval(3601))
    }

    func testRenameIsWritten() {
        let existing = MacRegistry.register(existing: nil, id: "a", name: "Old", model: "M", networkName: "Old", now: now).record
        let renamed = MacRegistry.register(existing: existing, id: "a", name: "New", model: "M", networkName: "New",
                                           now: now.addingTimeInterval(60))
        XCTAssertTrue(renamed.changed)
        XCTAssertEqual(renamed.record.name, "New")
        XCTAssertEqual(renamed.record.aliases, ["old"], "user-visible aliases aren't rewritten on rename")
    }

    func testConflicts() {
        let a = MacRecord(id: "a", name: "A", model: "", aliases: ["studio", "desk"], networkName: "A-net", lastSeen: now)
        let b = MacRecord(id: "b", name: "B", model: "", aliases: ["Desk"], networkName: "B-net", lastSeen: now)
        XCTAssertEqual(MacRegistry.conflicts(in: [a, b]), ["desk": ["a", "b"]])
    }

    func testAddAlias() {
        var mac = MacRecord(id: "a", name: "A", model: "", aliases: ["studio"], networkName: "Robs-Studio", lastSeen: now)
        XCTAssertTrue(MacRegistry.addAlias("@Desk-Mac", to: &mac))
        XCTAssertEqual(mac.aliases, ["studio", "deskmac"])
        XCTAssertFalse(MacRegistry.addAlias("@studio", to: &mac), "duplicate")
        XCTAssertFalse(MacRegistry.addAlias("@robs-studio", to: &mac), "already the network name")
        XCTAssertFalse(MacRegistry.addAlias("@", to: &mac), "empty")
    }

    func testCheckConfigUsesThisAndOtherMacs() {
        let me = MacRecord(id: "me", name: "Mini", model: "", aliases: ["macmini"], networkName: "Robs-Mac-mini", lastSeen: now)
        let other = MacRecord(id: "o", name: "MBP", model: "", aliases: ["macbookpro"], networkName: "Robs-MBP", lastSeen: now)
        var local = LocalSettings()
        local.cooldownMinutes = 60
        let config = CheckConfig(shared: SharedSettings(), local: local, thisMac: me, otherMacs: [other])
        XCTAssertEqual(config.thisMacAliases, ["macmini", "robsmacmini"])
        XCTAssertEqual(config.otherMacAliases, ["macbookpro", "robsmbp"])
        XCTAssertEqual(config.cooldownMinutes, 60)
        XCTAssertEqual(config.matcher.decide(title: "x @macbookpro", notes: nil, searchNotes: false), .otherMac(tag: "macbookpro"))
        XCTAssertEqual(config.matcher.decide(title: "x @MacMini", notes: nil, searchNotes: false), .thisMac(tag: "macmini"))
    }
}

@MainActor
final class SettingsStoreTests: XCTestCase {
    func makeDefaults() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testSharedSettingsSyncBetweenMacsButLocalDoesNot() {
        let cloud = MemoryKeyValueStore()
        let macA = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "a")
        let macB = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "b")
        macA.register(name: "Rob's Mac mini", model: "Mac16,11", networkName: "Robs-Mac-mini")
        macB.register(name: "Rob's MacBook Pro", model: "Mac15,7", networkName: "Robs-MacBook-Pro")

        macA.shared.delayMinutes = 10
        macA.local.cooldownMinutes = 120
        macB.reloadFromCloud(reason: 0)

        XCTAssertEqual(macB.shared.delayMinutes, 10)
        XCTAssertEqual(macB.local.cooldownMinutes, 30)
        XCTAssertEqual(macB.macs.map(\.id), ["b", "a"], "this Mac first")
        XCTAssertEqual(macB.checkConfig.otherMacAliases, ["macmini", "robsmacmini"])
    }

    func testAliasEditedFromAnotherMac() {
        let cloud = MemoryKeyValueStore()
        let macA = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "a")
        let macB = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "b")
        macA.register(name: "Rob's Mac mini", model: "", networkName: "Robs-Mac-mini")
        macB.reloadFromCloud(reason: 0)
        macB.addAlias("@desk", toMac: "a")
        macA.reloadFromCloud(reason: 0)
        XCTAssertEqual(macA.thisMac?.aliases, ["macmini", "desk"])
        XCTAssertTrue(macA.checkConfig.thisMacAliases.contains("desk"))
    }

    func testForgetOtherMacButNotThisOne() {
        let cloud = MemoryKeyValueStore()
        let macA = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "a")
        let macB = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "b")
        macA.register(name: "A", model: "", networkName: "A")
        macB.register(name: "B", model: "", networkName: "B")
        macA.reloadFromCloud(reason: 0)
        macA.forgetMac("a")
        XCTAssertEqual(macA.macs.count, 2)
        macA.forgetMac("b")
        XCTAssertEqual(macA.macs.map(\.id), ["a"])
    }

    func testLocalSettingsPersist() {
        let defaults = makeDefaults()
        let store = SettingsStore(kvs: MemoryKeyValueStore(), defaults: defaults, thisMacID: "a")
        store.local.enabled = false
        store.local.cooldownMinutes = 15
        let reopened = SettingsStore(kvs: MemoryKeyValueStore(), defaults: defaults, thisMacID: "a")
        XCTAssertEqual(reopened.local, LocalSettings(enabled: false, cooldownMinutes: 15))
    }

    func testMonitoredLists() {
        let store = SettingsStore(kvs: MemoryKeyValueStore(), defaults: makeDefaults(), thisMacID: "a")
        let home = ListRef(listTitle: "Home", accountTitle: "iCloud")
        XCTAssertFalse(store.isMonitored(home))
        store.setMonitored(home, true)
        XCTAssertTrue(store.isMonitored(home))
        XCTAssertEqual(store.checkConfig.monitoredLists, [home])
        store.setMonitored(home, false)
        XCTAssertFalse(store.isMonitored(home))
        store.shared.monitorAllLists = true
        XCTAssertTrue(store.isMonitored(home))
    }
}
