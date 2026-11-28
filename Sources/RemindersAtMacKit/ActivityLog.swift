import Foundation
import Observation
import RemindersAtMacCore

/// One entry in the "Recent" history.
public struct ActivityEntry: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    /// When the triggering event happened.
    public let date: Date
    public let trigger: Trigger
    /// Short legacy description ("After 3 min", "Cancelled — screen locked", …).
    public let outcome: String
    /// Titles of the reminders fired.
    public let fired: [String]
    public var note: String?
    /// Minutes waited before checking (nil if cancelled). Optional so older saved entries still load.
    public var delayMinutes: Int?
    public var cancelReason: String?
    public var noAccess: Bool?

    public init(date: Date, trigger: Trigger, outcome: String, fired: [String], note: String? = nil,
                delayMinutes: Int? = nil, cancelReason: String? = nil, noAccess: Bool? = nil) {
        self.date = date
        self.trigger = trigger
        self.outcome = outcome
        self.fired = fired
        self.note = note
        self.delayMinutes = delayMinutes
        self.cancelReason = cancelReason
        self.noAccess = noAccess
    }
}

/// The last ``capacity`` entries, kept in UserDefaults on this Mac only.
@MainActor
@Observable
public final class ActivityLog {
    public static let capacity = 50
    private static let key = "activity.v1"

    public private(set) var entries: [ActivityEntry] = []
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([ActivityEntry].self, from: data) {
            entries = saved
        }
    }

    public func add(_ entry: ActivityEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.capacity { entries.removeLast(entries.count - Self.capacity) }
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.key) }
    }
}
