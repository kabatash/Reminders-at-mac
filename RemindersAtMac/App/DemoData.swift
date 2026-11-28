import Foundation
import RemindersAtMacCore
import RemindersAtMacKit

/// Example data for screenshots: `open RemindersAtMac.app --args -demoData YES -initialTab N`.
/// Everything lives in memory and a throwaway defaults suite: real settings, history and
/// reminders are never read or written, and nothing fires.
@MainActor
enum DemoData {
    static func makeEngine() -> Engine {
        let suite = "demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let now = Date()
        let kvs = MemoryKeyValueStore()   // shared by the two "Macs" below, like iCloud
        let settings = SettingsStore(kvs: kvs, defaults: defaults, thisMacID: "anna-mbp")
        settings.register(name: "Anna’s MacBook Pro", model: "MacBook Pro (14-inch, 2024)",
                          networkName: "Annas-MacBook-Pro", now: now)
        settings.addAlias("laptop", toMac: "anna-mbp")

        let studio = SettingsStore(kvs: kvs, defaults: defaults, thisMacID: "studio")
        studio.register(name: "Mac Studio", model: "Mac Studio (2025)", networkName: "Mac-Studio",
                        now: now.addingTimeInterval(-2 * 86_400))
        studio.addAlias("studio", toMac: "studio")
        settings.reloadFromCloud(reason: nil)

        let lists = [
            ListInfo(ref: ListRef(listTitle: "Reminders", accountTitle: "iCloud"), colorHex: "#0A84FF"),
            ListInfo(ref: ListRef(listTitle: "Home", accountTitle: "iCloud"), colorHex: "#FF9F0A"),
            ListInfo(ref: ListRef(listTitle: "Work", accountTitle: "iCloud"), colorHex: "#BF5AF2"),
            ListInfo(ref: ListRef(listTitle: "Shopping", accountTitle: "iCloud"), colorHex: "#30D158"),
            ListInfo(ref: ListRef(listTitle: "Family", accountTitle: "iCloud"), colorHex: "#FF375F"),
            ListInfo(ref: ListRef(listTitle: "Scratch", accountTitle: "On My Mac"), colorHex: "#8E8E93", isLocal: true),
        ]
        settings.setMonitored(lists[3].ref, false, available: lists.map(\.ref))
        settings.setMonitored(lists[5].ref, false, available: lists.map(\.ref))

        let calendar = Calendar.current
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        func todayAt(_ hour: Int) -> DateComponents {
            var c = today; c.hour = hour; c.minute = 0; return c
        }
        let statuses: [Engine.StatusRow] = [
            .init(id: "1", title: "Back up photos @mac", listTitle: "Home", due: nil, status: .willFire),
            .init(id: "2", title: "Update Xcode @macbookpro", listTitle: "Work", due: todayAt(9), status: .willFire),
            .init(id: "3", title: "Call bank @computer", listTitle: "Reminders", due: nil,
                  status: .coolingDown(until: now.addingTimeInterval(15 * 60))),
            .init(id: "4", title: "Pay invoice @mac", listTitle: "Work", due: todayAt(22),
                  status: .notDueUntil(calendar.date(from: todayAt(22)) ?? now)),
        ]

        let log = ActivityLog(defaults: defaults)
        log.add(ActivityEntry(date: now.addingTimeInterval(-7 * 3600), trigger: .launch, outcome: "After 3 min",
                              fired: ["Back up photos @mac", "Call bank @computer"], delayMinutes: 3))
        log.add(ActivityEntry(date: now.addingTimeInterval(-95 * 60), trigger: .unlock, outcome: "Cancelled — screen locked",
                              fired: [], cancelReason: "screen locked"))
        log.add(ActivityEntry(date: now.addingTimeInterval(-15 * 60), trigger: .unlock, outcome: "After 3 min",
                              fired: ["Call bank @computer"], delayMinutes: 3))

        let engine = Engine(settings: settings, log: log)
        engine.showPreviewData(lists: lists, statuses: statuses)
        return engine
    }
}
