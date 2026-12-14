import Foundation

/// A notification banner as read from Notification Center.
public struct CapturedNotification: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    /// Display name of the posting app (e.g. "Slack"). May be empty if unknown.
    public var appName: String
    /// Bundle identifier of the posting app, when Notification Center exposes it.
    public var bundleID: String
    public var title: String
    public var subtitle: String
    public var body: String

    public init(id: UUID = UUID(), date: Date = Date(), appName: String, bundleID: String = "",
                title: String, subtitle: String = "", body: String) {
        self.id = id
        self.date = date
        self.appName = appName
        self.bundleID = bundleID
        self.title = title
        self.subtitle = subtitle
        self.body = body
    }

    /// All text fields joined, used for keyword matching.
    public var fullText: String {
        [title, subtitle, body].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Stable key used to de-duplicate the same banner seen across multiple scans.
    public var dedupeKey: String {
        [bundleID, appName, title, subtitle, body].joined(separator: "\u{1F}")
    }
}

public enum RuleAction: String, Codable, CaseIterable, Sendable {
    case playSound
    case speak
    case runShortcut
    case silence

    public var label: String {
        switch self {
        case .playSound: return "Play sound"
        case .speak: return "Speak notification"
        case .runShortcut: return "Run shortcut"
        case .silence: return "Do nothing (stop matching)"
        }
    }
}

public enum KeywordMode: String, Codable, CaseIterable, Sendable {
    case any, all
    public var label: String { self == .any ? "any of" : "all of" }
}

public struct Rule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool

    // MARK: Conditions (empty = don't care). Supports `*` and `?` wildcards.
    /// Matches app name or bundle identifier.
    public var app: String
    /// Matches the notification title — usually the sender, channel or conversation.
    public var sender: String
    /// When true, `sender` is a case-insensitive regular expression instead of text/wildcards.
    public var senderIsRegex: Bool
    /// Keywords searched in title + subtitle + body.
    public var keywords: [String]
    public var keywordMode: KeywordMode
    /// If any of these appear, the rule does not match.
    public var excludeKeywords: [String]

    // MARK: Action
    public var action: RuleAction
    public var soundID: String
    /// 0.0 ... 2.0 (values above 1.0 boost).
    public var volume: Double
    public var voice: String
    public var shortcutName: String

    public init(id: UUID = UUID(), name: String = "New Rule", enabled: Bool = true,
                app: String = "", sender: String = "", senderIsRegex: Bool = false, keywords: [String] = [],
                keywordMode: KeywordMode = .any, excludeKeywords: [String] = [],
                action: RuleAction = .playSound, soundID: String = "builtin:Chime",
                volume: Double = 1.0, voice: String = "", shortcutName: String = "") {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.app = app
        self.sender = sender
        self.senderIsRegex = senderIsRegex
        self.keywords = keywords
        self.keywordMode = keywordMode
        self.excludeKeywords = excludeKeywords
        self.action = action
        self.soundID = soundID
        self.volume = volume
        self.voice = voice
        self.shortcutName = shortcutName
    }

    // Tolerant decoding so older rule files keep loading as fields are added.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Rule()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? d.name
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        app = try c.decodeIfPresent(String.self, forKey: .app) ?? ""
        sender = try c.decodeIfPresent(String.self, forKey: .sender) ?? ""
        senderIsRegex = try c.decodeIfPresent(Bool.self, forKey: .senderIsRegex) ?? false
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        keywordMode = try c.decodeIfPresent(KeywordMode.self, forKey: .keywordMode) ?? .any
        excludeKeywords = try c.decodeIfPresent([String].self, forKey: .excludeKeywords) ?? []
        action = try c.decodeIfPresent(RuleAction.self, forKey: .action) ?? d.action
        soundID = try c.decodeIfPresent(String.self, forKey: .soundID) ?? d.soundID
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? d.volume
        voice = try c.decodeIfPresent(String.self, forKey: .voice) ?? ""
        shortcutName = try c.decodeIfPresent(String.self, forKey: .shortcutName) ?? ""
    }
}
