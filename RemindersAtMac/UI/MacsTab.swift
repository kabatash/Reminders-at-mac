import RemindersAtMacCore
import RemindersAtMacKit
import SwiftUI

struct MacsTab: View {
    @Bindable var engine: Engine

    var body: some View {
        let settings = engine.settings
        TabPage(engine: engine) {
            Form {
                Section {
                } footer: {
                    Text("Each Mac running Reminders@mac on your iCloud account appears here. A reminder tagged with one of a Mac’s aliases fires only on that Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                let conflicts = settings.conflicts
                if !conflicts.isEmpty {
                    Section {
                        ForEach(conflicts.keys.sorted(), id: \.self) { alias in
                            let names = settings.macs.filter { conflicts[alias]!.contains($0.id) }.map(\.name)
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("@\(alias) is an alias on \(names.joined(separator: " and "))").bold()
                                    Text("A reminder tagged @\(alias) fires on both until one is removed.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                        }
                    }
                }
                ForEach(settings.macs) { mac in
                    MacCard(mac: mac, settings: settings)
                }
                Section {
                } footer: {
                    Text("New Macs get a default alias from their name with the owner and spaces removed, e.g. “Anna’s MacBook Pro” → @macbookpro. The grey network name always matches. Matching ignores case.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

private struct MacCard: View {
    let mac: MacRecord
    let settings: SettingsStore
    @State private var adding = false
    @State private var newAlias = ""
    @FocusState private var fieldFocused: Bool

    private var isThisMac: Bool { mac.id == settings.thisMacID }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: ThisMac.symbol(forModel: mac.model))
                    .font(.system(size: 20)).frame(width: 36, height: 36)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(mac.name).bold()
                        if isThisMac { Pill("This Mac") }
                    }
                    Text("\(mac.model) · \(isThisMac ? "active now" : "last seen " + mac.lastSeen.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !isThisMac {
                    Button("Forget this Mac") { settings.forgetMac(mac.id) }
                        .buttonStyle(.link)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Aliases").font(.caption).foregroundStyle(.secondary)
                FlowLayout(spacing: 6) {
                    ForEach(mac.aliases, id: \.self) { alias in
                        HStack(spacing: 2) {
                            Text("@" + alias).font(.system(size: 12, design: .monospaced))
                            Button { settings.removeAlias(alias, fromMac: mac.id) } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                            }
                            .buttonStyle(.borderless).focusable(false)
                            .help("Remove @\(alias)")
                        }
                        .padding(.leading, 9).padding(.trailing, 5).padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(Color.accentColor.opacity(0.3)))
                    }
                    let network = TagParser.normalise(mac.networkName)
                    if !network.isEmpty, !mac.aliases.contains(network) {
                        Text("@\(network) · network name").font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .help("Network name — always matches")
                    }
                    if adding {
                        HStack(spacing: 4) {
                            Text("@").foregroundStyle(.secondary)
                            TextField("New alias", text: $newAlias, prompt: Text("e.g. desk"))
                                .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 130)
                                .focused($fieldFocused)
                                .onSubmit(add)
                                .onExitCommand { adding = false; newAlias = "" }
                            Button("Add", action: add).disabled(TagParser.normalise(newAlias).isEmpty)
                            Button("Cancel") { adding = false; newAlias = "" }
                        }
                    } else {
                        Button("+ Add alias") { adding = true; fieldFocused = true }
                            .buttonStyle(.link)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func add() {
        settings.addAlias(newAlias, toMac: mac.id)
        newAlias = ""
        adding = false
    }
}

/// Wraps its children onto new lines (for alias chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (points, CGSize(width: maxX, height: y + rowHeight))
    }
}
