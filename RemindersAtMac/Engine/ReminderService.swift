@preconcurrency import EventKit
import Foundation
import os

/// Talks to Reminders: fetches tagged reminders, fires them by adding a temporary alarm,
/// and removes that alarm again later (DESIGN §1.3).
actor ReminderService {
    /// An alarm we added. Alarms can't carry metadata, so this is how we know which one is ours.
    struct AlarmRecord: Codable, Hashable, Sendable {
        let reminderID: String
        let alarmDate: Date
        let firedAt: Date
    }

    struct CheckOutcome: Sendable {
        var fired: [String] = []
        /// Qualifying reminders not fired because of the per-check cap.
        var skipped: [String] = []
        var failed: [String] = []
        var noAccess = false
    }

    static let leadTime: TimeInterval = 15
    static let cleanupAfter: TimeInterval = 10 * 60
    static let maxPerCheck = 10

    private let store = EKEventStore()
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "reminders")
    private var records: [AlarmRecord]
    private var cooldown: CooldownTable
    private var scheduledCleanups: Set<AlarmRecord> = []

    private static let recordsKey = "alarmRecords.v1"
    private static let cooldownKey = "cooldown.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        records = defaults.data(forKey: Self.recordsKey)
            .flatMap { try? JSONDecoder().decode([AlarmRecord].self, from: $0) } ?? []
        cooldown = defaults.data(forKey: Self.cooldownKey)
            .flatMap { try? JSONDecoder().decode(CooldownTable.self, from: $0) } ?? CooldownTable()
    }

    // MARK: Access

    nonisolated static var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    func requestAccess() async -> Bool {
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
    func reminders(config: CheckConfig) async -> [ReminderSnapshot] {
        guard Self.hasAccess else { return [] }
        let calendars: [EKCalendar]?
        if config.monitorAllLists {
            calendars = nil
        } else {
            let wanted = Set(config.monitoredLists)
            calendars = store.calendars(for: .reminder).filter {
                wanted.contains(ListRef(listTitle: $0.title, accountTitle: $0.source?.title ?? ""))
            }
            if calendars?.isEmpty ?? true { return [] }
        }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
        return await withCheckedContinuation { continuation in
            // EventKit calls back on a background queue: the closure must not be actor-isolated.
            store.fetchReminders(matching: predicate) { @Sendable reminders in
                continuation.resume(returning: (reminders ?? []).map(ReminderSnapshot.init))
            }
        }
    }

    /// All Reminders lists on this Mac, grouped by account then title.
    func availableLists() -> [ListInfo] {
        guard Self.hasAccess else { return [] }
        return store.calendars(for: .reminder).map { calendar in
            ListInfo(ref: ListRef(listTitle: calendar.title, accountTitle: calendar.source?.title ?? ""),
                     calendarID: calendar.calendarIdentifier,
                     colorHex: Self.hex(calendar.cgColor),
                     isLocal: calendar.source?.sourceType == .local)
        }
        .sorted { ($0.ref.accountTitle, $0.ref.listTitle) < ($1.ref.accountTitle, $1.ref.listTitle) }
    }

    private static func hex(_ color: CGColor?) -> String? {
        guard let color, let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let c = srgb.components, c.count >= 3 else { return nil }
        return String(format: "#%02X%02X%02X", Int(c[0] * 255), Int(c[1] * 255), Int(c[2] * 255))
    }

    /// Matching reminders and their status, for the Activity tab.
    func statuses(config: CheckConfig, now: Date = .now) async -> [(ReminderSnapshot, ReminderStatus)] {
        let qualifier = config.qualifier
        return await reminders(config: config).compactMap { reminder in
            let status = qualifier.status(of: reminder, now: now, cooldown: cooldown)
            if case .notMatched = status { return nil }
            return (reminder, status)
        }
    }

    // MARK: Checking and firing

    func runCheck(config: CheckConfig, now: Date = .now) async -> CheckOutcome {
        var outcome = CheckOutcome()
        guard Self.hasAccess else { outcome.noAccess = true; return outcome }
        sweep(now: now)

        let qualifier = config.qualifier
        let qualifying = await reminders(config: config).filter {
            qualifier.status(of: $0, now: now, cooldown: cooldown) == .willFire
        }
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

    /// Adds `EKAlarm(absoluteDate: now + 15 s)`. Returns nil if the reminder is gone or already completed.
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

    /// On launch: remove overdue alarms now, and schedule removal for the rest.
    func resumeCleanup(now: Date = .now) {
        sweep(now: now)
        records.forEach(scheduleCleanup)
    }

    /// Remove every recorded alarm whose time is up.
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

    /// Removes only the alarm whose date matches our record (±1 s). Never touches anything else.
    /// Reminders may already have deleted it (e.g. when its notification was dismissed) — that counts as done.
    /// Time to remove: 10 min after firing, or right away if the clock has gone back past the fire time.
    static func isDue(_ record: AlarmRecord, now: Date) -> Bool {
        let age = now.timeIntervalSince(record.firedAt)
        return age >= cleanupAfter || age < -60
    }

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
}

extension ReminderSnapshot {
    init(_ reminder: EKReminder) {
        self.init(id: reminder.calendarItemIdentifier,
                  title: reminder.title ?? "",
                  notes: reminder.notes,
                  due: reminder.dueDateComponents,
                  isCompleted: reminder.isCompleted,
                  listTitle: reminder.calendar?.title ?? "",
                  accountTitle: reminder.calendar?.source?.title ?? "")
    }
}
