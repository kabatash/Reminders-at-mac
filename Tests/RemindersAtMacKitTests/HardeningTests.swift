import XCTest
import RemindersAtMacCore
@testable import RemindersAtMacKit

final class HardeningTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testCooldownNeverLongerThanWindowWhenClockWentBack() {
        var table = CooldownTable()
        table.record("a", at: now.addingTimeInterval(5 * 3600))   // "fired" 5 h in the future
        XCTAssertEqual(table.remaining(for: "a", now: now, minutes: 30), 30 * 60)
    }

    func testCleanupDueAfterTenMinutesOrIfClockWentBack() {
        let record = ReminderService.AlarmRecord(reminderID: "r", alarmDate: now.addingTimeInterval(15), firedAt: now)
        XCTAssertFalse(ReminderService.isDue(record, now: now.addingTimeInterval(9 * 60)))
        XCTAssertTrue(ReminderService.isDue(record, now: now.addingTimeInterval(10 * 60)))
        XCTAssertFalse(ReminderService.isDue(record, now: now.addingTimeInterval(-30)), "small clock wobble")
        XCTAssertTrue(ReminderService.isDue(record, now: now.addingTimeInterval(-3600)), "clock went back an hour")
    }
}

@MainActor
final class ListRenameTests: XCTestCase {
    func store() -> SettingsStore {
        let name = "test.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return SettingsStore(kvs: MemoryKeyValueStore(), defaults: d, thisMacID: "a")
    }
    func info(_ title: String, _ id: String) -> ListInfo {
        ListInfo(ref: ListRef(listTitle: title, accountTitle: "iCloud"), calendarID: id, colorHex: nil, isLocal: false)
    }

    func testRenamedListStaysMonitored() {
        let s = store()
        let before = [info("Home", "1"), info("Work", "2")]
        s.setMonitored(before[0].ref, false, available: before.map(\.ref))   // monitor only Work
        s.reconcileLists(before)
        let after = [info("Home", "1"), info("Office", "2")]                 // Work renamed to Office
        s.reconcileLists(after)
        XCTAssertEqual(s.shared.monitoredLists, [ListRef(listTitle: "Office", accountTitle: "iCloud")])
    }

    func testDeletedListLeftAlone() {
        let s = store()
        let before = [info("Home", "1"), info("Work", "2")]
        s.setMonitorAll(false, available: before.map(\.ref))
        s.reconcileLists(before)
        s.reconcileLists([info("Home", "1")])                                 // Work deleted
        XCTAssertEqual(s.shared.monitoredLists.map(\.listTitle), ["Home", "Work"], "kept in case it comes back")
    }
}
