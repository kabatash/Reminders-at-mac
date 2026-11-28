import SwiftUI

@main
struct RemindersAtMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The app lives in the menu bar (LSUIElement). Windows are managed by AppDelegate.
        Settings { EmptyView() }
    }
}
