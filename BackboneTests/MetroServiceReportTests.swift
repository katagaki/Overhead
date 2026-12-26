import Foundation
import Testing
@testable import Backbone

@Suite("Ginza service information")
struct MetroServiceReportTests {
    private let now = Fixtures.jst(2026, 12, 16, 9, 30)

    private func record(line: String = "Ginza", issued: Int = -30, expires: Int = 60,
                        message: String = "全線で遅れが出ています。") -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        return [
            "odpt:railway": "odpt.Railway:TokyoMetro." + line,
            "odpt:operator": "odpt.Operator:TokyoMetro",
            "dc:date": formatter.string(from: now.addingTimeInterval(Double(issued))),
            "dct:valid": formatter.string(from: now.addingTimeInterval(Double(expires))),
            "odpt:trainInformationText": ["ja": message]
        ]
    }

    private func active(_ entries: [[String: Any]]) throws -> [MetroServiceReport] {
        let reports = try MetroServiceReport.decode(JSONSerialization.data(withJSONObject: entries))
        return MetroServiceReport.active(reports, at: now)
    }

    @Test func reportLifetimeAndOperator() throws {
        var other = record(line: "Chiyoda")
        other["odpt:operator"] = "odpt.Operator:Other"
        let records = try active([other, record(issued: 1), record(expires: 0), record(line: "Hibiya")])
        #expect(records.map(\.lineID) == ["Railway:TokyoMetro.Hibiya"])
        #expect(records.first?.disruption?.en == "Delay")
        #expect(records.first?.cause == nil)
    }

    @Test func newerUpdatesReplaceOldOnesRegardlessOfOrder() throws {
        let normal = record(issued: -10, message: "現在、平常どおり運転しています。")
        #expect(try active([normal, record()]).isEmpty)
        #expect(try active([record(), normal]).isEmpty)
        #expect(try active([record(), record(issued: -5, expires: -1)]).isEmpty)
    }

    @Test func noIncidentFromForecastOrResumption() throws {
        #expect(try active([record(message: "運転を見合わせていましたが、運転を再開しました。")]).isEmpty)
        #expect(try active([record(message: "運転を見合わせる場合があります。")]).isEmpty)
        #expect(try active([record(message: "一部区間で運転を見合わせています。")]).first?.disruption?.en == "No operation")
    }

    @Test func structuredFieldsReachTheBoard() throws {
        var notice = record(line: "Tozai", message: "")
        notice["odpt:trainInformationStatus"] = ["ja": "運転見合わせ", "en": "No operation"]
        notice["cause"] = ["ja": "人身事故", "en": "Accident"]
        notice["section"] = ["ja": "全線", "en": "All"]
        let result = try active([notice, record(issued: -5)])
        #expect(result.map(\.lineID) == ["Railway:TokyoMetro.Ginza", "Railway:TokyoMetro.Tozai"])
        #expect(result.last?.cause?.en == "Accident")
        #expect(result.last?.section?.ja == "全線")
        #expect(result.last?.direction == nil)
    }

    @Test func jrEastBoardFiltersTheSharedFeedAndKeepsEachIncidentTogether() throws {
        var first = record()
        first["odpt:operator"] = "odpt.Operator:JR-East"
        first["odpt:railway"] = "odpt.Railway:JR-East.ChuoSobuLocal"
        first["lineName"] = ["ja": "中央・総武線各駅停車", "en": "Chuo-Sobu Line (Local)"]
        first["direction"] = ["ja": "千葉方面", "en": "For Chiba"]
        first["cause"] = ["ja": "架線に支障物", "en": "Obstacle on overhead cables"]
        var second = record(issued: -10)
        second["odpt:operator"] = "odpt.Operator:JR-East"
        second["odpt:railway"] = "odpt.Railway:JR-East.SobuRapid"
        second["lineName"] = ["ja": "総武快速線"]
        var twr = first
        twr["odpt:operator"] = "odpt.Operator:TWR"
        twr["odpt:railway"] = "odpt.Railway:TWR.Rinkai"
        let data = try JSONSerialization.data(withJSONObject: [first, twr, second])
        let reports = try MetroServiceReport.decode(data, network: .rinkai)
        #expect(reports.count == 3)
        let pages = MetroServiceReport.jrEastNotices(reports, at: now)
        #expect(pages.count == 2)
        #expect(pages.first?.values(english: true) == ["総武快速線", "—", "Delay", "—"])
        #expect(pages.last?.values(english: false) == ["中央・総武線各駅停車", "千葉方面", "遅延", "架線に支障物"])
        #expect(pages.last?.values(english: true) == ["Chuo-Sobu Line (Local)", "For Chiba", "Delay",
                                                      "Obstacle on overhead cables"])
        #expect(MetroServiceReport.jrEastNotices(reports, at: now.addingTimeInterval(60)).isEmpty)
    }

    @Test func rinkaiHeadlinesAreScopedAndExpire() throws {
        var jr = record()
        jr["odpt:operator"] = "odpt.Operator:JR-East"
        jr["odpt:railway"] = "odpt.Railway:JR-East.TohokuShinkansen"
        jr["lineName"] = ["ja": "東北新幹線", "en": "Tohoku Shinkansen"]
        var twr = record()
        twr["odpt:operator"] = "odpt.Operator:TWR"
        twr["odpt:railway"] = "odpt.Railway:TWR.Rinkai"
        var mismatch = jr
        mismatch["odpt:operator"] = "odpt.Operator:TWR"
        let data = try JSONSerialization.data(withJSONObject: [jr, twr, record(), mismatch])
        let records = try MetroServiceReport.decode(data, network: .rinkai)
        #expect(records.count == 2)
        #expect(try MetroServiceReport.decode(data).count == 1)
        let active = MetroServiceReport.active(records, at: now)
        #expect(active.count == 2)
        #expect(active.first?.tickerHeading(fallback: nil)?.text == "【東北新幹線 遅延 Tohoku Shinkansen Delay】")
        #expect(active.last?.tickerHeading(fallback: nil)?.text == nil)
        #expect(active.last?.tickerHeading(fallback: LocalizedText(ja: "りんかい線"))?.text == "【りんかい線 遅延】")
        #expect(MetroServiceReport.active(records, at: now.addingTimeInterval(60)).isEmpty)
    }

    @Test func rinkaiTickerKeepsEachLanguageOnOneCompactPage() throws {
        var alert = record()
        alert["odpt:operator"] = "odpt.Operator:JR-East"
        alert["odpt:railway"] = "odpt.Railway:JR-East.Takasaki"
        alert["lineName"] = ["ja": "高崎線", "en": "Takasaki Line"]
        let data = try JSONSerialization.data(withJSONObject: [alert])
        let records = try MetroServiceReport.decode(data, network: .rinkai)
        let heading = try #require(records.first?.tickerHeading(fallback: nil))
        #expect(heading.text == "【高崎線 遅延 Takasaki Line Delay】")
        #expect(heading.compactPages == ["【高崎線 遅延】", "【Takasaki Line Delay】"])
    }

    @Test func tickerPreservesSuppliedDetailsOnly() throws {
        var alert = record()
        alert["odpt:operator"] = "odpt.Operator:JR-East"
        alert["odpt:railway"] = "odpt.Railway:JR-East.TohokuShinkansen"
        var repeated = alert
        repeated["odpt:trainInformationStatus"] = ["ja":"遅延", "en":"Delay"]
        repeated["odpt:trainInformationText"] = ["ja":"遅延", "en":"Delay"]
        alert["odpt:trainInformationStatus"] = ["ja":"遅延", "en":"Delay"]
        alert["odpt:trainInformationText"] = ["ja":"　東北新幹線は遅延しています。\n", "en":"Some\ntrains are delayed."]
        let data = try JSONSerialization.data(withJSONObject: [alert, repeated])
        let records = try MetroServiceReport.decode(data, network: .rinkai)
        #expect(records.first?.tickerDetails == ["東北新幹線は遅延しています。", "Some trains are delayed."])
        #expect(records.last?.tickerDetails.isEmpty == true)
    }
}
