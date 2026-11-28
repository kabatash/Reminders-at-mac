@preconcurrency import EventKit
import Foundation
import RemindersAtMacCore

/// Talks to Reminders through EventKit: fetches reminders, **fires** one by adding a temporary
/// alarm, and removes that alarm again later.
///
/// ### Why an alarm
/// Adding `EKAlarm(absoluteDate: now + 15 s)` makes Reminders itself deliver the alert, so every app
/// that watches the Reminders database (Reminders on the Mac, iPhone and Watch, Unforgotten, …) sees it.
/// About 10 minutes later the alarm is removed again, leaving the reminder exactly as it was.
///
/// Alarms can't carry metadata, so the service records `{reminder ID, alarm date}` for each alarm it
/// adds and removes only an alarm whose date matches (±1 s). It never touches any other alarm or field.
///
/// ### Concurrency
/// An actor, so EventKit is used from one place at a time. Checks can overlap (e.g. "Test now" during
/// an unlock check), but the cooldown is re-read and recorded with no suspension point in between,
/// so the same reminder can't be fired twice.
///
/// State (alarm records and the cooldown table) is kept in `UserDefaults`, so cleanup survives a quit.
public actor ReminderService {
    /// An alarm this service added.
    public struct AlarmRecord: Codable, Hashable, Sendable {
        public let reminderID: String
        public let alarmDate: Date
        public let firedAt: Date

        public init(reminderID: String, alarmDate: Date, firedAt: Date) {
            self.reminderID = reminderID
            self.alarmDate = alarmDate
            self.firedAt = firedAt
        }
    }

    /// What a check did. Titles are for display.
    public struct CheckOutcome: Sendable {
        public var fired: [String] = []
        /// Qualifying reminders not fired because of ``maxPerCheck``.
        public var skipped: [String] = []
        public var failed: [String] = []
        public var noAccess = false
    }

    /// The alarm is set this far in the future (gives iCloud a moment to sync it to other devices).
    public static let leadTime: TimeInterval = 15
    /// Our alarm is removed this long after firing.
    public static let cleanupAfter: TimeInterval = 10 * 60
    /// At most this many reminders are fired per check; the rest are reported in ``CheckOutcome/skipped``.
    public static let maxPerCheck = 10

    private let store = EKEventStore()
    private let defaults: UserDefaults
    private let logger = Log.logger("reminders")
    private var records: [AlarmRecord]
    private var cooldown: CooldownTable
    private var scheduledCleanups: Set<AlarmRecord> = []

    private static let recordsKey = "alarmRecords.v1"
    private static let cooldownKey = "cooldown.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        records = defaults.data(forKey: Self.recordsKey)
            .flatMap { try? JSONDecoder().decode([AlarmRecord].self, from: $0) } ?? []
        cooldown = defaults.data(forKey: Self.cooldownKey)
            .flatMap { try? JSONDecoder().decode(CooldownTable.self, from: $0) } ?? CooldownTable()
    }

    // MARK: Access

    public nonisolated static var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    /// Asks for full access to Reminders (shows the system prompt the first time).
    public func requestAccess() async -> Bool {
        if Self.hasAccess { return true }
        do {
            return try await store.requestFullAccessToReminders()
        } catch {
            logger.error("Access request failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: Reading

    /// Incomplete reminders in the monitored lists.
    public func reminders(config: CheckConfig) async -> [ReminderSnapshot] {
        guard Self.hasAccess else { return [] }
        let calendars: [EKCalendar]?
        if config.monitorAllLists {
            calendars = nil
        } else {
            let wanted = Set(config.monitoredLists)
            let matching = store.calendars(for: .reminder).filter {
                wanted.contains(ListRef(listTitle: $0.title, accountTitle: $0.source?.title ?? ""))
            }
            // An empty array would mean "all calendars" to EventKit, so stop here.
            if matching.isEmpty { return [] }
            calendars = matching
        }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
        return await withCheckedContinuation { continuation in
            // EventKit calls back on a background queue, so the closure must not be actor-isolated
            // (Swift 6 would otherwise trap on the isolation check).
            store.fetchReminders(matching: predicate) { @Sendable reminders in
                continuation.resume(returning: (reminders ?? []).map(ReminderSnapshot.init))
            }
        }
    }

    /// All Reminders lists on this Mac, sorted by account then title.
    public func availableLists() -> [ListInfo] {
        guard Self.hasAccess else { return [] }
        return store.calendars(for: .reminder).map { calendar in
            ListInfo(ref: ListRef(listTitle: calendar.title, accountTitle: calendar.source?.title ?? ""),
                     calendarID: calendar.calendarIdentifier,
                     colorHex: Self.hex(calendar.cgColor),
                     isLocal: calendar.source?.sourceType == .local)
        }
        .sorted { ($0.ref.accountTitle, $0.ref.listTitle) < ($1.ref.accountTitle, $1.ref.listTitle) }
    }

    /// Matching reminders and their status (for an "Activity" style view). Unmatched ones are left out.
    public func statuses(config: CheckConfig, now: Date = .now) async -> [(ReminderSnapshot, ReminderStatus)] {
        let qualifier = config.qualifier
        return await reminders(config: config).compactMap { reminder in
            let status = qualifier.status(of: reminder, now: now, cooldown: cooldown)
            if case .notMatched = status { return nil }
            return (reminder, status)
        }
    }

    // MARK: Checking and firing

    /// Runs one check: removes expired alarms, then fires every qualifying reminder (up to ``maxPerCheck``).
    public func runCheck(config: CheckConfig, now: Date = .now) async -> CheckOutcome {
        var outcome = CheckOutcome()
        guard Self.hasAccess else { outcome.noAccess = true; return outcome }
        sweep(now: now)

        let fetched = await reminders(config: config)
        // From here to the end there is no `await`: the cooldown read and update are atomic on the actor.
        let qualifier = config.qualifier
        let qualifying = fetched.filter { qualifier.status(of: $0, now: now, cooldown: cooldown) == .willFire }
        for reminder in qualifying.prefix(Self.maxPerCheck) {
            do {
                if let record = try fire(id: reminder.id, now: now) {
                    records.append(record)
                    cooldown.record(reminder.id, at: now)
                    outcome.fired.append(reminder.title)
                    scheduleCleanup(record)
                } else {
                    // Completed or deleted since we fetched it: nothing to do.
                    logger.notice("Skipped \(reminder.id, privacy: .public): gone or completed before firing")
                }
            } catch {
                logger.error("Fire failed for \(reminder.title, privacy: .private): \(error.localizedDescription, privacy: .public)")
                outcome.failed.append(reminder.title)
            }
        }
        outcome.skipped = qualifying.dropFirst(Self.maxPerCheck).map(\.title)
        cooldown.prune(now: now, olderThan: 24 * 3600)
        persist()
        logger.notice("Check: fired \(outcome.fired.count), skipped \(outcome.skipped.count), failed \(outcome.failed.count)")
        return outcome
    }

    /// Adds `EKAlarm(absoluteDate: now + leadTime)`. Returns nil if the reminder is gone or already completed.
    private func fire(id: String, now: Date) throws -> AlarmRecord? {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder, !reminder.isCompleted else {
            return nil
        }
        let alarmDate = now.addingTimeInterval(Self.leadTime)
        reminder.addAlarm(EKAlarm(absoluteDate: alarmDate))
        try store.save(reminder, commit: true)
        logger.notice("Fired \(id, privacy: .public), alarm at \(alarmDate, privacy: .public)")
        return AlarmRecord(reminderID: id, alarmDate: alarmDate, firedAt: now)
    }

    // MARK: Cleanup

    /// Call at launch: removes alarms whose time is up and schedules removal of the rest.
    public func resumeCleanup(now: Date = .now) {
        sweep(now: now)
        records.forEach(scheduleCleanup)
    }

    /// True when a record's alarm should be removed: ``cleanupAfter`` after firing, or straight away
    /// if the clock has gone back past the fire time (so it can't be postponed indefinitely).
    public static func isDue(_ record: AlarmRecord, now: Date) -> Bool {
        let age = now.timeIntervalSince(record.firedAt)
        return age >= cleanupAfter || age < -60
    }

    private func sweep(now: Date) {
        guard Self.hasAccess else { return }   // keep records until access is back
        for record in records where Self.isDue(record, now: now) {
            cleanup(record)
        }
    }

    private func scheduleCleanup(_ record: AlarmRecord) {
        guard scheduledCleanups.insert(record).inserted else { return }
        let delay = min(Self.cleanupAfter, max(0, record.firedAt.addingTimeInterval(Self.cleanupAfter).timeIntervalSinceNow))
        Task {
            try? await Task.sleep(for: .seconds(delay))
            self.cleanup(record)
        }
    }

    /// Removes only the alarm whose date matches the record (±1 s); never touches anything else.
    /// Reminders may already have deleted it (e.g. when its notification was dismissed): that counts as done.
    private func cleanup(_ record: AlarmRecord) {
        guard records.contains(record) else { return }
        guard Self.hasAccess else {
            // Without access every reminder looks deleted; keep the record and retry later.
            scheduledCleanups.remove(record)
            logger.notice("Cleanup postponed: no Reminders access")
            return
        }
        defer { persist() }
        guard let reminder = store.calendarItem(withIdentifier: record.reminderID) as? EKReminder else {
            records.removeAll { $0 == record }
            scheduledCleanups.remove(record)
            return
        }
        let ours = (reminder.alarms ?? []).filter { alarm in
            guard let date = alarm.absoluteDate else { return false }
            return abs(date.timeIntervalSince(record.alarmDate)) <= 1
        }
        if !ours.isEmpty {
            ours.forEach(reminder.removeAlarm)
            do {
                try store.save(reminder, commit: true)
            } catch {
                logger.error("Cleanup save failed (will retry): \(error.localizedDescription, privacy: .public)")
                scheduledCleanups.remove(record)
                return
            }
        }
        records.removeAll { $0 == record }
        scheduledCleanups.remove(record)
        logger.notice("Cleaned up \(record.reminderID, privacy: .public): removed \(ours.count)")
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.recordsKey) }
        if let data = try? JSONEncoder().encode(cooldown) { defaults.set(data, forKey: Self.cooldownKey) }
    }

    private static func hex(_ color: CGColor?) -> String? {
        guard let color, let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: sRGB, intent: .defaultIntent, options: nil),
              let c = converted.components, c.count >= 3 else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c[0]), byte(c[1]), byte(c[2]))
    }
}

extension ReminderSnapshot {
    /// Copies the fields the logic needs from an EventKit reminder.
    ///
    /// Note: `calendarItemIdentifier` is stable on one device but can change after a full re-sync;
    /// the worst case is a reminder firing again before its cooldown ends.
    public init(_ reminder: EKReminder) {
        self.init(id: reminder.calendarItemIdentifier,
                  title: reminder.title ?? "",
                  notes: reminder.notes,
                  due: reminder.dueDateComponents,
                  isCompleted: reminder.isCompleted,
                  listTitle: reminder.calendar?.title ?? "",
                  accountTitle: reminder.calendar?.source?.title ?? "")
    }
}
