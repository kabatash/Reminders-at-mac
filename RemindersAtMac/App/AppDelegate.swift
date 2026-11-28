import AppKit
import RemindersAtMacKit
import ServiceManagement
import SwiftUI
import os

/// Menu bar app lifecycle: status item, Settings window, and the engine.
///
/// Launch arguments (all optional, mainly for development):
/// - `-skipLaunchCheck YES`: a development run. Doesn't fire at launch and never registers the
///   login item (scripts/build.sh run passes this).
/// - `-initialTab N`: open the Settings window on tab N (0 = General … 4 = Activity).
/// - `-unregisterLoginItem YES`: remove this copy's login item and quit.
/// - `-demoData YES`: show example data for screenshots (nothing real is read, written or fired).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "RemindersAtMac", category: "app")
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindowController?
    private lazy var engine = isDemo ? DemoData.makeEngine()
        : Engine(settings: SettingsStore(kvs: makeDefaultKeyValueStore(), thisMacID: ThisMac.id()))
    private var isDemo: Bool { UserDefaults.standard.bool(forKey: "demoData") }

    private var isDevelopmentRun: Bool { UserDefaults.standard.bool(forKey: "skipLaunchCheck") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Running as the host of unit tests: don't start watching or firing reminders.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        if UserDefaults.standard.bool(forKey: "unregisterLoginItem") {
            try? SMAppService.mainApp.unregister()
            logger.notice("Unregistered login item for \(Bundle.main.bundlePath, privacy: .public)")
            NSApp.terminate(nil)
            return
        }
        if !isDevelopmentRun, !isDemo, MoveToApplications.offerIfNeeded() { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(named: "MenuBarIcon")
            image?.isTemplate = true
            image?.accessibilityDescription = "Reminders@mac"
            button.image = image
            button.target = self
            button.action = #selector(statusItemClicked)
        }
        statusItem = item
        logger.notice("Launched")

        // Dimmed when disabled on this Mac or without Reminders access.
        engine.onActiveChange = { [weak self] active in
            self?.statusItem?.button?.appearsDisabled = !active
        }
        engine.onNeedsAttention = { [weak self] in self?.showSettings() }
        if isDemo { showSettings() } else { engine.start(isDevelopmentRun: isDevelopmentRun) }
    }

    /// Opening the app again (Finder, Spotlight) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    @objc private func statusItemClicked() {
        showSettings()
    }

    private func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(engine: engine) }
        settingsWindow?.show()
    }
}
