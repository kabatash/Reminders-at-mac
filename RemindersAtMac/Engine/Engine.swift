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

    let settings: SettingsStore
    let log = ActivityLog()
    private(set) var hasAccess = ReminderService.hasAccess
    private(set) var statuses: [StatusRow] = []
    private(set) var lists: [ListInfo] = []

    /// Called with false when the menu bar icon should look dimmed.
    @ObservationIgnored var onActiveChange: (Bool) -> Void = { _ in }
    @ObservationIgnored private let service = ReminderService()
    @ObservationIgnored private let monitor = TriggerMonitor()
    @ObservationIgnored private var storeObserver: NSObjectProtocol?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func start() {
        settings.onChange = { [weak self] in Task { await self?.refresh() } }
        settings.start(name: ThisMac.computerName, model: ThisMac.model, networkName: ThisMac.localHostName)

        monitor.delayMinutes = { [weak self] in self?.settings.shared.delayMinutes ?? 3 }
        monitor.isEnabled = { [weak self] in self?.settings.local.enabled ?? false }
        monitor.onCheck = { [weak self] trigger, at, delayed in
            await self?.check(trigger: trigger, at: at, delayed: delayed)
        }
        monitor.onCancelled = { [weak self] trigger, at, reason in
            self?.log.add(ActivityEntry(date: at, trigger: trigger, outcome: "Cancelled — \(reason.rawValue)", fired: []))
        }
        storeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.refresh() } }
        }
        Task {
            hasAccess = await service.requestAccess()
            await service.resumeCleanup()
            await refresh()
            monitor.start()
        }
    }

    func testNow() {
        monitor.testNow()
    }

    func refresh() async {
        hasAccess = ReminderService.hasAccess
        onActiveChange(hasAccess && settings.local.enabled)
        lists = await service.availableLists()
        statuses = await service.statuses(config: settings.checkConfig).map {
            StatusRow(id: $0.0.id, title: $0.0.title, status: $0.1)
        }
    }

    private func check(trigger: Trigger, at: Date, delayed: Int) async {
        guard settings.local.enabled || trigger == .testNow else { return }
        let outcome = await service.runCheck(config: settings.checkConfig)
        let wait = delayed == 0 ? "Immediately" : "After \(delayed) min"
        var notes: [String] = []
        if !outcome.skipped.isEmpty { notes.append("\(outcome.skipped.count) more not fired (limit \(ReminderService.maxPerCheck) per check)") }
        if !outcome.failed.isEmpty { notes.append("Couldn't fire: " + outcome.failed.joined(separator: ", ")) }
        log.add(ActivityEntry(date: at, trigger: trigger,
                              outcome: outcome.noAccess ? "No Reminders access" : wait,
                              fired: outcome.fired,
                              note: notes.isEmpty ? nil : notes.joined(separator: ". ")))
        await refresh()
    }
}
