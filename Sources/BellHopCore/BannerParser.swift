import Foundation

/// Raw data scraped from a Notification Center banner element via Accessibility.
public struct RawBanner: Sendable {
    /// `AXStackingIdentifier`, e.g. "bundleIdentifier=com.tinyspeck.slackmacgap,threadIdentifier=…"
    public var stackingIdentifier: String
    /// `AXDescription` of the banner group, usually "App, Title, Body".
    public var description: String
    /// AXStaticText children in visual order, with their AXIdentifier when present.
    public var texts: [(identifier: String, value: String)]

    public init(stackingIdentifier: String = "", description: String = "",
                texts: [(identifier: String, value: String)] = []) {
        self.stackingIdentifier = stackingIdentifier
        self.description = description
        self.texts = texts
    }
}

public enum BannerParser {
    /// Extracts `bundleIdentifier=` from an AXStackingIdentifier.
    public static func bundleID(fromStacking s: String) -> String {
        for part in s.split(separator: ",") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, kv[0].trimmingCharacters(in: .whitespaces) == "bundleIdentifier" {
                return String(kv[1]).trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    /// Builds a CapturedNotification. `appNameForBundle` resolves display names (e.g. via NSWorkspace).
    public static func parse(_ raw: RawBanner, appNameForBundle: (String) -> String?) -> CapturedNotification? {
        let bundle = bundleID(fromStacking: raw.stackingIdentifier)
        var appName = bundle.isEmpty ? "" : (appNameForBundle(bundle) ?? "")

        var title = "", subtitle = "", body = ""
        let texts = raw.texts.map { (id: $0.identifier.lowercased(), v: $0.value.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.v.isEmpty }

        // Prefer explicit identifiers when Notification Center provides them.
        for t in texts {
            if t.id.contains("title") && !t.id.contains("sub") && title.isEmpty { title = t.v }
            else if t.id.contains("subtitle") && subtitle.isEmpty { subtitle = t.v }
            else if t.id.contains("body") && body.isEmpty { body = t.v }
        }
        if title.isEmpty && body.isEmpty {
            // Positional fallback: [title, (subtitle), body]
            let vals = texts.map(\.v).filter { !looksLikeTimestamp($0) }
            switch vals.count {
            case 0: break
            case 1: title = vals[0]
            case 2: title = vals[0]; body = vals[1]
            default: title = vals[0]; subtitle = vals[1]; body = vals[2...].joined(separator: "\n")
            }
        }

        // Description is typically "AppName, Title, Body" — use it to fill gaps.
        let descParts = raw.description.components(separatedBy: ", ")
        if appName.isEmpty, descParts.count >= 2 {
            let first = descParts[0].trimmingCharacters(in: .whitespaces)
            if first != title { appName = first }
        }
        if title.isEmpty && body.isEmpty && descParts.count >= 2 {
            let rest = appName.isEmpty ? descParts : Array(descParts.dropFirst())
            title = rest.first ?? ""
            body = rest.dropFirst().joined(separator: ", ")
        }

        if title.isEmpty && body.isEmpty && subtitle.isEmpty { return nil }
        return CapturedNotification(appName: appName, bundleID: bundle, title: title, subtitle: subtitle, body: body)
    }

    /// Banners show relative times like "now", "2m ago", "10:42". Filter them out of text.
    public static func looksLikeTimestamp(_ s: String) -> Bool {
        let l = s.lowercased()
        if ["now", "just now", "yesterday"].contains(l) { return true }
        if l.range(of: #"^\d+\s?(s|m|h|d|min|mins|hr|hrs)( ago)?$"#, options: .regularExpression) != nil { return true }
        if l.range(of: #"^\d{1,2}:\d{2}(\s?[ap]m)?$"#, options: .regularExpression) != nil { return true }
        return false
    }
}
