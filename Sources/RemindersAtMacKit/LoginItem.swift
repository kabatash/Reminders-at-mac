import Foundation
import Observation
import ServiceManagement

/// "Launch at login" via `SMAppService.mainApp`. Per Mac; the system holds the actual state.
@MainActor
@Observable
public final class LoginItem {
    public private(set) var status = SMAppService.mainApp.status
    @ObservationIgnored private let logger = Log.logger("login")

    public init() {}

    public var isOn: Bool { status == .enabled || status == .requiresApproval }
    /// The user must allow it in System Settings › General › Login Items.
    public var needsApproval: Bool { status == .requiresApproval }

    /// Turns launch at login on or off, and remembers the choice.
    public func set(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: "loginItem.wanted")
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            logger.error("Launch at login \(on ? "on" : "off") failed: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
    }

    public func refresh() { status = SMAppService.mainApp.status }

    /// Applies the default (on) and the remembered choice, so a copy moved into Applications
    /// registers itself. Pass `isDevelopmentRun: true` for builds run from Xcode/DerivedData, which
    /// should never become the login item.
    public func applyDefault(isDevelopmentRun: Bool, defaults: UserDefaults = .standard) {
        refresh()
        guard !isDevelopmentRun else { return }
        let wanted = defaults.object(forKey: "loginItem.wanted") as? Bool ?? true
        if wanted, status == .notRegistered { set(true, defaults: defaults) }
    }

    public func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
