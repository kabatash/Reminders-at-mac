@preconcurrency import EventKit
import AppKit
import Foundation
import Observation

/// Wires triggers → checks → Reminders, and keeps the state the UI shows.
@MainActor
@Observable
final class Engine {
    struct StatusRow: Identifiable, Equatable {
        let id: String
        let title: String
        let listTitle: String
        let due: DateComponents?
        let status: ReminderStatus
    }

    let settings: SettingsStore
    let log = ActivityLog()
    let loginItem = LoginItem()
    private(set) var access = EKEventStore.authorizationStatus(for: .reminder)
    private(set) var statuses: [StatusRow] = []
    private(set) var lists: [ListInfo] = []

    var hasAccess: Bool { access == .fullAccess }

    /// Called with false when the menu bar icon should look dimmed.
    @ObservationIgnored var onActiveChange: (Bool) -> Void = { _ in }
    /// Called when the user needs to see Settings (e.g. Reminders access is missing at launch).
    @ObservationIgnored var onNeedsAttention: () -> Void = {}
    @ObservationIgnored private let service = ReminderService()
    @ObservationIgnored private let monitor = TriggerMonitor()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func start() {
        settings.onChange = { [weak self] in Task { await self?.refresh() } }
        settings.start(name: ThisMac.computerName, model: ThisMac.model, networkName: ThisMac.localHostName)
        loginItem.applyDefault()

        monitor.delayMinutes = { [weak self] in self?.settings.shared.delayMinutes ?? 3 }
        monitor.isEnabled = { [weak self] in self?.settings.local.enabled ?? false }
        monitor.onCheck = { [weak self] trigger, at, delayed in
            await self?.check(trigger: trigger, at: at, delayed: delayed)
        }
        monitor.onCancelled = { [weak self] trigger, at, reason in
            self?.log.add(ActivityEntry(date: at, trigger: trigger, outcome: "Cancelled — \(reason.rawValue)", fired: [],
                                        cancelReason: reason.rawValue))
        }
        observers.append(NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.refresh() } }
        })
        // Date, time or time zone changed: "From …" times and due checks move.
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = Task { await self?.refresh() } }
            })
        }
        // Coming back from System Settings: pick up a newly granted access or login-item approval.
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.loginItem.refresh()
                _ = Task { await self?.refresh() }
            }
        })
        Task {
            _ = await service.requestAccess()
            await service.resumeCleanup()
            await refresh()
            if !hasAccess { onNeedsAttention() }
            monitor.start()
        }
    }

    func requestAccess() {
        Task {
            _ = await service.requestAccess()
            await refresh()
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func testNow() {
        monitor.testNow()
    }

    func refresh() async {
        access = EKEventStore.authorizationStatus(for: .reminder)
        onActiveChange(hasAccess && settings.local.enabled)
        lists = await service.availableLists()
        if !lists.isEmpty { settings.reconcileLists(lists) }
        statuses = await service.statuses(config: settings.checkConfig).map {
            StatusRow(id: $0.0.id, title: $0.0.title, listTitle: $0.0.listTitle, due: $0.0.due, status: $0.1)
        }
    }

    private func check(trigger: Trigger, at: Date, delayed: Int) async {
        guard settings.local.enabled || trigger == .testNow else { return }
        let outcome = await service.runCheck(config: settings.checkConfig)
        var notes: [String] = []
        if !outcome.skipped.isEmpty { notes.append("\(outcome.skipped.count) more not fired (limit \(ReminderService.maxPerCheck) per check)") }
        if !outcome.failed.isEmpty { notes.append("Couldn't fire: " + outcome.failed.joined(separator: ", ")) }
        log.add(ActivityEntry(date: at, trigger: trigger,
                              outcome: outcome.noAccess ? "No Reminders access" : (delayed == 0 ? "Immediately" : "After \(delayed) min"),
                              fired: outcome.fired,
                              note: notes.isEmpty ? nil : notes.joined(separator: ". "),
                              delayMinutes: delayed,
                              noAccess: outcome.noAccess ? true : nil))
        await refresh()
    }
}
