import SwiftUI

/// Phase 2 stand-in for the Settings window (replaced in Phase 4).
struct EngineDebugView: View {
    @Bindable var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !engine.hasAccess {
                Label("Reminders access is needed — System Settings › Privacy & Security › Reminders",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }

            Form {
                LabeledContent("This Mac's tags") {
                    Text((engine.config.genericTags + engine.config.thisMacAliases.map { "@" + $0 })
                        .joined(separator: "  "))
                        .textSelection(.enabled)
                }
                Picker("Wait after unlocking", selection: $engine.config.delayMinutes) {
                    Text("Immediately").tag(0)
                    ForEach([1, 2, 3, 5, 10, 15], id: \.self) { Text("\($0) min").tag($0) }
                }
                Picker("Reminders with a due date", selection: $engine.config.dueRule) {
                    Text("Only once the due time has passed").tag(DueRule.onlyOnceDue)
                    Text("Any time").tag(DueRule.anyTime)
                }
                LabeledContent("Lists") { Text("All lists (Phase 2)") }
                LabeledContent("Don't repeat for") { Text("\(engine.config.cooldownMinutes) min") }
            }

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
            .frame(minHeight: 120)

            Text("Recent").font(.headline)
            List(engine.log.entries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.date.formatted(date: .omitted, time: .shortened))  \(entry.trigger.label) · \(entry.outcome) · fired \(entry.fired.count)")
                    if !entry.fired.isEmpty {
                        Text(entry.fired.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                    if let note = entry.note {
                        Text(note).font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            .frame(minHeight: 140)

            HStack {
                Text("Fires by adding a short alarm in Reminders, removed again after ~10 min.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit Reminders@mac") { NSApp.terminate(nil) }
            }
        }
        .padding()
        .frame(minWidth: 560, minHeight: 620)
        .task { await engine.refreshStatuses() }
    }

    static func describe(_ status: ReminderStatus) -> String {
        switch status {
        case .willFire: "Will fire"
        case .coolingDown(let until):
            "Again in \(max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))) min"
        case .notDueUntil(let date):
            Calendar.current.isDateInToday(date)
                ? "From \(date.formatted(date: .omitted, time: .shortened))"
                : "From \(date.formatted(date: .abbreviated, time: .shortened))"
        case .notMatched: "Ignored"
        case .completed: "Completed"
        }
    }
}
