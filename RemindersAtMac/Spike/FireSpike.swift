@preconcurrency import EventKit
import Foundation
import Observation
import os

/// Phase 1 spike: prove that adding a temporary absolute alarm makes Reminders fire.
/// Throwaway code — the real engine (Phase 2) replaces it.
@MainActor
@Observable
final class FireSpike {
    struct Item: Identifiable, Hashable {
        let id: String
        let label: String
    }

    /// What we need to undo an alarm we added (persisted, so a quit/crash is swept on next launch).
    struct Record: Codable, Hashable {
        let reminderID: String
        let alarmDate: Date
        let firedAt: Date
        let usedFallback: Bool
        let originalDue: DateComponents?
        let before: String
    }

    var accessText = "Not requested"
    var items: [Item] = []
    var selectedID: String?
    var leadSeconds = 15
    var useFallbackDueDate = false
    var removeAfterSeconds = 120
    var log: [String] = []
    private(set) var records: [Record] = [] { didSet { saveRecords() } }

    private let store = EKEventStore()
    private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "spike")
    private let recordsKey = "spike.records"
    private var observer: NSObjectProtocol?

    init() {
        if let data = UserDefaults.standard.data(forKey: recordsKey),
           let saved = try? JSONDecoder().decode([Record].self, from: data) {
            records = saved
        }
    }

    func start() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        Task { await requestAccess() }
    }

    func requestAccess() async {
        do {
            let granted = try await store.requestFullAccessToReminders()
            accessText = granted ? "Full access granted" : "Denied — enable in System Settings › Privacy & Security › Reminders"
            add("Access: \(accessText)")
            if granted {
                reload()
                sweep(onlyExpired: true)
            }
        } catch {
            accessText = "Error: \(error.localizedDescription)"
            add(accessText)
        }
    }

    func reload() {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { @Sendable [weak self] reminders in
            let list = (reminders ?? []).filter { ($0.title ?? "").contains("@") }.map { r in
                Item(id: r.calendarItemIdentifier, label: Self.label(for: r))
            }.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
            Task { @MainActor in
                guard let self else { return }
                self.items = list
                if self.selectedID == nil || !list.contains(where: { $0.id == self.selectedID }) {
                    self.selectedID = list.first?.id
                }
            }
        }
    }

    // MARK: Fire

    func fireTest() {
        guard let id = selectedID, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            add("No reminder selected"); return
        }
        let now = Date()
        let alarmDate = now.addingTimeInterval(TimeInterval(leadSeconds))
        let before = Self.snapshot(reminder, ignoring: records.map(\.alarmDate))
        let originalDue = reminder.dueDateComponents

        reminder.addAlarm(EKAlarm(absoluteDate: alarmDate))
        if useFallbackDueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: alarmDate)
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            add("Save failed: \(error.localizedDescription)"); return
        }

        let record = Record(reminderID: id, alarmDate: alarmDate, firedAt: now, usedFallback: useFallbackDueDate,
                            originalDue: originalDue, before: before)
        records.append(record)
        add("FIRED “\(reminder.title ?? "")” — alarm at \(Self.time(alarmDate)) (+\(leadSeconds) s)"
            + (useFallbackDueDate ? ", fallback due date set" : "")
            + ". Removing in \(removeAfterSeconds) s.")
        add("  while alarm exists: \(Self.snapshot(reminder, ignoring: []))")

        let delay = removeAfterSeconds
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            self?.cleanup(record)
        }
    }

    // MARK: Cleanup

    /// Removes every recorded alarm (or only those past their removal time).
    func sweep(onlyExpired: Bool) {
        let cutoff = Date().addingTimeInterval(-TimeInterval(removeAfterSeconds))
        for record in records where !onlyExpired || record.firedAt <= cutoff {
            cleanup(record)
        }
    }

    private func cleanup(_ record: Record) {
        guard records.contains(record) else { return }
        defer { records.removeAll { $0 == record } }
        store.refreshSourcesIfNecessary()
        guard let reminder = store.calendarItem(withIdentifier: record.reminderID) as? EKReminder else {
            add("Cleanup: reminder \(record.reminderID) no longer exists"); return
        }
        let ours = (reminder.alarms ?? []).filter { alarm in
            guard let d = alarm.absoluteDate else { return false }
            return abs(d.timeIntervalSince(record.alarmDate)) <= 1
        }
        ours.forEach { reminder.removeAlarm($0) }
        if record.usedFallback {
            reminder.dueDateComponents = record.originalDue
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            add("Cleanup save failed: \(error.localizedDescription)"); return
        }
        let after = Self.snapshot(reminder, ignoring: records.filter { $0 != record }.map(\.alarmDate))
        add("CLEANED “\(reminder.title ?? "")” — removed \(ours.count) alarm(s). "
            + (after == record.before ? "Reminder is exactly as before ✅" : "Reminder CHANGED ⚠️"))
        if after != record.before {
            add("  before: \(record.before)")
            add("  after:  \(after)")
        }
    }

    // MARK: Helpers

    private func add(_ line: String) {
        logger.notice("\(line, privacy: .public)")
        log.insert("\(Self.time(Date()))  \(line)", at: 0)
    }

    private func saveRecords() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: recordsKey)
        }
    }

    nonisolated private static func label(for r: EKReminder) -> String {
        let due: String
        if let c = r.dueDateComponents {
            due = c.hour == nil ? "due \(dateOnly(c))" : "due \(dateOnly(c)) \(String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0))"
        } else {
            due = "undated"
        }
        return "\(r.title ?? "(no title)")  —  \(r.calendar?.title ?? "?") · \(due)"
    }

    nonisolated private static func dateOnly(_ c: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Fields we care about staying untouched.
    /// `ignoring`: alarm dates of other test fires still pending, so overlapping tests don't look like changes.
    nonisolated private static func snapshot(_ r: EKReminder, ignoring: [Date]) -> String {
        let due = r.dueDateComponents.map { c in
            dateOnly(c) + (c.hour.map { String(format: " %02d:%02d", $0, c.minute ?? 0) } ?? " (date only)")
        } ?? "none"
        let start = r.startDateComponents.map(dateOnly) ?? "none"
        let alarms = (r.alarms ?? []).filter { a in
            guard let d = a.absoluteDate else { return true }
            return !ignoring.contains { abs($0.timeIntervalSince(d)) <= 1 }
        }.map { a in
            if let d = a.absoluteDate { return "abs \(time(d))" }
            if a.structuredLocation != nil { return "location" }
            return "rel \(Int(a.relativeOffset))s"
        }
        return "title=\(r.title ?? "") | due=\(due) | start=\(start) | alarms=\(alarms) | priority=\(r.priority)"
            + " | completed=\(r.isCompleted) | recurrence=\(r.recurrenceRules?.count ?? 0) | notes=\(r.notes?.count ?? 0) chars"
    }

    nonisolated private static func time(_ d: Date) -> String {
        d.formatted(date: .omitted, time: .standard)
    }
}
