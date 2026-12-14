#if canImport(XCTest)
import XCTest
#endif
import BellHopCore
import Foundation

final class RuleMatcherTests: XCTestCase {
    let slackProd = CapturedNotification(appName: "Slack", bundleID: "com.tinyspeck.slackmacgap",
                                         title: "#prod-alerts", body: "Deploy failed on api-7")
    let slackDM = CapturedNotification(appName: "Slack", bundleID: "com.tinyspeck.slackmacgap",
                                       title: "Jane Doe", body: "lunch?")

    func testAppMatchesNameOrBundleExactly() {
        XCTAssertTrue(RuleMatcher.matches(Rule(app: "slack"), slackDM))
        XCTAssertTrue(RuleMatcher.matches(Rule(app: "com.tinyspeck.slackmacgap"), slackDM))
        XCTAssertFalse(RuleMatcher.matches(Rule(app: "Sla"), slackDM))
        XCTAssertTrue(RuleMatcher.matches(Rule(app: "com.tinyspeck.*"), slackDM))
    }

    func testSenderWildcard() {
        XCTAssertTrue(RuleMatcher.matches(Rule(sender: "#prod-*"), slackProd))
        XCTAssertFalse(RuleMatcher.matches(Rule(sender: "#prod-*"), slackDM))
        XCTAssertTrue(RuleMatcher.matches(Rule(sender: "jane"), slackDM))
    }

    func testKeywordsAnyAllAndExclude() {
        XCTAssertTrue(RuleMatcher.matches(Rule(keywords: ["deploy", "nope"]), slackProd))
        XCTAssertFalse(RuleMatcher.matches(Rule(keywords: ["deploy", "nope"], keywordMode: .all), slackProd))
        XCTAssertTrue(RuleMatcher.matches(Rule(keywords: ["deploy", "api-*"], keywordMode: .all), slackProd))
        XCTAssertFalse(RuleMatcher.matches(Rule(keywords: ["deploy"], excludeKeywords: ["failed"]), slackProd))
    }

    func testSenderRegex() {
        let multi = Rule(sender: "^(jane doe|john)$", senderIsRegex: true)
        XCTAssertTrue(RuleMatcher.matches(multi, slackDM))
        XCTAssertFalse(RuleMatcher.matches(multi, slackProd))
        let jane2 = CapturedNotification(appName: "Slack", title: "Jane Doe (2)", body: "x")
        XCTAssertFalse(RuleMatcher.matches(multi, jane2))          // anchored: whole title only
        XCTAssertTrue(RuleMatcher.matches(Rule(sender: "jane|#prod-", senderIsRegex: true), slackProd))
        XCTAssertTrue(RuleMatcher.matches(Rule(sender: #"#prod-\w+"#, senderIsRegex: true), slackProd))
        // Regex mode doesn't treat * as a wildcard; invalid patterns never match.
        XCTAssertFalse(RuleMatcher.matches(Rule(sender: "(", senderIsRegex: true), slackDM))
        XCTAssertNotNil(RuleMatcher.regexError("("))
        XCTAssertNil(RuleMatcher.regexError("^a|b$"))
    }

    func testRegexFieldDecodesWithDefault() {
        let old = #"{"name":"x","sender":"Jane"}"#
        let r = try! JSONDecoder().decode(Rule.self, from: Data(old.utf8))
        XCTAssertFalse(r.senderIsRegex)
        var re = r; re.senderIsRegex = true
        let round = try! JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(re))
        XCTAssertTrue(round.senderIsRegex)
    }

    func testDisabledNeverMatches() {
        XCTAssertFalse(RuleMatcher.matches(Rule(enabled: false), slackDM))
    }

    func testMostSpecificWins() {
        let general = Rule(name: "general", app: "Slack")
        let prod = Rule(name: "prod", app: "Slack", sender: "#prod-*")
        let fail = Rule(name: "fail", app: "Slack", sender: "#prod-*", keywords: ["failed"])
        XCTAssertEqual(RuleMatcher.bestMatch([general, prod, fail], for: slackProd)?.name, "fail")
        XCTAssertEqual(RuleMatcher.bestMatch([general, prod, fail], for: slackDM)?.name, "general")
        XCTAssertNil(RuleMatcher.bestMatch([Rule(app: "Mail")], for: slackDM))
    }

    func testTiesGoToFirst() {
        let a = Rule(name: "a", app: "Slack"), b = Rule(name: "b", app: "Slack")
        XCTAssertEqual(RuleMatcher.bestMatch([a, b], for: slackDM)?.name, "a")
    }
}

final class BannerParserTests: XCTestCase {
    func testStackingBundle() {
        XCTAssertEqual(BannerParser.bundleID(fromStacking: "bundleIdentifier=com.apple.MobileSMS,threadIdentifier=abc"),
                       "com.apple.MobileSMS")
    }

    func testIdentifiedTexts() {
        let raw = RawBanner(stackingIdentifier: "bundleIdentifier=com.x.app",
                            texts: [("title", "Jane"), ("subtitle", "Re: hi"), ("body", "hello"), ("", "now")])
        let n = BannerParser.parse(raw) { _ in "XApp" }!
        XCTAssertEqual(n.appName, "XApp")
        XCTAssertEqual(n.title, "Jane")
        XCTAssertEqual(n.subtitle, "Re: hi")
        XCTAssertEqual(n.body, "hello")
    }

    func testPositionalAndDescriptionFallback() {
        let raw = RawBanner(description: "Slack, Jane, hello there", texts: [("", "Jane"), ("", "2m ago"), ("", "hello there")])
        let n = BannerParser.parse(raw) { _ in nil }!
        XCTAssertEqual(n.appName, "Slack")
        XCTAssertEqual(n.title, "Jane")
        XCTAssertEqual(n.body, "hello there")
    }

    func testEmptyIsNil() {
        XCTAssertNil(BannerParser.parse(RawBanner()) { _ in nil })
    }
}

final class ToneSynthTests: XCTestCase {
    func testPresetsRenderValidWav() {
        for p in ToneSynth.presets {
            let s = ToneSynth.render(p)
            XCTAssertGreaterThan(s.count, 1000, p.name)
            XCTAssertLessThanOrEqual(s.map(abs).max()!, 1.0, p.name)
            let d = ToneSynth.wavData(s)
            XCTAssertEqual(String(decoding: d.prefix(4), as: UTF8.self), "RIFF")
            XCTAssertEqual(d.count, 44 + s.count * 2)
        }
    }
}
