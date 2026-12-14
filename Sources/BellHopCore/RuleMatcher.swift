import Foundation

public enum RuleMatcher {
    /// Case- and diacritic-insensitive substring match. `*` and `?` wildcards are
    /// supported anywhere in the pattern (e.g. `#prod-*`, `deploy*fail`).
    public static func wildcardMatch(_ pattern: String, _ value: String) -> Bool {
        let p = normalize(pattern)
        let v = normalize(value)
        if p.isEmpty { return true }
        if !p.contains("*") && !p.contains("?") { return v.contains(p) }
        return globMatch(Array("*" + p + "*"), Array(v))
    }

    /// Returns whether a rule matches a notification.
    public static func matches(_ rule: Rule, _ n: CapturedNotification) -> Bool {
        guard rule.enabled else { return false }

        let app = rule.app.trimmingCharacters(in: .whitespaces)
        if !app.isEmpty {
            let hit = exactOrGlob(app, n.appName) || exactOrGlob(app, n.bundleID)
            if !hit { return false }
        }

        let sender = rule.sender.trimmingCharacters(in: .whitespaces)
        if !sender.isEmpty {
            let match: (String) -> Bool = rule.senderIsRegex
                ? { regexMatch(sender, $0) }
                : { wildcardMatch(sender, $0) }
            if !(match(n.title) || match(n.subtitle)) { return false }
        }

        let text = n.fullText
        let kws = cleaned(rule.keywords)
        if !kws.isEmpty {
            switch rule.keywordMode {
            case .any: if !kws.contains(where: { wildcardMatch($0, text) }) { return false }
            case .all: if !kws.allSatisfy({ wildcardMatch($0, text) }) { return false }
            }
        }

        let excl = cleaned(rule.excludeKeywords)
        if excl.contains(where: { wildcardMatch($0, text) }) { return false }

        return true
    }

    /// Higher = more specific. Used to pick a single winner among matching rules.
    public static func specificity(_ rule: Rule) -> Int {
        var s = 0
        if !rule.app.trimmingCharacters(in: .whitespaces).isEmpty { s += 10 }
        if !rule.sender.trimmingCharacters(in: .whitespaces).isEmpty { s += 20 }
        let kws = cleaned(rule.keywords)
        if !kws.isEmpty { s += 20 + (rule.keywordMode == .all ? kws.count * 2 : 1) }
        if !cleaned(rule.excludeKeywords).isEmpty { s += 5 }
        // Wildcards are less specific than literal text.
        // Wildcards and regexes are less specific than literal text.
        if (rule.app + (rule.senderIsRegex ? "" : rule.sender) + kws.joined()).contains("*") || rule.senderIsRegex { s -= 1 }
        return s
    }

    /// The most specific matching rule; ties go to the rule listed first.
    public static func bestMatch(_ rules: [Rule], for n: CapturedNotification) -> Rule? {
        var best: (rule: Rule, score: Int)?
        for r in rules where matches(r, n) {
            let s = specificity(r)
            if best == nil || s > best!.score { best = (r, s) }
        }
        return best?.rule
    }

    // MARK: - Regex

    private static let regexCache = NSCache<NSString, NSRegularExpression>()

    private static func compiled(_ pattern: String) -> NSRegularExpression? {
        if let r = regexCache.object(forKey: pattern as NSString) { return r }
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        regexCache.setObject(r, forKey: pattern as NSString)
        return r
    }

    /// Case-insensitive regex search anywhere in `value`. Invalid patterns never match.
    public static func regexMatch(_ pattern: String, _ value: String) -> Bool {
        guard !value.isEmpty, let r = compiled(pattern) else { return false }
        return r.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }

    /// Human-readable error for an invalid pattern, or nil when it compiles.
    public static func regexError(_ pattern: String) -> String? {
        let p = pattern.trimmingCharacters(in: .whitespaces)
        if p.isEmpty { return nil }
        do { _ = try NSRegularExpression(pattern: p, options: [.caseInsensitive]); return nil }
        catch { return "Invalid regular expression" }
    }

    // MARK: - Helpers

    private static func cleaned(_ list: [String]) -> [String] {
        list.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// App names should match exactly ("Mail" must not match "Mailspring") unless wildcards are used.
    private static func exactOrGlob(_ pattern: String, _ value: String) -> Bool {
        let p = normalize(pattern), v = normalize(value)
        if v.isEmpty { return false }
        if p.contains("*") || p.contains("?") { return globMatch(Array(p), Array(v)) }
        return p == v
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Iterative glob matcher supporting `*` and `?`.
    private static func globMatch(_ p: [Character], _ v: [Character]) -> Bool {
        var pi = 0, vi = 0, star = -1, mark = 0
        while vi < v.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == v[vi]) {
                pi += 1; vi += 1
            } else if pi < p.count && p[pi] == "*" {
                star = pi; mark = vi; pi += 1
            } else if star != -1 {
                pi = star + 1; mark += 1; vi = mark
            } else {
                return false
            }
        }
        while pi < p.count && p[pi] == "*" { pi += 1 }
        return pi == p.count
    }
}
