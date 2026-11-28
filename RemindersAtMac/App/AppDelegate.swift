import AppKit
import SwiftUI
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: "com.kabatash.RemindersAtMac", category: "app")
    private var statusItem: NSStatusItem?
    private var spikeWindow: NSWindow?
    private let spike = FireSpike()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "at", accessibilityDescription: "Reminders@mac")
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(statusItemClicked)
        }
        statusItem = item
        logger.info("Launched; status item installed")
        spike.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSpikeWindow()
        return true
    }

    @objc private func statusItemClicked() {
        showSpikeWindow()
    }

    // Phase 1 only: the throwaway "Fire test" window. Replaced by Settings in Phase 4.
    private func showSpikeWindow() {
        if spikeWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: FireSpikeView(spike: spike)))
            window.title = "Reminders@mac — Fire test"
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 600))
            window.isReleasedWhenClosed = false
            window.center()
            spikeWindow = window
        }
        NSApp.activate()
        spikeWindow?.makeKeyAndOrderFront(nil)
    }
}
