import RemindersAtMacCore
import RemindersAtMacKit
import AppKit
import SwiftUI

/// Toolbar-tab Settings window (DESIGN §4.2): NSTabViewController with one SwiftUI page per tab.
@MainActor
final class SettingsWindowController: NSWindowController {
    init(engine: Engine) {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ title: String, _ symbol: String, _ view: some View) {
            let host = NSHostingController(rootView: view)
            host.title = title
            host.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        add("General", "gearshape", GeneralTab(engine: engine))
        add("Lists", "list.bullet", ListsTab(engine: engine))
        add("Tags", "at", TagsTab(engine: engine))
        add("Macs", "desktopcomputer", MacsTab(engine: engine))
        add("Activity", "clock", ActivityTab(engine: engine))

        // `open --args -initialTab 2` opens on a given tab (handy for checking each one).
        if UserDefaults.standard.object(forKey: "initialTab") != nil {
            tabs.selectedTabViewItemIndex = min(max(0, UserDefaults.standard.integer(forKey: "initialTab")), tabs.tabViewItems.count - 1)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("Settings")
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        if window?.isVisible != true { window?.center() }
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)   // no focus ring on the first control
    }
}
