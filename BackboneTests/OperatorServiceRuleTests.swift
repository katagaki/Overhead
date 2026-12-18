import Foundation
import Testing
@testable import Backbone

@Suite("On-device operator status")
struct OperatorServiceRuleTests {
    private func rule(_ json: String) throws -> OperatorServiceRule {
        try JSONDecoder().decode(OperatorServiceRule.self, from: Data(json.utf8))
    }

    @Test func scopeAndRecovery() throws {
        let source = try rule(#"{"format":"html","start":"<main>","end":"</main>"}"#)
        func status(_ html: String) -> OperatorServiceRule.Status? {
            source.parse(Data(html.utf8), lineID: "L")
        }
        #expect(status("<script><main>遅延</main></script><main><b>平常運転</b></main>運転見合わせ") == .normal)
        #expect(status("<!--<main>運転見合わせ</main>--><main>遅れが出ています。</main>") == .delayed)
        #expect(status("<main>運転を見合わせております。</main>") == .suspended)
        #expect(status("<main>遅れが出ていますが、運転を再開しました。</main>") == nil)
        #expect(status("<main>運転再開見込</main>") == nil)
        #expect(status("<main>遅延証明書</main>") == nil)
        #expect(status("<main>遅延") == nil)
        #expect(status("ログイン") == nil)
    }

    @Test func separateRoutesAndHistory() throws {
        let source = try rule(#"{"format":"json","lineKeys":{"A":"a","B":"b"},"path":["items","0","{line}"]}"#)
        let payload = Data(#"{"items":[{"a":"遅延","b":"平常運転"},{"b":"運転見合わせ"}]}"#.utf8)
        #expect(source.parse(payload, lineID: "A") == .delayed)
        #expect(source.parse(payload, lineID: "B") == .normal)
        #expect(source.parse(payload, lineID: "C") == nil)
        #expect(source.parse(Data(), lineID: "A") == nil)
    }

    @Test func xmlStatusIsBoundedByItsOwnRecord() throws {
        let source = try rule(#"{"format":"xml","start":"<name>{line}</name>","end":"</row>","fieldStart":"<s>","fieldEnd":"</s>","lineKeys":{"A":"甲","B":"乙"}}"#)
        let payload = Data("<row><name>甲</name></row><row><name>乙</name><s>一部運休</s></row>".utf8)
        #expect(source.parse(payload, lineID: "A") == nil)
        #expect(source.parse(payload, lineID: "B") == .partial)
    }

    @Test func matchByRouteInsteadOfArrayOrder() throws {
        let source = try rule(#"{"format":"json","records":"items","matchPath":["line","id"],"path":["status","name"],"lineKeys":{"Blue":"1","Green":"2"}}"#)
        let data = Data(#"{"items":[{"line":{"id":"2"},"status":{"name":"遅延"}}]}"#.utf8)
        #expect(source.parse(data, lineID: "Blue") == nil)
        #expect(source.parse(data, lineID: "Green") == .delayed)
    }

    @Test func alternateFieldAndProviderVocabulary() throws {
        let source = try rule(#"{"format":"json","path":["incident","label"],"fallbackPath":["message"],"statuses":{"遅れあり":"delayed"}}"#)
        let data = Data(#"{"incident":{"label":"遅れあり"},"message":"平常運転"}"#.utf8)
        #expect(source.parse(data, lineID: "L") == .delayed)
        #expect(source.parse(Data(#"{"message":"平常運転"}"#.utf8), lineID: "L") == .normal)
    }

    @Test func disabledAndInvalidSources() throws {
        let manual = try rule(#"{"format":"manual"}"#)
        #expect(manual.source(statusPage: "https://example.org", lineID: "A") == nil)
        let source = try rule(#"{"format":"text","start":"[","end":"]"}"#)
        for url in ["http://example.org", "file:///tmp/data", "https://127.0.0.1", "https://user@example.org"] {
            #expect(source.source(statusPage: url, lineID: "A") == nil)
        }
        #expect(source.parse(Data(count: 1_500_001), lineID: "A") == nil)
    }

    @Test func regionalStatusStaysInsideItsRow() throws {
        let source = try rule(#"{"format":"html","start":"<tr><td><a href=\"/diainfo/{line}/0\">","end":"</tr>","fieldStart":"</a></td><td>","fieldEnd":"</td>","lineKeys":{"A":"138","B":"137"},"statuses":{"列車遅延":"delayed"}}"#)
        let data = Data(#"<tr><td><a href="/diainfo/138/0">A</a></td><td><span></span><span>列車遅延</span></td></tr><tr><td><a href="/diainfo/137/0">B</a></td><td>平常運転</td><td>運転見合わせ</td></tr>"#.utf8)
        #expect(source.parse(data, lineID: "A") == .delayed)
        #expect(source.parse(data, lineID: "B") == .normal)
        #expect(source.parse(data, lineID: "C") == nil)
    }

    @Test func mitakeUsesTodaysCableCarOnly() throws {
        let source = try rule(#"{"format":"html","start":"<dd>","end":"</dd>","fieldStart":"（Cable Car）","fieldEnd":"</div>","datedEntry":true,"statuses":{"〇":"normal","✕":"suspended"}}"#)
        let data = Data("<dd>12月18日<div>（Cable Car） 〇</div><div>（Lift） ✕</div></dd><dd>12月17日<div>（Cable Car） ✕</div></dd>".utf8)
        let start = try #require(ISO8601DateFormatter().date(from: "2026-12-17T15:00:00Z"))
        #expect(source.parse(data, lineID: "A", at: start) == .normal)
        #expect(source.parse(data, lineID: "A", at: start.addingTimeInterval(-1)) == nil)
        #expect(source.parse(data, lineID: "A", at: start.addingTimeInterval(86400)) == nil)
    }

    @Test func scheduledClosureExpiresAtLocalMidnight() throws {
        let source = try rule(#"{"format":"schedule","closures":{"ropeway":[{"from":"2026-12-14T00:00:00+09:00","until":"2026-12-19T00:00:00+09:00"}]}}"#)
        let end = try #require(ISO8601DateFormatter().date(from: "2026-12-18T15:00:00Z"))
        #expect(source.scheduledEnd(for: "ropeway", at: end.addingTimeInterval(-1)) == end)
        #expect(source.scheduledEnd(for: "ropeway", at: end) == nil)
        #expect(source.scheduledEnd(for: "cable", at: end.addingTimeInterval(-1)) == nil)
    }
}
