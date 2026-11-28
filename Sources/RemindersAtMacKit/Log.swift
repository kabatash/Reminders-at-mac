import Foundation
import os

/// Unified logging. View with Console.app or
/// `log show --predicate 'subsystem == "<bundle id>"' --info`.
/// Reminder titles are logged as private; IDs, counts and times are public.
enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "RemindersAtMac"

    static func logger(_ category: String) -> Logger {
        Logger(subsystem: subsystem, category: category)
    }
}
