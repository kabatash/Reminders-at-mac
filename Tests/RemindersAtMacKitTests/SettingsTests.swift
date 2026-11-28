import XCTest
import RemindersAtMacCore
@testable import RemindersAtMacKit

final class SharedSettingsTests: XCTestCase {
    func testDefaults() {
        let s = SharedSettings()
        XCTAssertEqual(s.delayMinutes, 3)
        XCTAssertEqual(s.dueRule, .onlyOnceDue)
        XCTAssertTrue(s.monitorAllLists)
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
        let (record, changed) = MacRegistry.register(existing: nil, id: "a", name: "Anna's MacBook Pro",
                                                     model: "Mac15,7", networkName: "Annas-MacBook-Pro", now: now)
        XCTAssertTrue(changed)
        XCTAssertEqual(record.aliases, ["macbookpro"])
        XCTAssertEqual(record.matchingAliases, ["macbookpro", "annasmacbookpro"])
    }

    func testExistingMacKeepsEditedAliasesAndOnlyTouchesLastSeenHourly() {
        var existing = MacRegistry.register(existing: nil, id: "a", name: "Anna's Mac mini", model: "Mac16,11",
                                            networkName: "Annas-Mac-mini", now: now).record
        existing.aliases = ["mini", "desk"]
        let soon = MacRegistry.register(existing: existing, id: "a", name: "Anna's Mac mini", model: "Mac16,11",
                                        networkName: "Annas-Mac-mini", now: now.addingTimeInterval(600))
        XCTAssertFalse(soon.changed)
        let later = MacRegistry.register(existing: existing, id: "a", name: "Anna's Mac mini", model: "Mac16,11",
                                         networkName: "Annas-Mac-mini", now: now.addingTimeInterval(3601))
        XCTAssertTrue(later.changed)
        XCTAssertEqual(later.record.aliases, ["mini", "desk"])
        XCTAssertEqual(later.record.lastSeen, now.addingTimeInterval(3601))
    }

    func testRenameIsWritten() {
        let existing = MacRegistry.register(existing: nil, id: "a", name: "Old Mac", model: "M", networkName: "Old-Net", now: now).record
        let renamed = MacRegistry.register(existing: existing, id: "a", name: "New Mac", model: "M", networkName: "New-Net",
                                           now: now.addingTimeInterval(60))
        XCTAssertTrue(renamed.changed)
        XCTAssertEqual(renamed.record.name, "New Mac")
        XCTAssertEqual(renamed.record.aliases, ["oldmac"], "user-visible aliases aren't rewritten on rename")
    }

    func testAliasSameAsNetworkNameNotDuplicated() {
        let new = MacRegistry.register(existing: nil, id: "a", name: "MacBook Pro", model: "",
                                       networkName: "MacBook-Pro", now: now).record
        XCTAssertEqual(new.aliases, [])
        XCTAssertEqual(new.matchingAliases, ["macbookpro"])
        // An existing record with the duplicate is tidied up.
        var old = new
        old.aliases = ["macbookpro", "desk"]
        let tidied = MacRegistry.register(existing: old, id: "a", name: "MacBook Pro", model: "",
                                          networkName: "MacBook-Pro", now: now.addingTimeInterval(60))
        XCTAssertTrue(tidied.changed)
        XCTAssertEqual(tidied.record.aliases, ["desk"])
    }

    func testConflicts() {
        let a = MacRecord(id: "a", name: "A", model: "", aliases: ["studio", "desk"], networkName: "A-net", lastSeen: now)
        let b = MacRecord(id: "b", name: "B", model: "", aliases: ["Desk"], networkName: "B-net", lastSeen: now)
        XCTAssertEqual(MacRegistry.conflicts(in: [a, b]), ["desk": ["a", "b"]])
    }

    func testAddAlias() {
        var mac = MacRecord(id: "a", name: "A", model: "", aliases: ["studio"], networkName: "Annas-Studio", lastSeen: now)
        XCTAssertTrue(MacRegistry.addAlias("@Desk-Mac", to: &mac))
        XCTAssertEqual(mac.aliases, ["studio", "deskmac"])
        XCTAssertFalse(MacRegistry.addAlias("@studio", to: &mac), "duplicate")
        XCTAssertFalse(MacRegistry.addAlias("@annas-studio", to: &mac), "already the network name")
        XCTAssertFalse(MacRegistry.addAlias("@", to: &mac), "empty")
    }

    func testCheckConfigUsesThisAndOtherMacs() {
        let me = MacRecord(id: "me", name: "Mini", model: "", aliases: ["macmini"], networkName: "Annas-Mac-mini", lastSeen: now)
        let other = MacRecord(id: "o", name: "MBP", model: "", aliases: ["macbookpro"], networkName: "Annas-MBP", lastSeen: now)
        var local = LocalSettings()
        local.cooldownMinutes = 60
        let config = CheckConfig(shared: SharedSettings(), local: local, thisMac: me, otherMacs: [other])
        XCTAssertEqual(config.thisMacAliases, ["macmini", "annasmacmini"])
        XCTAssertEqual(config.otherMacAliases, ["macbookpro", "annasmbp"])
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
        macA.register(name: "Anna's Mac mini", model: "Mac16,11", networkName: "Annas-Mac-mini")
        macB.register(name: "Anna's MacBook Pro", model: "Mac15,7", networkName: "Annas-MacBook-Pro")

        macA.shared.delayMinutes = 10
        macA.local.cooldownMinutes = 120
        macB.reloadFromCloud(reason: 0)

        XCTAssertEqual(macB.shared.delayMinutes, 10)
        XCTAssertEqual(macB.local.cooldownMinutes, 30)
        XCTAssertEqual(macB.macs.map(\.id), ["b", "a"], "this Mac first")
        XCTAssertEqual(macB.checkConfig.otherMacAliases, ["macmini", "annasmacmini"])
    }

    func testAliasEditedFromAnotherMac() {
        let cloud = MemoryKeyValueStore()
        let macA = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "a")
        let macB = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "b")
        macA.register(name: "Anna's Mac mini", model: "", networkName: "Annas-Mac-mini")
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

    let home = ListRef(listTitle: "Home", accountTitle: "iCloud")
    let work = ListRef(listTitle: "Work", accountTitle: "iCloud")
    let local = ListRef(listTitle: "Desk", accountTitle: "On My Mac")
    var all: [ListRef] { [home, work, local] }

    func testAllListsByDefault() {
        let store = SettingsStore(kvs: MemoryKeyValueStore(), defaults: makeDefaults(), thisMacID: "a")
        XCTAssertTrue(store.shared.monitorAllLists)
        XCTAssertTrue(all.allSatisfy(store.isMonitored))
    }

    func testTurningAllOffStartsWithEveryListTicked() {
        let store = SettingsStore(kvs: MemoryKeyValueStore(), defaults: makeDefaults(), thisMacID: "a")
        store.setMonitorAll(false, available: all)
        XCTAssertFalse(store.shared.monitorAllLists)
        XCTAssertTrue(all.allSatisfy(store.isMonitored))
        store.setMonitored(work, false, available: all)
        XCTAssertEqual(all.map(store.isMonitored), [true, false, true])
        // All on and off again: back to everything ticked, matching what was shown while "all" was on.
        store.setMonitorAll(true, available: all)
        XCTAssertTrue(all.allSatisfy(store.isMonitored))
        store.setMonitorAll(false, available: all)
        XCTAssertTrue(all.allSatisfy(store.isMonitored))
    }

    func testUntickingWhileAllOnSwitchesAllOff() {
        let store = SettingsStore(kvs: MemoryKeyValueStore(), defaults: makeDefaults(), thisMacID: "a")
        store.setMonitored(home, false, available: all)
        XCTAssertFalse(store.shared.monitorAllLists)
        XCTAssertEqual(all.map(store.isMonitored), [false, true, true])
        XCTAssertEqual(Set(store.checkConfig.monitoredLists), [work, local])
        store.setMonitored(home, true, available: all)
        XCTAssertEqual(all.map(store.isMonitored), [true, true, true])
    }

    func testListChoiceSyncs() {
        let cloud = MemoryKeyValueStore()
        let macA = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "a")
        let macB = SettingsStore(kvs: cloud, defaults: makeDefaults(), thisMacID: "b")
        macA.setMonitored(home, false, available: all)
        macB.reloadFromCloud(reason: 0)
        XCTAssertEqual(all.map(macB.isMonitored), [false, true, true])
    }
}
