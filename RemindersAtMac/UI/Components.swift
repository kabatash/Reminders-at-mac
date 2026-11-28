import RemindersAtMacCore
import RemindersAtMacKit
import SwiftUI

/// Small grey capsule, e.g. "This Mac only".
struct Pill: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Color.secondary.opacity(0.15), in: Capsule())
    }
}

/// Status badge on the Tags/Activity tabs.
struct Badge: View {
    enum Kind { case fires, neutral, waiting }
    let text: String
    let kind: Kind
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(kind == .fires ? Color.white : (kind == .waiting ? Color.orange : Color.secondary))
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(kind == .fires ? Color.accentColor : (kind == .waiting ? Color.orange.opacity(0.15) : Color.secondary.opacity(0.15)),
                        in: Capsule())
            .fixedSize()
    }
}

/// A label with an optional grey caption underneath (System Settings style).
struct Captioned: View {
    let title: String
    var caption: String?
    var pill: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                if let pill { Pill(pill) }
            }
            if let caption {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Footer shown on every tab.
struct SettingsFooter: View {
    let engine: Engine
    var body: some View {
        HStack {
            Label(engine.settings.isSynced ? "Settings synced with iCloud across your Macs"
                                           : "Settings stored on this Mac only (this build has no iCloud)",
                  systemImage: engine.settings.isSynced ? "icloud" : "internaldrive")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Quit Reminders@mac") { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(.bar)
    }
}

/// Banner when Reminders access is missing (DESIGN §4.3).
struct AccessBanner: View {
    let engine: Engine
    var body: some View {
        if !engine.hasAccess {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reminders access is needed").bold()
                    Text("Reminders@mac reads reminders tagged @mac and adds a short alarm so they alert you when you sit down at this Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if engine.access == .notDetermined {
                    Button("Allow Access…") { engine.requestAccess() }
                } else {
                    Button("Open System Settings") { engine.openPrivacySettings() }
                }
            }
            .padding(12)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.4)))
            .padding([.horizontal, .top], 20)
        }
    }
}

/// Every tab: optional access banner, the tab's content, then the footer.
struct TabPage<Content: View>: View {
    let engine: Engine
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            AccessBanner(engine: engine)
            content
            Divider()
            SettingsFooter(engine: engine)
        }
        .frame(width: 620, height: 640)
    }
}

/// "Back up photos " + monospaced "@mac".
func taggedTitle(_ title: String) -> Text {
    let tags = TagParser.tags(in: title)
    guard let first = tags.first, let range = title.range(of: "@" + first) else { return Text(title) }
    return Text(title[..<range.lowerBound]) + Text(title[range]).font(.system(.body, design: .monospaced)) + Text(title[range.upperBound...])
}

extension Color {
    init(hex: String?) {
        guard let hex, hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { self = .gray; return }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
