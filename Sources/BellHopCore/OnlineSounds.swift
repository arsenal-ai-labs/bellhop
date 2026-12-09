import Foundation

/// A sound found on an online soundboard.
public struct OnlineSound: Identifiable, Hashable, Sendable {
    public var id: String { soundURL.absoluteString }
    public var name: String
    public var slug: String
    public var soundURL: URL
    public var details: String
    /// Page on the soundboard site, for attribution / "open in browser".
    public var pageURL: URL?

    public init(name: String, slug: String, soundURL: URL, details: String = "", pageURL: URL? = nil) {
        self.name = name
        self.slug = slug
        self.soundURL = soundURL
        self.details = details
        self.pageURL = pageURL
    }
}

public struct OnlineSearchPage: Sendable {
    public var results: [OnlineSound]
    public var next: URL?
    public var total: Int?
}

/// Parsing for myinstants.com — JSON API first, HTML search page as a fallback.
public enum MyInstants {
    public static let base = URL(string: "https://www.myinstants.com")!

    public static func apiURL(query: String, page: Int = 1) -> URL {
        var c = URLComponents(url: base.appendingPathComponent("api/v1/instants/"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "name", value: query)]
        if page > 1 { c.queryItems?.append(URLQueryItem(name: "page", value: String(page))) }
        return c.url!
    }

    public static func htmlSearchURL(query: String, page: Int = 1) -> URL {
        var c = URLComponents(url: base.appendingPathComponent("en/search/"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "name", value: query)]
        if page > 1 { c.queryItems?.append(URLQueryItem(name: "page", value: String(page))) }
        return c.url!
    }

    private struct APIResponse: Decodable {
        struct Item: Decodable {
            let name: String?
            let slug: String?
            let sound: String?
            let description: String?
        }
        let count: Int?
        let next: String?
        let results: [Item]
    }

    public static func parseAPI(_ data: Data) throws -> OnlineSearchPage {
        let r = try JSONDecoder().decode(APIResponse.self, from: data)
        let results: [OnlineSound] = r.results.compactMap { item in
            guard let s = item.sound, let url = URL(string: s, relativeTo: base)?.absoluteURL else { return nil }
            let slug = item.slug ?? ""
            let name = (item.name ?? slug).trimmingCharacters(in: .whitespacesAndNewlines)
            return OnlineSound(
                name: name.isEmpty ? url.deletingPathExtension().lastPathComponent : name,
                slug: slug, soundURL: url,
                details: (item.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                pageURL: slug.isEmpty ? nil : base.appendingPathComponent("en/instant/\(slug)/")
            )
        }
        return OnlineSearchPage(results: results, next: r.next.flatMap(URL.init(string:)), total: r.count)
    }

    /// Parses buttons like:
    /// `<button class="small-button" onclick="play('/media/sounds/x.mp3', 'loader-1', 'slug')" title="Play X sound" …>`
    public static func parseSearchHTML(_ html: String) -> [OnlineSound] {
        let pattern = #"onclick="play\('([^']+)'\s*,\s*'[^']*'\s*,\s*'([^']*)'\)"\s+title="([^"]*)""#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        var seen = Set<String>()
        var out: [OnlineSound] = []
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let path = ns.substring(with: m.range(at: 1))
            let slug = ns.substring(with: m.range(at: 2))
            var title = decodeEntities(ns.substring(with: m.range(at: 3)))
            if title.hasPrefix("Play ") { title.removeFirst(5) }
            if title.hasSuffix(" sound") { title.removeLast(6) }
            guard let url = URL(string: path, relativeTo: base)?.absoluteURL, seen.insert(url.absoluteString).inserted else { continue }
            out.append(OnlineSound(name: title, slug: slug, soundURL: url,
                                   pageURL: slug.isEmpty ? nil : base.appendingPathComponent("en/instant/\(slug)/")))
        }
        return out
    }

    static func decodeEntities(_ s: String) -> String {
        var r = s
        for (k, v) in ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&lt;": "<", "&gt;": ">"] {
            r = r.replacingOccurrences(of: k, with: v)
        }
        return r
    }
}
