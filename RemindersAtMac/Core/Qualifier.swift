import Foundation

/// An EventKit-free copy of the reminder fields the engine needs.
struct ReminderSnapshot: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let notes: String?
    let due: DateComponents?
    let isCompleted: Bool
    let listTitle: String
    let accountTitle: String
}

/// A list identified the same way on every Mac (calendar identifiers can differ between Macs).
struct ListRef: Codable, Hashable, Sendable {
    let listTitle: String
    let accountTitle: String
}

/// A Reminders list as shown in the Lists tab.
struct ListInfo: Identifiable, Hashable, Sendable {
    var id: ListRef { ref }
    let ref: ListRef
    /// EventKit's identifier on this Mac (differs between Macs; used only to follow renames).
    var calendarID: String = ""
    let colorHex: String?
    /// "On My Mac" list — exists on this Mac only.
    let isLocal: Bool
}

/// Where a reminder stands on this Mac right now (drives firing and the Activity tab).
enum ReminderStatus: Equatable, Sendable {
    case willFire
    case coolingDown(until: Date)
    case notDueUntil(Date)
    case notMatched(MatchDecision)
    case completed
}

/// Applies DESIGN §1.2 rules 1, 3, 4 and 5 (rule 2, the list filter, is applied when fetching).
struct Qualifier: Sendable {
    let matcher: Matcher
    let dueRule: DueRule
    let searchNotes: Bool
    let cooldownMinutes: Int
    var calendar: Calendar = .current

    func status(of reminder: ReminderSnapshot, now: Date, cooldown: CooldownTable) -> ReminderStatus {
        if reminder.isCompleted { return .completed }
        let decision = matcher.decide(title: reminder.title, notes: reminder.notes, searchNotes: searchNotes)
        guard decision.fires else { return .notMatched(decision) }
        if !dueRule.qualifies(due: reminder.due, now: now, calendar: calendar) {
            let start = reminder.due.flatMap { DueDate.start(of: $0, calendar: calendar) } ?? now
            return .notDueUntil(start)
        }
        if let left = cooldown.remaining(for: reminder.id, now: now, minutes: cooldownMinutes) {
            return .coolingDown(until: now.addingTimeInterval(left))
        }
        return .willFire
    }
}
