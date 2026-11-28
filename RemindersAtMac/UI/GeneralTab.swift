import RemindersAtMacCore
import RemindersAtMacKit
import SwiftUI

struct GeneralTab: View {
    @Bindable var engine: Engine

    var body: some View {
        let settings = engine.settings
        TabPage(engine: engine) {
            Form {
                Section("This Mac") {
                    Toggle(isOn: Bindable(settings).local.enabled) { Captioned(title: "Enabled on this Mac", pill: "This Mac only") }
                    Toggle(isOn: Binding(get: { engine.loginItem.isOn }, set: { engine.loginItem.set($0) })) {
                        Captioned(title: "Launch at login",
                                  caption: engine.loginItem.needsApproval ? "Waiting for approval in System Settings › General › Login Items" : nil,
                                  pill: "This Mac only")
                    }
                    if engine.loginItem.needsApproval {
                        Button("Open Login Items Settings") { engine.loginItem.openSystemSettings() }
                    }
                }
                .toggleStyle(.switch)

                Section {
                    Picker(selection: Bindable(settings).shared.delayMinutes) {
                        ForEach(SharedSettings.delayOptions, id: \.self) { m in
                            Text(m == 0 ? "Immediately" : "\(m) minute\(m == 1 ? "" : "s")").tag(m)
                        }
                    } label: {
                        Captioned(title: "Wait after unlocking", caption: "Cancelled if the Mac locks or sleeps again first")
                    }
                    Picker(selection: Bindable(settings).local.cooldownMinutes) {
                        ForEach(LocalSettings.cooldownOptions, id: \.self) { m in
                            Text(m < 60 ? "\(m) minutes" : "\(m / 60) hour\(m == 60 ? "" : "s")").tag(m)
                        }
                    } label: {
                        Captioned(title: "Don’t repeat the same reminder for",
                                  caption: "Another unlock within this time won’t fire it again", pill: "This Mac only")
                    }
                } header: {
                    Text("When you sit down")
                } footer: {
                    Text("Checks run when you unlock, wake the Mac or log in.").font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    Picker("", selection: Bindable(settings).shared.dueRule) {
                        Captioned(title: "Only once the due time has passed",
                                  caption: "“Pay invoice @mac” due 10pm alerts at 10pm, then on every unlock after that.")
                            .tag(DueRule.onlyOnceDue)
                        Captioned(title: "Any time",
                                  caption: "Alerts on unlock before 10pm as well, and at 10pm as usual.")
                            .tag(DueRule.anyTime)
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                } header: {
                    Text("Reminders with a due date")
                } footer: {
                    Text("Reminders without a date always count. Completed reminders never do.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}
