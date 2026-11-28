import SwiftUI

/// Phase 1 spike UI. Throwaway.
struct FireSpikeView: View {
    @Bindable var spike: FireSpike

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reminders access: \(spike.accessText)").font(.callout).foregroundStyle(.secondary)

            Form {
                Picker("Reminder (titles with @)", selection: $spike.selectedID) {
                    ForEach(spike.items) { item in
                        Text(item.label).tag(Optional(item.id))
                    }
                }
                Picker("Alarm in", selection: $spike.leadSeconds) {
                    Text("15 s").tag(15)
                    Text("30 s").tag(30)
                    Text("60 s").tag(60)
                }
                .pickerStyle(.segmented)
                Picker("Remove after", selection: $spike.removeAfterSeconds) {
                    Text("2 min").tag(120)
                    Text("5 min").tag(300)
                    Text("10 min").tag(600)
                }
                .pickerStyle(.segmented)
                Toggle("Fallback: also set a temporary due date (restored at cleanup)", isOn: $spike.useFallbackDueDate)
            }

            HStack {
                Button("Fire test") { spike.fireTest() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(spike.selectedID == nil)
                Button("Clean up now (\(spike.records.count) pending)") { spike.sweep(onlyExpired: false) }
                    .disabled(spike.records.isEmpty)
                Button("Reload list") { spike.reload() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }

            HStack {
                Text("Log").font(.headline)
                Spacer()
                Button("Copy log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(spike.log.reversed().joined(separator: "\n"), forType: .string)
                }
                .disabled(spike.log.isEmpty)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(spike.log.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.quaternary.opacity(0.3))
        }
        .padding()
        .frame(minWidth: 520, minHeight: 520)
    }
}
