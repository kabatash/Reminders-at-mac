import AppKit
import ServiceManagement
import SwiftUI
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "app")
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindowController?
    private let engine = Engine(settings: SettingsStore(kvs: UbiquitousKeyValueStore(), thisMacID: ThisMac.id()))

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests run inside the app: don't start watching or firing reminders there.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        // `open RemindersAtMac.app --args -unregisterLoginItem YES`: remove this copy's login item and quit.
        if UserDefaults.standard.bool(forKey: "unregisterLoginItem") {
            try? SMAppService.mainApp.unregister()
            logger.notice("Unregistered login item for \(Bundle.main.bundlePath, privacy: .public)")
            NSApp.terminate(nil)
            return
        }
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
        // Dimmed when disabled on this Mac or without Reminders access (DESIGN §4.1).
        engine.onActiveChange = { [weak self] active in
            self?.statusItem?.button?.appearsDisabled = !active
        }
        engine.onNeedsAttention = { [weak self] in self?.showWindow() }
        engine.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    @objc private func statusItemClicked() {
        showWindow()
    }

    private func showWindow() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(engine: engine) }
        settingsWindow?.show()
    }
}
