import SwiftUI

/// Phase 2–3 stand-in for the Settings window (replaced by the mockup UI in Phase 4).
struct EngineDebugView: View {
    @Bindable var engine: Engine

    var body: some View {
        VStack(spacing: 0) {
            if !engine.hasAccess {
                Label("Reminders access is needed — System Settings › Privacy & Security › Reminders",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).padding(8)
            }
            TabView {
                GeneralTab(settings: engine.settings).tabItem { Text("General") }
                ListsTab(engine: engine).tabItem { Text("Lists") }
                TagsTab(settings: engine.settings).tabItem { Text("Tags") }
                MacsTab(settings: engine.settings).tabItem { Text("Macs") }
                ActivityTab(engine: engine).tabItem { Text("Activity") }
            }
            .padding()
            HStack {
                Text("Settings synced with iCloud across your Macs").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit Reminders@mac") { NSApp.terminate(nil) }
            }
            .padding([.horizontal, .bottom])
        }
        .frame(minWidth: 600, minHeight: 560)
        .task { await engine.refresh() }
    }
}

private struct GeneralTab: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Form {
            Section("This Mac only") {
                Toggle("Enabled on this Mac", isOn: $settings.local.enabled)
                Picker("Don't repeat the same reminder for", selection: $settings.local.cooldownMinutes) {
                    ForEach(LocalSettings.cooldownOptions, id: \.self) { Text(minutes($0)).tag($0) }
                }
            }
            Section("All Macs") {
                Picker("Wait after unlocking", selection: $settings.shared.delayMinutes) {
                    ForEach(SharedSettings.delayOptions, id: \.self) { Text($0 == 0 ? "Immediately" : "\($0) min").tag($0) }
                }
                Picker("Reminders with a due date", selection: $settings.shared.dueRule) {
                    Text("Only once the due time has passed").tag(DueRule.onlyOnceDue)
                    Text("Any time").tag(DueRule.anyTime)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func minutes(_ m: Int) -> String { m < 60 ? "\(m) min" : "\(m / 60) hour\(m == 60 ? "" : "s")" }
}

private struct ListsTab: View {
    @Bindable var engine: Engine

    var body: some View {
        let settings = engine.settings
        let available = engine.lists.map(\.ref)
        Form {
            Toggle("Monitor all lists", isOn: Binding(get: { settings.shared.monitorAllLists },
                                                       set: { settings.setMonitorAll($0, available: available) }))
            ForEach(Dictionary(grouping: engine.lists, by: \.ref.accountTitle).sorted { $0.key < $1.key }, id: \.key) { account, lists in
                Section(account) {
                    ForEach(lists) { list in
                        Toggle(isOn: Binding(get: { settings.isMonitored(list.ref) },
                                             set: { settings.setMonitored(list.ref, $0, available: available) })) {
                            HStack {
                                Circle().fill(Color(hex: list.colorHex)).frame(width: 10, height: 10)
                                Text(list.ref.listTitle)
                                if list.isLocal { Text("This Mac only").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct TagsTab: View {
    @Bindable var settings: SettingsStore
    @State private var newTag = ""

    var body: some View {
        Form {
            Section("Tags for every Mac") {
                ForEach(settings.shared.genericTags, id: \.self) { tag in
                    HStack {
                        Text(tag)
                        Spacer()
                        Button(role: .destructive) { settings.shared.genericTags.removeAll { $0 == tag } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).focusable(false)
                    }
                }
                HStack(spacing: 4) {
                    Text("@").foregroundStyle(.secondary)
                    TextField("New tag", text: $newTag, prompt: Text("e.g. desk"))
                        .textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 200)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(TagParser.normalise(newTag).isEmpty)
                    Text("e.g. @desk").font(.caption).foregroundStyle(.secondary).padding(.leading, 6)
                    Spacer()
                }
            }
            Section("Look for tags in") {
                Toggle("Title", isOn: .constant(true)).disabled(true)
                Toggle("Notes", isOn: $settings.shared.searchNotes)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let normalised = TagParser.normalise(newTag)
        guard !normalised.isEmpty,
              !settings.shared.genericTags.map(TagParser.normalise).contains(normalised) else { return }
        settings.shared.genericTags.append("@" + normalised)
        newTag = ""
    }
}

private struct MacsTab: View {
    @Bindable var settings: SettingsStore
    @State private var newAlias: [String: String] = [:]

    var body: some View {
        Form {
            let conflicts = settings.conflicts
            if !conflicts.isEmpty {
                Label("Used by more than one Mac (both will fire): " + conflicts.keys.sorted().map { "@" + $0 }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            ForEach(settings.macs) { mac in
                Section {
                    HStack {
                        Text(mac.name).bold()
                        if mac.id == settings.thisMacID { Text("This Mac").font(.caption).padding(.horizontal, 6).background(.blue.opacity(0.2), in: Capsule()) }
                        Spacer()
                        Text("\(mac.model) · seen \(mac.lastSeen.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        ForEach(mac.aliases, id: \.self) { alias in
                            HStack(spacing: 2) {
                                Text("@" + alias)
                                Button { settings.removeAlias(alias, fromMac: mac.id) } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.borderless).focusable(false)
                            }
                            .padding(.horizontal, 6).background(.blue.opacity(0.15), in: Capsule())
                        }
                        let network = TagParser.normalise(mac.networkName)
                        if !network.isEmpty, !mac.aliases.contains(network) {
                            Text("@" + TagParser.normalise(mac.networkName)).padding(.horizontal, 6)
                                .background(.gray.opacity(0.2), in: Capsule()).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 4) {
                        Text("Add alias  @").foregroundStyle(.secondary)
                        TextField("New alias", text: Binding(get: { newAlias[mac.id, default: ""] }, set: { newAlias[mac.id] = $0 }), prompt: Text("e.g. desk"))
                            .textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 160)
                            .onSubmit { add(to: mac.id) }
                        Button("Add") { add(to: mac.id) }
                            .disabled(TagParser.normalise(newAlias[mac.id, default: ""]).isEmpty)
                        Spacer()
                        if mac.id != settings.thisMacID {
                            Button("Forget this Mac", role: .destructive) { settings.forgetMac(mac.id) }
                        }
                    }
                }
            }
            Text("Each Mac's default alias comes from its name without the owner (\"Rob's MacBook Pro\" → @macbookpro). The grey network name always matches.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private func add(to id: String) {
        settings.addAlias(newAlias[id, default: ""], toMac: id)
        newAlias[id] = ""
    }
}

private struct ActivityTab: View {
    @Bindable var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Matching reminders on this Mac").font(.headline)
                Spacer()
                Button("Test now") { engine.testNow() }
            }
            List(engine.statuses) { row in
                HStack {
                    Text(row.title)
                    Spacer()
                    Text(Self.describe(row.status)).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 110)
            Text("Recent").font(.headline)
            List(engine.log.entries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.date.formatted(date: .omitted, time: .shortened))  \(entry.trigger.label) · \(entry.outcome) · fired \(entry.fired.count)")
                    if !entry.fired.isEmpty {
                        Text(entry.fired.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                    if let note = entry.note { Text(note).font(.caption).foregroundStyle(.orange) }
                }
            }
            .frame(minHeight: 130)
            Text("Fires by adding a short alarm in Reminders, removed again after ~10 min.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    static func describe(_ status: ReminderStatus) -> String {
        switch status {
        case .willFire: "Will fire"
        case .coolingDown(let until): "Again in \(max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))) min"
        case .notDueUntil(let date):
            Calendar.current.isDateInToday(date)
                ? "From \(date.formatted(date: .omitted, time: .shortened))"
                : "From \(date.formatted(date: .abbreviated, time: .shortened))"
        case .notMatched: "Ignored"
        case .completed: "Completed"
        }
    }
}

extension Color {
    init(hex: String?) {
        guard let hex, hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { self = .gray; return }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
