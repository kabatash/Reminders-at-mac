import AppKit
import SwiftUI
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "app")
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private let engine = Engine(settings: SettingsStore(kvs: UbiquitousKeyValueStore(), thisMacID: ThisMac.id()))

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests run inside the app: don't start watching or firing reminders there.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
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
        engine.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    @objc private func statusItemClicked() {
        showWindow()
    }

    // Phase 2 window; replaced by the Settings window in Phase 4.
    private func showWindow() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: EngineDebugView(engine: engine)))
            window.title = "Reminders@mac"
            window.styleMask = [.titled, .closable, .resizable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
