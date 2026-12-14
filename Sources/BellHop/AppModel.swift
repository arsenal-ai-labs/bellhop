import AppKit
@preconcurrency import AVFoundation
import BellHopCore
import ServiceManagement
import SwiftUI

struct LogEntry: Identifiable, Hashable {
    let id = UUID()
    let notification: CapturedNotification
    let ruleID: UUID?
    let ruleName: String?
}

enum SettingsTab: Hashable { case rules, sounds, activity, general }

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var rules: [Rule] = [] { didSet { if !loading { saveRules() } } }
    @Published private(set) var log: [LogEntry] = []
    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "enabled") }
    }
    @Published private(set) var axTrusted = false
    @Published var selectedRuleID: UUID?
    @Published var selectedTab: SettingsTab = .rules
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    let library = SoundLibrary()
    let player = AudioPlayer()
    private let watcher = NotificationWatcher()
    private var trustTimer: Timer?
    private var loading = false

    private var rulesURL: URL { library.supportDir.appendingPathComponent("rules.json") }

    private init() {
        loadRules()
        watcher.onBanner = { [weak self] raw in self?.handle(raw) }
        refreshTrust()
        // Accessibility can be granted/revoked any time; keep checking.
        trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshTrust() }
        }
    }

    // MARK: - Permissions

    func requestAccessibility() {
        _ = AX.isTrusted(prompt: true)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private func refreshTrust() {
        let t = AX.isTrusted(prompt: false)
        if t != axTrusted { axTrusted = t; DebugLog.write("accessibility trusted=\(t)") }
        if t && !watcher.isRunning { watcher.start() }
        if !t && watcher.isRunning { watcher.stop() }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("BellHop: launch at login failed: \(error)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Notifications

    private func handle(_ raw: RawBanner) {
        guard let n = BannerParser.parse(raw, appNameForBundle: Self.appName(forBundle:)) else {
            DebugLog.write("parse: could not parse banner")
            return
        }
        let rule = enabled ? RuleMatcher.bestMatch(rules, for: n) : nil
        DebugLog.write("notification: app=\(n.appName.debugDescription) bundle=\(n.bundleID) title=\(n.title.debugDescription) body=\(n.body.debugDescription) -> rule=\(rule?.name ?? "none") enabled=\(enabled)")
        if let rule {
            perform(rule, for: n)
        } else if enabled && n.title == Self.testTitle {
            // The diagnostics test notification always chimes so setup can be verified without rules.
            preview(soundID: "builtin:Chime")
        }
        log.insert(LogEntry(notification: n, ruleID: rule?.id, ruleName: rule?.name), at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
    }

    func perform(_ rule: Rule, for n: CapturedNotification?) {
        switch rule.action {
        case .playSound:
            if let item = library.item(for: rule.soundID) {
                player.play(url: item.url, volume: rule.volume)
            } else {
                NSSound.beep()
            }
        case .speak:
            let text: String
            if let n {
                let who = n.title.isEmpty ? n.appName : n.title
                text = n.body.isEmpty ? who : "\(who): \(n.body)"
            } else {
                text = "This is a test notification from BellHop."
            }
            player.speak(text, voiceID: rule.voice, volume: rule.volume)
        case .runShortcut:
            guard !rule.shortcutName.isEmpty else { return }
            let input = n.map { "\($0.appName)\n\($0.fullText)" } ?? "BellHop test"
            Shortcuts.run(name: rule.shortcutName, input: input)
        case .silence:
            break
        }
    }

    func preview(soundID: String, volume: Double = 1) {
        guard let item = library.item(for: soundID) else { return }
        player.play(url: item.url, volume: volume)
    }

    /// Simulates a notification to check which rule would fire.
    func test(_ n: CapturedNotification) -> Rule? {
        RuleMatcher.bestMatch(rules, for: n)
    }

    func clearLog() { log.removeAll() }

    /// Replace rules in memory without saving (snapshot mode only).
    func snapshotRules(_ r: [Rule]) {
        loading = true
        rules = r
        loading = false
    }

    func recordForSnapshot(_ n: CapturedNotification) {
        let all = rules.map { r -> Rule in var r = r; r.enabled = true; return r }
        let rule = RuleMatcher.bestMatch(all, for: n)
        log.append(LogEntry(notification: n, ruleID: rule?.id, ruleName: rule?.name))
    }

    func dumpAccessibilityTree() -> URL? {
        let text = watcher.dumpTree()
        let url = library.supportDir.appendingPathComponent("notification-center-ax.txt")
        do { try text.write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }

    // MARK: - Rules

    @discardableResult
    func addRule(_ rule: Rule = Rule()) -> Rule {
        rules.append(rule)
        selectedRuleID = rule.id
        selectedTab = .rules
        return rule
    }

    func createRule(from n: CapturedNotification) {
        var r = Rule(name: n.title.isEmpty ? n.appName : "\(n.appName) – \(n.title)")
        r.app = n.appName.isEmpty ? n.bundleID : n.appName
        r.sender = n.title
        addRule(r)
    }

    func deleteRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        if selectedRuleID == id { selectedRuleID = rules.first?.id }
    }

    func duplicateRule(_ id: UUID) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        var copy = rules[i]
        copy.id = UUID()
        copy.name += " copy"
        rules.insert(copy, at: i + 1)
        selectedRuleID = copy.id
    }

    private func loadRules() {
        loading = true
        defer { loading = false }
        if let data = try? Data(contentsOf: rulesURL),
           let decoded = try? JSONDecoder().decode([Rule].self, from: data) {
            rules = decoded
        } else {
            rules = Self.sampleRules
        }
        selectedRuleID = rules.first?.id
    }

    private func saveRules() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(rules) else { return }
        try? data.write(to: rulesURL, options: .atomic)
    }

    static let testTitle = "BellHop test"

    static let sampleRules: [Rule] = [
        Rule(name: "Slack", enabled: false, app: "Slack", soundID: "builtin:Marimba", volume: 0.8),
        Rule(name: "Slack – production alerts", enabled: false, app: "Slack", sender: "#prod-*",
             excludeKeywords: ["resolved"], soundID: "builtin:Alarm", volume: 1.5),
        Rule(name: "Messages", enabled: false, app: "Messages", soundID: "builtin:Double Ping"),
        Rule(name: "Calendar", enabled: false, app: "Calendar", soundID: "builtin:Chime"),
    ]

    // MARK: - Helpers

    static func appName(forBundle id: String) -> String? {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first, let n = app.localizedName {
            return n
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return nil
    }

    /// Apps worth suggesting in the rule editor: running regular apps + apps seen in the log.
    var suggestedApps: [String] {
        var names = Set(log.map(\.notification.appName).filter { !$0.isEmpty })
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
            if let n = a.localizedName { names.insert(n) }
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().sorted { ($0.language, $0.name) < ($1.language, $1.name) }
    }
}
