import RemindersAtMacCore
import RemindersAtMacKit
import SwiftUI

struct ActivityTab: View {
    @Bindable var engine: Engine

    var body: some View {
        TabPage(engine: engine) {
            Form {
                Section {
                    if engine.statuses.isEmpty {
                        Text("No tagged reminders in the monitored lists right now.").foregroundStyle(.secondary)
                    }
                    ForEach(engine.statuses) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                taggedTitle(row.title)
                                Text(caption(for: row)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            badge(for: row.status)
                        }
                    }
                } header: {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Matching reminders on this Mac")
                            Text("What would happen if you unlocked right now").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Test now") { engine.testNow() }
                            .buttonStyle(.borderedProminent)
                            .help("Check now, skipping the wait (the don’t-repeat time still applies)")
                    }
                }

                Section {
                    if engine.log.entries.isEmpty {
                        Text("Nothing yet.").foregroundStyle(.secondary)
                    }
                    ForEach(engine.log.entries.prefix(20)) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(time(entry.date.addingTimeInterval(TimeInterval((entry.delayMinutes ?? 0) * 60))))
                                .font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                describe(entry)
                                if !entry.fired.isEmpty {
                                    Text(entry.fired.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                                }
                                if let note = entry.note {
                                    Text(note).font(.caption).foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Recent")
                } footer: {
                    Text("Firing adds a one-off alarm so Reminders (and apps like Unforgotten) alert you on every device. The alarm is removed about 10 minutes later.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .task { await engine.refresh() }
        }
    }

    private func caption(for row: Engine.StatusRow) -> String {
        var parts = [row.listTitle]
        if case .coolingDown(let until) = row.status {
            let firedAt = until.addingTimeInterval(-TimeInterval(engine.settings.local.cooldownMinutes * 60))
            parts.append("fired \(max(0, Int(Date().timeIntervalSince(firedAt) / 60))) min ago")
        } else if let due = row.due, let start = DueDate.start(of: due) {
            let when = Calendar.current.isDateInToday(start) ? "today" : start.formatted(.dateTime.day().month(.abbreviated))
            let at = due.hour == nil ? "" : " " + time(start)
            parts.append((start <= Date() ? "was due " : "due ") + when + at)
        } else {
            parts.append("no date")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func badge(for status: ReminderStatus) -> some View {
        switch status {
        case .willFire: Badge(text: "Will fire", kind: .fires)
        case .coolingDown(let until):
            Badge(text: "Again in \(max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))) min", kind: .neutral)
        case .notDueUntil(let date):
            Badge(text: Calendar.current.isDateInToday(date) ? "From \(time(date))"
                                                             : "From \(date.formatted(.dateTime.day().month(.abbreviated)))",
                  kind: .waiting)
        case .notMatched: Badge(text: "Ignored", kind: .neutral)
        case .completed: Badge(text: "Completed", kind: .neutral)
        }
    }

    /// "Unlocked at 14:02 · checked after 3 min · 1 fired"
    private func describe(_ entry: ActivityEntry) -> Text {
        let event: String = switch entry.trigger {
        case .unlock: "Unlocked at \(time(entry.date))"
        case .wake: "Woke at \(time(entry.date))"
        case .sessionActive: "Switched back at \(time(entry.date))"
        case .launch: "Started at \(time(entry.date))"
        case .testNow: "Test now"
        }
        if let reason = entry.cancelReason {
            return Text("\(event) · \(reason) before the wait ended · cancelled")
        }
        if entry.noAccess == true { return Text("\(event) · no Reminders access") }
        let delay = entry.delayMinutes.map { $0 == 0 ? "checked immediately" : "checked after \($0) min" } ?? entry.outcome
        let fired = entry.fired.isEmpty ? Text("nothing to fire") : Text("\(entry.fired.count) fired").bold()
        return Text("\(event) · \(delay) · ") + fired
    }

    private func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
