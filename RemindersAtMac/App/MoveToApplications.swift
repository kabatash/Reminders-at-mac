import AppKit

/// Offers to move the app into Applications when it's opened from anywhere else (e.g. Downloads).
///
/// The app is sandboxed, so it can't reliably copy itself: anything a sandboxed app writes is
/// quarantined, and macOS would then run the copy from a randomised read-only location ("app
/// translocation"). Instead it shows the app and the Applications folder side by side in Finder,
/// explains the drag, and quits so it can be moved. (The DMG download avoids this entirely.)
@MainActor
enum MoveToApplications {
    private static let dontAskKey = "moveToApplications.dontAsk"

    /// Returns true if the app is quitting so the user can move it.
    static func offerIfNeeded() -> Bool {
        guard !isInApplicationsFolder, !UserDefaults.standard.bool(forKey: dontAskKey) else { return false }

        let alert = NSAlert()
        alert.messageText = "Move Reminders@mac to your Applications folder?"
        alert.informativeText = """
            It needs to live in Applications so it can start when you log in.

            Click “Show in Finder”, then drag Reminders@mac into the Applications window \
            and open it from there. Reminders@mac will quit so it can be moved.
            """
        alert.addButton(withTitle: "Show in Finder")
        alert.addButton(withTitle: "Not Now")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Don’t ask again"
        NSApp.activate()
        let response = alert.runModal()
        if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: dontAskKey) }
        guard response == .alertFirstButtonReturn else { return false }

        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
        // A translocated copy's path is a hidden mount, so reveal it only if it's a real location.
        if !Bundle.main.bundlePath.contains("/AppTranslocation/") {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
        NSApp.terminate(nil)
        return true
    }

    /// In /Applications or ~/Applications (or a subfolder).
    static var isInApplicationsFolder: Bool {
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        // NSHomeDirectory() is the sandbox container; the real home comes from the user database.
        let home = getpwuid(getuid()).flatMap { String(validatingCString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")
    }
}
