import RemindersAtMacCore
import RemindersAtMacKit
import SwiftUI

struct TagsTab: View {
    @Bindable var engine: Engine
    @State private var newTag = ""

    var body: some View {
        let settings = engine.settings
        TabPage(engine: engine) {
            Form {
                Section {
                    ForEach(settings.shared.genericTags, id: \.self) { tag in
                        HStack {
                            Text(tag).font(.system(.body, design: .monospaced))
                            Spacer()
                            Button { settings.shared.genericTags.removeAll { $0 == tag } } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless).focusable(false)
                            .help("Remove \(tag)")
                        }
                    }
                    HStack(spacing: 6) {
                        Text("@").foregroundStyle(.secondary)
                        TextField("New tag", text: $newTag, prompt: Text("e.g. desk"))
                            .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 180)
                            .onSubmit(add)
                        Button("Add", action: add).disabled(TagParser.normalise(newTag).isEmpty)
                        Text("e.g. @desk").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                    }
                } header: {
                    Text("Tags for every Mac")
                } footer: {
                    Text("A reminder with any of these fires on whichever Mac you sit down at. Tags for a single Mac are set on the Macs tab.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Look for tags in") {
                    Toggle("Title", isOn: .constant(true)).disabled(true)
                    Toggle(isOn: Bindable(settings).shared.searchNotes) {
                        Captioned(title: "Notes", caption: "Also match tags written in the reminder’s notes")
                    }
                }
                .toggleStyle(.switch)

                Section("How matching works on \(settings.thisMac?.name ?? ThisMac.computerName)") {
                    ForEach(examples, id: \.title) { example in
                        HStack {
                            taggedTitle(example.title)
                            Spacer()
                            Text(example.caption).font(.caption).foregroundStyle(.secondary)
                            Badge(text: example.badge, kind: example.fires ? .fires : .neutral)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private struct Example { let title: String; let caption: String; let badge: String; let fires: Bool }

    /// Live examples built from the current tags and aliases.
    private var examples: [Example] {
        let settings = engine.settings
        let matcher = settings.checkConfig.matcher
        var titles: [String] = []
        if let generic = settings.shared.genericTags.first { titles.append("Back up photos @\(TagParser.normalise(generic))") }
        if let mine = settings.thisMac?.matchingAliases.first { titles.append("Update Xcode @\(mine)") }
        if let other = settings.otherMacs.first(where: { !$0.matchingAliases.isEmpty }) {
            titles.append("Export video @\(other.matchingAliases[0])")
        }
        titles += ["Call plumber @home", "Email anna@example.com"]
        return titles.map { title in
            switch matcher.decide(title: title, notes: nil, searchNotes: false) {
            case .generic: Example(title: title, caption: "tag for every Mac", badge: "Fires", fires: true)
            case .thisMac: Example(title: title, caption: "this Mac’s alias", badge: "Fires", fires: true)
            case .otherMac(let tag):
                Example(title: title, caption: "\(settings.otherMacs.first { $0.matchingAliases.contains(tag) }?.name ?? "another Mac") only",
                        badge: "Not here", fires: false)
            case .ignored:
                Example(title: title, caption: title.contains("anna@") ? "@ inside a word" : "not a Mac or tag",
                        badge: "Ignored", fires: false)
            }
        }
    }

    private func add() {
        let normalised = TagParser.normalise(newTag)
        guard !normalised.isEmpty,
              !engine.settings.shared.genericTags.map(TagParser.normalise).contains(normalised) else { return }
        engine.settings.shared.genericTags.append("@" + normalised)
        newTag = ""
    }
}
