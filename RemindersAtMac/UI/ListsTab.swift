import RemindersAtMacCore
import RemindersAtMacKit
import SwiftUI

struct ListsTab: View {
    @Bindable var engine: Engine

    var body: some View {
        let settings = engine.settings
        let available = engine.lists.map(\.ref)
        // Accounts in a stable order, "On My Mac"-style local accounts last.
        let groups = Dictionary(grouping: engine.lists, by: \.ref.accountTitle)
            .sorted { a, b in
                let aLocal = a.value.first?.isLocal ?? false, bLocal = b.value.first?.isLocal ?? false
                return aLocal != bLocal ? !aLocal : a.key.localizedCaseInsensitiveCompare(b.key) == .orderedAscending
            }
        TabPage(engine: engine) {
            Form {
                Section {
                    Toggle(isOn: Binding(get: { settings.shared.monitorAllLists },
                                         set: { settings.setMonitorAll($0, available: available) })) {
                        Captioned(title: "Monitor all lists", caption: "Includes lists you add later")
                    }
                    .toggleStyle(.switch)
                }
                ForEach(groups, id: \.key) { account, lists in
                    Section(account) {
                        ForEach(lists) { list in
                            Toggle(isOn: Binding(get: { settings.isMonitored(list.ref) },
                                                 set: { settings.setMonitored(list.ref, $0, available: available) })) {
                                HStack(spacing: 10) {
                                    Circle().fill(Color(hex: list.colorHex)).frame(width: 12, height: 12)
                                    Text(list.ref.listTitle)
                                    Spacer()
                                    if list.isLocal { Pill("This Mac only") }
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
                Section {
                } footer: {
                    Text("Lists are remembered by name and account, so the same choice applies on every Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}
