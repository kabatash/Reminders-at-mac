import Foundation

/// What started a check.
public enum Trigger: String, Codable, Sendable {
    case unlock, wake, sessionActive, launch, testNow

    public var label: String {
        switch self {
        case .unlock: "Unlock"
        case .wake: "Wake"
        case .sessionActive: "Switched in"
        case .launch: "Login / launch"
        case .testNow: "Test now"
        }
    }
}

/// Coalesces triggers that arrive close together (waking is usually followed by unlocking).
public struct TriggerGate: Sendable {
    public var window: TimeInterval
    public private(set) var lastAccepted: Date?

    public init(window: TimeInterval = 10) {
        self.window = window
    }

    /// True if a trigger at `now` should start a new check. A clock that has gone backwards never blocks.
    public mutating func accept(at now: Date) -> Bool {
        if let last = lastAccepted, now.timeIntervalSince(last) < window, now >= last { return false }
        lastAccepted = now
        return true
    }
}
