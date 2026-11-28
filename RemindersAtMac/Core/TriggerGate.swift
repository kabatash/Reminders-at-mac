import Foundation

/// What started a check (DESIGN §1.1).
enum Trigger: String, Codable, Sendable {
    case unlock, wake, sessionActive, launch, testNow

    var label: String {
        switch self {
        case .unlock: "Unlock"
        case .wake: "Wake"
        case .sessionActive: "Switched in"
        case .launch: "Login / launch"
        case .testNow: "Test now"
        }
    }
}

/// Coalesces triggers that arrive close together (wake is usually followed by unlock).
struct TriggerGate: Sendable {
    var window: TimeInterval = 10
    private(set) var lastAccepted: Date?

    /// True if a trigger at `now` should start a new check.
    mutating func accept(at now: Date) -> Bool {
        if let last = lastAccepted, now.timeIntervalSince(last) < window, now >= last { return false }
        lastAccepted = now
        return true
    }
}
