import Foundation

/// An EventKit-free copy of the reminder fields the logic needs.
///
/// Build one from your own reminder model (or from `EKReminder`, see `RemindersAtMacKit`).
public struct ReminderSnapshot: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let notes: String?
    public let due: DateComponents?
    public let isCompleted: Bool
    public let listTitle: String
    public let accountTitle: String

    public init(id: String, title: String, notes: String? = nil, due: DateComponents? = nil,
                isCompleted: Bool = false, listTitle: String = "", accountTitle: String = "") {
        self.id = id
        self.title = title
        self.notes = notes
        self.due = due
        self.isCompleted = isCompleted
        self.listTitle = listTitle
        self.accountTitle = accountTitle
    }
}

/// A Reminders list identified the same way on every Mac.
///
/// EventKit's calendar identifiers differ between devices, so lists are remembered by name and account.
public struct ListRef: Codable, Hashable, Sendable {
    public let listTitle: String
    public let accountTitle: String

    public init(listTitle: String, accountTitle: String) {
        self.listTitle = listTitle
        self.accountTitle = accountTitle
    }
}

/// A Reminders list as shown in a list picker.
public struct ListInfo: Identifiable, Hashable, Sendable {
    public var id: ListRef { ref }
    public let ref: ListRef
    /// EventKit's identifier on this Mac (differs between Macs; used only to follow renames).
    public let calendarID: String
    /// `#RRGGBB`, or nil if unknown.
    public let colorHex: String?
    /// An "On My Mac" list, which exists on this Mac only.
    public let isLocal: Bool

    public init(ref: ListRef, calendarID: String = "", colorHex: String? = nil, isLocal: Bool = false) {
        self.ref = ref
        self.calendarID = calendarID
        self.colorHex = colorHex
        self.isLocal = isLocal
    }
}

/// Where a reminder stands on this Mac right now.
public enum ReminderStatus: Equatable, Sendable {
    /// Would fire if a check ran now.
    case willFire
    /// Fired recently by this Mac; may fire again after `until`.
    case coolingDown(until: Date)
    /// Has a due date in the future and the rule is ``DueRule/onlyOnceDue``.
    case notDueUntil(Date)
    /// Its tags don't match this Mac.
    case notMatched(MatchDecision)
    case completed
}

/// Applies all the per-reminder rules in order: not completed → tags match → due-date rule → cooldown.
///
/// (Which lists are monitored is applied when fetching, before this.)
///
/// ```swift
/// let q = Qualifier(matcher: matcher, dueRule: .onlyOnceDue, searchNotes: false, cooldownMinutes: 30)
/// if q.status(of: snapshot, now: .now, cooldown: table) == .willFire { /* fire it */ }
/// ```
public struct Qualifier: Sendable {
    public let matcher: Matcher
    public let dueRule: DueRule
    public let searchNotes: Bool
    public let cooldownMinutes: Int
    public var calendar: Calendar

    public init(matcher: Matcher, dueRule: DueRule, searchNotes: Bool, cooldownMinutes: Int,
                calendar: Calendar = .current) {
        self.matcher = matcher
        self.dueRule = dueRule
        self.searchNotes = searchNotes
        self.cooldownMinutes = cooldownMinutes
        self.calendar = calendar
    }

    public func status(of reminder: ReminderSnapshot, now: Date, cooldown: CooldownTable) -> ReminderStatus {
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
