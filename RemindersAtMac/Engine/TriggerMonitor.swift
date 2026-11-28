import AppKit
import os

/// Watches for "sitting down" events, coalesces them, waits the configured delay,
/// and cancels the wait if the Mac locks/sleeps again (DESIGN §1.1).
@MainActor
final class TriggerMonitor {
    enum CancelReason: String {
        case locked = "screen locked"
        case sleeping = "Mac went to sleep"
        case switchedOut = "switched to another user"
        case disabled = "disabled on this Mac"
    }

    /// Runs the check. `delayed` = minutes waited (0 = immediately).
    var onCheck: (_ trigger: Trigger, _ at: Date, _ delayed: Int) async -> Void = { _, _, _ in }
    var onCancelled: (_ trigger: Trigger, _ at: Date, _ reason: CancelReason) -> Void = { _, _, _ in }
    var delayMinutes: () -> Int = { 3 }
    var isEnabled: () -> Bool = { true }

    private var gate = TriggerGate()
    private var pending: (task: Task<Void, Never>, trigger: Trigger, at: Date)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "triggers")

    func start() {
        let distributed = DistributedNotificationCenter.default()
        let workspace = NSWorkspace.shared.notificationCenter
        observe(distributed, "com.apple.screenIsUnlocked") { $0.fire(.unlock) }
        observe(distributed, "com.apple.screenIsLocked") { $0.cancel(.locked) }
        observe(workspace, NSWorkspace.didWakeNotification.rawValue) { $0.fire(.wake) }
        observe(workspace, NSWorkspace.willSleepNotification.rawValue) { $0.cancel(.sleeping) }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { $0.fire(.sessionActive) }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification.rawValue) { $0.cancel(.switchedOut) }
        // Development relaunches (`scripts/build.sh run`) pass -skipLaunchCheck YES so rebuilding doesn't fire reminders.
        if !UserDefaults.standard.bool(forKey: "skipLaunchCheck") { fire(.launch) }
    }

    /// Test now: skip the delay (cooldown still applies).
    func testNow() {
        let now = Date()
        Task { await onCheck(.testNow, now, 0) }
    }

    func fire(_ trigger: Trigger) {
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
            self.pending = nil
            await self.onCheck(trigger, now, minutes)
        }
        pending = (task, trigger, now)
    }

    func cancel(_ reason: CancelReason) {
        guard let pending else { return }
        pending.task.cancel()
        self.pending = nil
        logger.notice("Cancelled pending \(pending.trigger.rawValue, privacy: .public): \(reason.rawValue, privacy: .public)")
        onCancelled(pending.trigger, pending.at, reason)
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
