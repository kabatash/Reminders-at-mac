import Foundation

/// How reminders that **have** a due date qualify. Reminders without a due date always qualify.
public enum DueRule: String, Codable, Sendable, CaseIterable {
    /// Qualifies only once `now >= due`. Date-only reminders count as due from 00:00 that day. (Default.)
    case onlyOnceDue
    /// Qualifies regardless of the due date (Reminders still alerts at the due time as usual).
    case anyTime

    /// Whether a reminder with this due date qualifies at `now`.
    public func qualifies(due: DateComponents?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let due else { return true }
        switch self {
        case .anyTime:
            return true
        case .onlyOnceDue:
            guard let start = DueDate.start(of: due, calendar: calendar) else { return true }
            return now >= start
        }
    }
}

public enum DueDate {
    /// The moment a reminder counts as due: its due time, or 00:00 that day for a date-only reminder.
    ///
    /// Uses the components' own time zone when they have one; "floating" dates (no time zone, as
    /// Reminders uses for date-only reminders) use `calendar`'s.
    public static func start(of due: DateComponents, calendar: Calendar = .current) -> Date? {
        guard let year = due.year, let month = due.month, let day = due.day else { return nil }
        var cal = calendar
        if let zone = due.timeZone { cal.timeZone = zone }
        return cal.date(from: DateComponents(year: year, month: month, day: day,
                                             hour: due.hour ?? 0, minute: due.minute ?? 0, second: due.second ?? 0))
    }
}
