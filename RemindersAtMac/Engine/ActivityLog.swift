import Foundation
import Observation

/// One line in the Activity tab's "Recent" list (DESIGN §4.2).
struct ActivityEntry: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    /// When the triggering event happened.
    let date: Date
    let trigger: Trigger
    /// "Immediately", "After 3 min", "Cancelled — screen locked", "No Reminders access"…
    let outcome: String
    let fired: [String]
    var note: String?
    // Added in Phase 4 (optional so older saved entries still load).
    /// Minutes waited before checking (nil = cancelled / not checked).
    var delayMinutes: Int?
    var cancelReason: String?
    var noAccess: Bool?
}

/// The last 50 entries, kept in UserDefaults (per Mac, never synced).
@MainActor
@Observable
final class ActivityLog {
    static let capacity = 50
    private static let key = "activity.v1"

    private(set) var entries: [ActivityEntry] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([ActivityEntry].self, from: data) {
            entries = saved
        }
    }

    func add(_ entry: ActivityEntry) {
        entries.insert(entry, at: 0)
        if entries.count > Self.capacity { entries.removeLast(entries.count - Self.capacity) }
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.key) }
    }
}
