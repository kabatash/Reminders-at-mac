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

    func set(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: "loginItem.wanted")
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            logger.error("Launch at login \(on ? "on" : "off") failed: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
    }

    func refresh() { status = SMAppService.mainApp.status }

    /// Default is on (DESIGN §3). Remembers what the user wants, so a copy moved to (or reinstalled in)
    /// Applications registers itself. Development runs (`-skipLaunchCheck YES`) never register.
    func applyDefault(defaults: UserDefaults = .standard) {
        refresh()
        guard !defaults.bool(forKey: "skipLaunchCheck") else { return }
        let wanted = defaults.object(forKey: "loginItem.wanted") as? Bool ?? true
        if wanted, status == .notRegistered { set(true, defaults: defaults) }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
