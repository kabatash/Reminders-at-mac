@preconcurrency import EventKit
import Foundation
import Observation

/// Wires triggers → checks → Reminders, and keeps the state the UI shows.
@MainActor
@Observable
final class Engine {
    struct StatusRow: Identifiable, Equatable {
        let id: String
        let title: String
        let status: ReminderStatus
    }

    /// Phase 2: defaults plus a few per-Mac overrides; Phase 3 replaces this with SettingsStore.
    var config: CheckConfig {
        didSet { saveDebugOverrides(); Task { await refreshStatuses() } }
    }
    private(set) var hasAccess = ReminderService.hasAccess
    private(set) var statuses: [StatusRow] = []
    let log = ActivityLog()

    private let service = ReminderService()
    private let monitor = TriggerMonitor()
    private var storeObserver: NSObjectProtocol?

    init() {
        var config = CheckConfig()
        config.thisMacAliases = ThisMac.derivedAliases
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "debug.delayMinutes") != nil {
            config.delayMinutes = defaults.integer(forKey: "debug.delayMinutes")
        }
        if let raw = defaults.string(forKey: "debug.dueRule"), let rule = DueRule(rawValue: raw) {
            config.dueRule = rule
        }
        self.config = config
    }

    func start() {
        monitor.delayMinutes = { [weak self] in self?.config.delayMinutes ?? 3 }
        monitor.isEnabled = { [weak self] in self?.config.enabled ?? false }
        monitor.onCheck = { [weak self] trigger, at, delayed in
            await self?.check(trigger: trigger, at: at, delayed: delayed)
        }
        monitor.onCancelled = { [weak self] trigger, at, reason in
            self?.log.add(ActivityEntry(date: at, trigger: trigger, outcome: "Cancelled — \(reason.rawValue)", fired: []))
        }
        storeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.refreshStatuses() } }
        }
        Task {
            hasAccess = await service.requestAccess()
            await service.resumeCleanup()
            await refreshStatuses()
            monitor.start()
        }
    }

    func testNow() {
        monitor.testNow()
    }

    func refreshStatuses() async {
        hasAccess = ReminderService.hasAccess
        statuses = await service.statuses(config: config).map {
            StatusRow(id: $0.0.id, title: $0.0.title, status: $0.1)
        }
    }

    private func check(trigger: Trigger, at: Date, delayed: Int) async {
        let outcome = await service.runCheck(config: config)
        let wait = delayed == 0 ? "Immediately" : "After \(delayed) min"
        var notes: [String] = []
        if !outcome.skipped.isEmpty { notes.append("\(outcome.skipped.count) more not fired (limit \(ReminderService.maxPerCheck) per check)") }
        if !outcome.failed.isEmpty { notes.append("Couldn't fire: " + outcome.failed.joined(separator: ", ")) }
        log.add(ActivityEntry(date: at, trigger: trigger,
                              outcome: outcome.noAccess ? "No Reminders access" : wait,
                              fired: outcome.fired,
                              note: notes.isEmpty ? nil : notes.joined(separator: ". ")))
        await refreshStatuses()
    }

    private func saveDebugOverrides() {
        UserDefaults.standard.set(config.delayMinutes, forKey: "debug.delayMinutes")
        UserDefaults.standard.set(config.dueRule.rawValue, forKey: "debug.dueRule")
    }
}
