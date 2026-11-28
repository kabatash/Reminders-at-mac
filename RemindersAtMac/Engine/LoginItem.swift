import Foundation
import Observation
import ServiceManagement
import os

/// "Launch at login" via `SMAppService.mainApp` (per Mac; the system holds the state).
@MainActor
@Observable
final class LoginItem {
    private(set) var status = SMAppService.mainApp.status
    @ObservationIgnored private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "login")

    var isOn: Bool { status == .enabled || status == .requiresApproval }
    var needsApproval: Bool { status == .requiresApproval }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            logger.error("Launch at login \(on ? "on" : "off") failed: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
    }

    func refresh() { status = SMAppService.mainApp.status }

    /// Default is on (DESIGN §3): turn it on the first time the app runs on this Mac.
    func applyDefault(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: "loginItem.initialised") else { refresh(); return }
        defaults.set(true, forKey: "loginItem.initialised")
        set(true)
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
