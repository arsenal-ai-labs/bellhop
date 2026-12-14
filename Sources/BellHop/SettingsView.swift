import AppKit
import BellHopCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView(selection: $model.selectedTab) {
            RulesView().tabItem { Label("Rules", systemImage: "list.bullet") }.tag(SettingsTab.rules)
            SoundsView().tabItem { Label("Sounds", systemImage: "speaker.wave.2") }.tag(SettingsTab.sounds)
            ActivityView().tabItem { Label("Activity", systemImage: "clock") }.tag(SettingsTab.activity)
            GeneralView().tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsTab.general)
        }
        .padding()
    }
}

// MARK: - Rules

struct RulesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $model.selectedRuleID) {
                    ForEach($model.rules) { $rule in
                        HStack {
                            Toggle("", isOn: $rule.enabled).labelsHidden()
                            VStack(alignment: .leading) {
                                Text(rule.name).lineLimit(1)
                                Text(summary(rule)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .tag(rule.id)
                        .contextMenu {
                            Button("Duplicate") { model.duplicateRule(rule.id) }
                            Button("Delete", role: .destructive) { model.deleteRule(rule.id) }
                        }
                    }
                    .onMove { model.rules.move(fromOffsets: $0, toOffset: $1) }
                }
                .onDeleteCommand { if let id = model.selectedRuleID { model.deleteRule(id) } }
                HStack(spacing: 4) {
                    Button { model.addRule() } label: { Image(systemName: "plus") }
                    Button {
                        if let id = model.selectedRuleID { model.deleteRule(id) }
                    } label: { Image(systemName: "minus") }
                    .disabled(model.selectedRuleID == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(6)
            }
            .frame(minWidth: 240, idealWidth: 280, maxWidth: 360)

            Group {
                if let id = model.selectedRuleID, let idx = model.rules.firstIndex(where: { $0.id == id }) {
                    RuleEditor(rule: $model.rules[idx])
                } else {
                    Text("Select or add a rule").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 460)
        }
    }

    private func summary(_ r: Rule) -> String {
        var parts: [String] = []
        parts.append(r.app.isEmpty ? "Any app" : r.app)
        if !r.sender.isEmpty { parts.append(r.senderIsRegex ? "from /\(r.sender)/" : "from \(r.sender)") }
        if !r.keywords.isEmpty { parts.append("“\(r.keywords.joined(separator: ", "))”") }
        return parts.joined(separator: " · ")
    }
}

struct RuleEditor: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: SoundLibrary
    @Binding var rule: Rule
    @State private var shortcuts: [String] = []

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $rule.name)
                Toggle("Enabled", isOn: $rule.enabled)
            }

            Section("When a notification…") {
                HStack {
                    TextField("comes from app", text: $rule.app, prompt: Text("Any app (e.g. Slack, com.apple.MobileSMS)"))
                    Menu {
                        ForEach(model.suggestedApps, id: \.self) { name in
                            Button(name) { rule.app = name }
                        }
                    } label: { Image(systemName: "app.badge") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                LabeledContent("title / sender / channel") {
                    HStack {
                        TextField("", text: $rule.sender,
                                  prompt: Text(rule.senderIsRegex ? "e.g. ^(Jane|John)\\b|#prod-" : "Anyone (e.g. Jane, #prod-*)"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .font(rule.senderIsRegex ? .body.monospaced() : .body)
                        Toggle("Regex", isOn: $rule.senderIsRegex)
                            .toggleStyle(.checkbox)
                            .help("Treat this field as a regular expression")
                    }
                }
                if rule.senderIsRegex {
                    if let err = RuleMatcher.regexError(rule.sender) {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    } else {
                        Text("Case-insensitive, matched anywhere in the title or subtitle. Use | for several senders, ^…$ to match the whole title.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                TextField("contains", text: listBinding(\.keywords), prompt: Text("keywords, comma separated"))
                if rule.keywords.count > 1 {
                    Picker("match", selection: $rule.keywordMode) {
                        ForEach(KeywordMode.allCases, id: \.self) { Text("\($0.label) the keywords").tag($0) }
                    }
                }
                TextField("but not", text: listBinding(\.excludeKeywords), prompt: Text("excluded keywords, comma separated"))
                Text("Matching ignores case. Use * as a wildcard. When several rules match, the most specific one wins.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Then…") {
                Picker("Action", selection: $rule.action) {
                    ForEach(RuleAction.allCases, id: \.self) { Text($0.label).tag($0) }
                }

                switch rule.action {
                case .playSound:
                    HStack {
                        Picker("Sound", selection: $rule.soundID) {
                            soundSection("BellHop", library.builtin)
                            soundSection("macOS", library.system)
                            soundSection("Custom", library.custom)
                        }
                        Button { model.preview(soundID: rule.soundID, volume: rule.volume) } label: {
                            Image(systemName: "play.fill")
                        }
                        .help("Preview")
                    }
                    volumeSlider
                case .speak:
                    Picker("Voice", selection: $rule.voice) {
                        Text("System default").tag("")
                        ForEach(AppModel.voices, id: \.identifier) { v in
                            Text("\(v.name) (\(v.language))").tag(v.identifier)
                        }
                    }
                    volumeSlider
                case .runShortcut:
                    HStack {
                        TextField("Shortcut name", text: $rule.shortcutName)
                        Menu {
                            ForEach(shortcuts, id: \.self) { s in Button(s) { rule.shortcutName = s } }
                        } label: { Image(systemName: "list.bullet") }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    Text("The app name and notification text are passed as the shortcut's input.")
                        .font(.caption).foregroundStyle(.secondary)
                case .silence:
                    Text("Matching notifications play nothing. Useful to quiet a noisy channel under a broader rule.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Button("Test this rule") { model.perform(rule, for: nil) }
            }
        }
        .formStyle(.grouped)
        .task {
            if shortcuts.isEmpty {
                shortcuts = await Task.detached { Shortcuts.list() }.value
            }
        }
    }

    private var volumeSlider: some View {
        HStack {
            Text("Volume")
            Slider(value: $rule.volume, in: 0...2, step: 0.05)
            Text("\(Int(rule.volume * 100))%")
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(rule.volume > 1 ? .orange : .primary)
        }
    }

    @ViewBuilder
    private func soundSection(_ title: String, _ items: [SoundItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { Text($0.name).tag($0.id) }
            }
        }
    }

    private func listBinding(_ kp: WritableKeyPath<Rule, [String]>) -> Binding<String> {
        Binding(
            get: { rule[keyPath: kp].joined(separator: ", ") },
            set: { rule[keyPath: kp] = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
        )
    }
}

// MARK: - Sounds

struct SoundsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var library: SoundLibrary
    @State private var spokenText = ""
    @State private var spokenName = ""
    @State private var spokenVoice = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        HSplitView {
            List {
                section("BellHop", library.builtin)
                section("macOS", library.system)
                section("Custom", library.custom)
            }
            .frame(minWidth: 280)

            Form {
                OnlineSoundsSection()
                Section("Import") {
                    Button("Import audio file…") { importFile() }
                    Text("MP3, WAV, AIFF, M4A or CAF.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Create a spoken sound") {
                    TextField("Text", text: $spokenText, prompt: Text("e.g. Production is on fire"))
                    TextField("Name", text: $spokenName, prompt: Text("optional"))
                    Picker("Voice", selection: $spokenVoice) {
                        Text("System default").tag("")
                        ForEach(AppModel.voices, id: \.identifier) { v in
                            Text("\(v.name) (\(v.language))").tag(v.identifier)
                        }
                    }
                    HStack {
                        Button("Preview") { model.player.speak(spokenText, voiceID: spokenVoice, volume: 1) }
                        Button("Save to library") { saveSpoken() }
                            .disabled(spokenText.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                    }
                }
                if let error {
                    Text(error).foregroundStyle(.red).font(.caption)
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 340)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [SoundItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    HStack {
                        Button { model.preview(soundID: item.id) } label: { Image(systemName: "play.circle") }
                            .buttonStyle(.borderless)
                        Text(item.name)
                        Spacer()
                        if item.source == .custom {
                            Button { library.delete(item) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        error = nil
        for url in panel.urls {
            do { try library.importFile(url) } catch { self.error = error.localizedDescription }
        }
    }

    private func saveSpoken() {
        busy = true
        error = nil
        Task {
            do {
                let id = try await library.createSpokenSound(text: spokenText, voiceID: spokenVoice, name: spokenName)
                model.preview(soundID: id)
                spokenText = ""; spokenName = ""
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - Activity

struct ActivityView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text("Notifications BellHop has seen since launch").foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { model.clearLog() }.disabled(model.log.isEmpty)
            }
            Table(model.log) {
                TableColumn("Time") { e in
                    Text(e.notification.date, style: .time).foregroundStyle(.secondary)
                }
                .width(70)
                TableColumn("App") { e in Text(e.notification.appName.isEmpty ? e.notification.bundleID : e.notification.appName) }
                    .width(min: 80, ideal: 110)
                TableColumn("Title") { e in Text(e.notification.title) }
                TableColumn("Message") { e in Text(e.notification.body).lineLimit(2) }
                TableColumn("Rule") { e in
                    if let name = e.ruleName {
                        Text(name).foregroundStyle(.tint)
                    } else {
                        Button("Create rule") { model.createRule(from: e.notification) }
                            .buttonStyle(.link)
                    }
                }
                .width(min: 90, ideal: 130)
            }
        }
    }
}

// MARK: - General

struct GeneralView: View {
    @EnvironmentObject var model: AppModel
    @State private var dumpPath: String?

    var body: some View {
        Form {
            Section("Status") {
                Toggle("BellHop enabled", isOn: $model.enabled)
                LabeledContent("Accessibility") {
                    if model.axTrusted {
                        Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Grant Access…") { model.requestAccessibility() }
                    }
                }
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
            }

            Section("Setup tips") {
                Text("1. Grant Accessibility access so BellHop can read notification banners.")
                Text("2. In System Settings → Notifications, turn off “Play sound for notifications” for each app you give a BellHop rule, so you don't hear two sounds.")
                Text("3. Banners must be visible: notifications delivered silently, or while Focus hides them, can't be detected.")
                Button("Open Notification Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            }
            .font(.callout)

            Section("Diagnostics") {
                Button("Send a test notification") { sendTestNotification() }
                Button("Save Notification Center accessibility tree") {
                    if let url = model.dumpAccessibilityTree() {
                        dumpPath = url.path
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                if let dumpPath { Text(dumpPath).font(.caption).textSelection(.enabled) }
                Button("Open data folder") { NSWorkspace.shared.open(model.library.supportDir) }
            }
        }
        .formStyle(.grouped)
    }

    private func sendTestNotification() {
        // Script Editor posts the notification; it shows up in the Activity tab as "Script Editor".
        let script = "display notification \"If you can read this, BellHop can too.\" with title \"BellHop test\""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        try? p.run()
    }
}
