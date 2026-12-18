import Foundation

/// A dated ODPT TrainInformation record. A newer normal report supersedes
/// an earlier disruption on the same line, even before its expiry time.
public struct MetroServiceReport: Decodable, Sendable {
    public let railway: String
    let operatorID: String
    public let issued: Date
    public let expires: Date
    let status: LocalizedText?
    let message: LocalizedText?
    public let lineName: LocalizedText?
    public let section: LocalizedText?
    public let direction: LocalizedText?
    public let cause: LocalizedText?

    enum CodingKeys: String, CodingKey {
        case railway = "odpt:railway"
        case operatorID = "odpt:operator"
        case issued = "dc:date"
        case expires = "dct:valid"
        case status = "odpt:trainInformationStatus"
        case message = "odpt:trainInformationText"
        // Optional bilingual details supplied by the status relay.
        case lineName, section, direction, cause
    }

    public var lineID: String { String(railway.dropFirst("odpt.".count)) }

    public var disruption: LocalizedText? {
        let text = message?.ja ?? ""
        if text.contains("平常どおり") || text.contains("平常通り")
            || message?.en.lowercased() == "normal service" { return nil }
        if let status, !status.ja.isEmpty || !status.en.isEmpty {
            if ["平常運転", "通常運転", "平常"].contains(status.ja)
                || status.en.lowercased() == "normal service" { return nil }
            return status
        }
        // Only explicit present-tense notices. A resumption or a forecast
        // may mention a previous suspension in the same sentence.
        if text.hasSuffix("運転を見合わせています。") {
            return LocalizedText(ja: "運転見合わせ", en: "No operation")
        }
        if text.hasSuffix("遅れが出ています。") || text.hasSuffix("遅延しています。") {
            return LocalizedText(ja: "遅延", en: "Delay")
        }
        return nil
    }

    public enum Network: Sendable { case tokyoMetro, rinkai }

    public static func decode(_ data: Data, network: Network = .tokyoMetro) throws -> [Self] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let records = try decoder.decode([Self].self, from: data)
        return records.filter { report in
            switch (network, report.operatorID) {
            case (.tokyoMetro, "odpt.Operator:TokyoMetro"):
                return report.railway.hasPrefix("odpt.Railway:TokyoMetro.")
            case (.rinkai, "odpt.Operator:JR-East"):
                return report.railway.hasPrefix("odpt.Railway:JR-East.")
            case (.rinkai, "odpt.Operator:TWR"):
                return report.railway == "odpt.Railway:TWR.Rinkai"
            default:
                return false
            }
        }
    }

    /// One network page on the four-row JR East information screen.
    public struct JREastNotice {
        public let line: LocalizedText
        public let direction: LocalizedText?
        public let status: LocalizedText
        public let cause: LocalizedText?

        public func values(english: Bool) -> [String] {
            [line, direction, status, cause].map { field in
                guard let field else { return "—" }
                let preferred = english ? field.en : field.ja
                if !preferred.isEmpty { return preferred }
                let other = english ? field.ja : field.en
                return other.isEmpty ? "—" : other
            }
        }
    }

    /// The Rinkai relay also carries TWR reports. Only JR East records
    /// belong on this board. Never infer a direction or cause from prose.
    public static func jrEastNotices(_ records: [Self], at date: Date) -> [JREastNotice] {
        active(records, at: date).compactMap { report in
            guard report.operatorID == "odpt.Operator:JR-East",
                  report.railway.hasPrefix("odpt.Railway:JR-East."),
                  let status = report.disruption else { return nil }
            let line: LocalizedText
            if let supplied = report.lineName, !supplied.ja.isEmpty || !supplied.en.isEmpty {
                line = supplied
            } else if let catalog = StaticTrainData.line(withId: report.lineID, on: date) {
                line = catalog.name
            } else {
                return nil
            }
            return JREastNotice(line: line, direction: report.direction, status: status, cause: report.cause)
        }
    }

    public struct TickerHeading {
        fileprivate let languages: [String]

        /// One Latin cell separates the status from the next line name.
        public var text: String { "【" + languages.joined(separator: " ") + "】" }
        public var compactPages: [String] { languages.map { "【" + $0 + "】" } }
    }

    /// Keep each language paired with its own line name. A Japanese
    /// notice can still run when the source has no English translation.
    public func tickerHeading(fallback: LocalizedText?) -> TickerHeading? {
        guard let status = disruption else { return nil }
        let name = lineName ?? fallback
        guard let name else { return nil }
        let ja = name.ja.isEmpty || status.ja.isEmpty ? "" : name.ja + " " + status.ja
        let en = name.en.isEmpty || status.en.isEmpty ? "" : name.en + " " + status.en
        let languages = [ja, en].filter { !$0.isEmpty }
        return languages.isEmpty ? nil : TickerHeading(languages: languages)
    }

    public func tickerHeadline(fallback: LocalizedText?) -> String? {
        tickerHeading(fallback: fallback)?.text
    }

    /// Only include supplied prose. Some feeds repeat the short status
    /// in the message field or include line breaks for a taller display.
    public var tickerDetails: [String] {
        guard let status = disruption, let message else { return [] }
        var details: [String] = []
        for value in [message.ja, message.en] {
            let text = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !text.isEmpty, text != status.ja, text != status.en, !details.contains(text) {
                details.append(text)
            }
        }
        return details
    }

    public static func active(_ records: [Self], at date: Date) -> [Self] {
        var latest: [String: Self] = [:]
        for record in records where record.issued <= date {
            if let prior = latest[record.railway], prior.issued > record.issued { continue }
            latest[record.railway] = record
        }
        return latest.values.filter { date < $0.expires && $0.disruption != nil }
            .sorted { $0.issued == $1.issued ? $0.railway < $1.railway : $0.issued > $1.issued }
    }
}
