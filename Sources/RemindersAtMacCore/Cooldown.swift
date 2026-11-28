import Foundation

/// When this Mac last fired each reminder, so the same reminder doesn't fire again on every unlock.
///
/// Kept per Mac (never synced): each Mac has its own "don't repeat for" window.
public struct CooldownTable: Codable, Equatable, Sendable {
    /// Reminder ID → when this Mac last fired it.
    public private(set) var lastFired: [String: Date] = [:]

    public init() {}

    /// Seconds left before `id` may fire again, or nil if it may fire now.
    ///
    /// Never more than the full window, even if the clock has gone backwards since it last fired.
    public func remaining(for id: String, now: Date, minutes: Int) -> TimeInterval? {
        guard let last = lastFired[id] else { return nil }
        let window = TimeInterval(minutes * 60)
        let left = min(window, last.addingTimeInterval(window).timeIntervalSince(now))
        return left > 0 ? left : nil
    }

    public mutating func record(_ id: String, at date: Date) {
        lastFired[id] = date
    }

    /// Forget entries older than `age` (choose an age longer than any cooldown option).
    public mutating func prune(now: Date, olderThan age: TimeInterval) {
        lastFired = lastFired.filter { now.timeIntervalSince($0.value) < age }
    }
}
