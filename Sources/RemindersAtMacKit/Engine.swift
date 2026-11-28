@preconcurrency import EventKit
import AppKit
import Foundation
import Observation
import RemindersAtMacCore

/// The whole runtime in one object: wires triggers → checks → Reminders and keeps the state a
/// settings UI shows. Create one at launch, call ``start(isDevelopmentRun:)``, and observe it from SwiftUI.
///
/// ```swift
/// let engine = Engine(settings: SettingsStore(kvs: makeDefaultKeyValueStore(), thisMacID: ThisMac.id()))
/// engine.start(isDevelopmentRun: false)
/// ```
@MainActor
@Observable
public final class Engine {
    /// A matching reminder and where it stands (for an "Activity" view).
    public struct StatusRow: Identifiable, Equatable {
        public let id: String
        public let title: String
        public let listTitle: String
        public let due: DateComponents?
        public let status: ReminderStatus

        public init(id: String, title: String, listTitle: String, due: DateComponents?, status: ReminderStatus) {
            self.id = id
            self.title = title
            self.listTitle = listTitle
            self.due = due
            self.status = status
        }
    }

    public let settings: SettingsStore
    public let log: ActivityLog
    public let loginItem = LoginItem()
    public private(set) var access = EKEventStore.authorizationStatus(for: .reminder)
    public private(set) var statuses: [StatusRow] = []
    public private(set) var lists: [ListInfo] = []

    public var hasAccess: Bool { access == .fullAccess }

    /// Called with false when the menu bar icon should look dimmed (disabled or no access).
    @ObservationIgnored public var onActiveChange: (Bool) -> Void = { _ in }
    /// Called when the user needs to see the settings window (e.g. Reminders access is missing at launch).
    @ObservationIgnored public var onNeedsAttention: () -> Void = {}
    @ObservationIgnored private let service = ReminderService()
    @ObservationIgnored private let monitor = TriggerMonitor()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Showing fixed preview data: never read Reminders.
    @ObservationIgnored private var isPreview = false

    public init(settings: SettingsStore, log: ActivityLog = ActivityLog()) {
        self.settings = settings
        self.log = log
    }

    /// Shows fixed data instead of reading Reminders, for SwiftUI previews and screenshots.
    /// Don't call ``start(isDevelopmentRun:)`` on an engine used this way.
    public func showPreviewData(lists: [ListInfo], statuses: [StatusRow]) {
        isPreview = true
        access = .fullAccess
        self.lists = lists
        self.statuses = statuses
    }

    /// Starts everything. `isDevelopmentRun` (a rebuild launched from a script/Xcode) skips the
    /// launch check, so rebuilding doesn't fire reminders, and never registers the login item.
    public func start(isDevelopmentRun: Bool) {
        settings.onChange = { [weak self] in Task { await self?.refresh() } }
        settings.start(name: ThisMac.computerName, model: ThisMac.model, networkName: ThisMac.localHostName)
        loginItem.applyDefault(isDevelopmentRun: isDevelopmentRun)

        monitor.delayMinutes = { [weak self] in self?.settings.shared.delayMinutes ?? 3 }
        monitor.isEnabled = { [weak self] in self?.settings.local.enabled ?? false }
        monitor.onCheck = { [weak self] trigger, at, delayed in
            await self?.check(trigger: trigger, at: at, delayed: delayed)
        }
        monitor.onCancelled = { [weak self] trigger, at, reason in
            self?.log.add(ActivityEntry(date: at, trigger: trigger, outcome: "Cancelled — \(reason.rawValue)", fired: [],
                                        cancelReason: reason.rawValue))
        }

        // Refresh the status list when reminders change, when the date/time/time zone changes,
        // and when the app becomes active (e.g. back from granting access in System Settings).
        let center = NotificationCenter.default
        let refreshOn: [Notification.Name] = [.EKEventStoreChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged]
        for name in refreshOn {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = Task { await self?.refresh() } }
            })
        }
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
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
            monitor.start(checkAtLaunch: !isDevelopmentRun)
        }
    }

    public func requestAccess() {
        Task {
            _ = await service.requestAccess()
            await refresh()
        }
    }

    /// Opens System Settings › Privacy & Security › Reminders.
    public func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Runs a check now, skipping the delay (the cooldown still applies).
    public func testNow() {
        monitor.testNow()
    }

    /// Re-reads access, lists and statuses.
    public func refresh() async {
        guard !isPreview else { return }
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
