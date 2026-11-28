import AppKit
import CoreGraphics
import RemindersAtMacCore

/// Watches for "sitting down at the Mac" events and turns them into checks.
///
/// - **Triggers:** screen unlocked, wake from sleep, switching back to this user, and launch/login.
/// - **Coalescing:** events within 10 s count as one (wake is usually followed by unlock).
/// - **Delay:** waits ``delayMinutes`` before checking, and cancels the wait if the screen locks,
///   the Mac sleeps or the user switches away first.
/// - **Locked screen:** waking to a locked screen doesn't check (the unlock will), and a delayed
///   check that comes due while the screen is locked is cancelled.
@MainActor
public final class TriggerMonitor {
    public enum CancelReason: String, Sendable {
        case locked = "screen locked"
        case sleeping = "Mac went to sleep"
        case switchedOut = "switched to another user"
    }

    /// Runs the check. `delayed` = minutes waited (0 = immediately).
    public var onCheck: (_ trigger: Trigger, _ at: Date, _ delayed: Int) async -> Void = { _, _, _ in }
    /// A pending check was cancelled before its delay ended.
    public var onCancelled: (_ trigger: Trigger, _ at: Date, _ reason: CancelReason) -> Void = { _, _, _ in }
    public var delayMinutes: () -> Int = { 3 }
    public var isEnabled: () -> Bool = { true }

    private var gate = TriggerGate()
    private var pending: (task: Task<Void, Never>, trigger: Trigger, at: Date)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let logger = Log.logger("triggers")

    public init() {}

    /// Starts observing. Fires a `.launch` trigger unless `checkAtLaunch` is false.
    public func start(checkAtLaunch: Bool = true) {
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        observe(distributed, "com.apple.screenIsUnlocked") { $0.fire(.unlock) }
        observe(distributed, "com.apple.screenIsLocked") { $0.cancel(.locked) }
        observe(workspace, NSWorkspace.didWakeNotification.rawValue) { monitor in
            // Waking usually shows the lock screen first; the unlock will trigger the check.
            if Self.isScreenLocked { monitor.logger.notice("Wake with locked screen: waiting for unlock") }
            else { monitor.fire(.wake) }
        }
        observe(workspace, NSWorkspace.willSleepNotification.rawValue) { $0.cancel(.sleeping) }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { $0.fire(.sessionActive) }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification.rawValue) { $0.cancel(.switchedOut) }
        if checkAtLaunch { fire(.launch) }
    }

    /// Check now, skipping the delay (the cooldown still applies).
    public func testNow() {
        let now = Date()
        Task { await onCheck(.testNow, now, 0) }
    }

    public func fire(_ trigger: Trigger) {
        let now = Date()
        logger.notice("Trigger: \(trigger.rawValue, privacy: .public)")
        guard isEnabled() else { return }
        guard pending == nil, gate.accept(at: now) else {
            logger.notice("Coalesced \(trigger.rawValue, privacy: .public)")
            return
        }
        let minutes = delayMinutes()
        let task = Task { [weak self] in
            if minutes > 0 {
                do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            }
            guard let self, !Task.isCancelled else { return }
            if minutes > 0, Self.isScreenLocked {
                // We missed the lock notification (or it arrived late): don't fire at an empty desk.
                self.cancel(.locked)
                return
            }
            self.pending = nil
            await self.onCheck(trigger, now, minutes)
        }
        pending = (task, trigger, now)
    }

    public func cancel(_ reason: CancelReason) {
        guard let pending else { return }
        pending.task.cancel()
        self.pending = nil
        logger.notice("Cancelled pending \(pending.trigger.rawValue, privacy: .public): \(reason.rawValue, privacy: .public)")
        onCancelled(pending.trigger, pending.at, reason)
    }

    /// Whether the login session's screen is locked right now.
    public static var isScreenLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    private func observe(_ center: NotificationCenter, _ name: String, _ action: @escaping @MainActor (TriggerMonitor) -> Void) {
        let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        }
        observers.append((center, token))
    }
}
