import Foundation

/// When this Mac last fired each reminder (per Mac, never synced). DESIGN §1.2 rule 5.
struct CooldownTable: Codable, Equatable, Sendable {
    private(set) var lastFired: [String: Date] = [:]

    /// Seconds left before `id` may fire again, or nil if it may fire now.
    func remaining(for id: String, now: Date, minutes: Int) -> TimeInterval? {
        guard let last = lastFired[id] else { return nil }
        let window = TimeInterval(minutes * 60)
        // Never more than the full window, even if the clock has gone backwards since `last`.
        let left = min(window, last.addingTimeInterval(window).timeIntervalSince(now))
        return left > 0 ? left : nil
    }

    mutating func record(_ id: String, at date: Date) {
        lastFired[id] = date
    }

    /// Forget entries older than `age` (they can't affect any cooldown option).
    mutating func prune(now: Date, olderThan age: TimeInterval) {
        lastFired = lastFired.filter { now.timeIntervalSince($0.value) < age }
    }
}
