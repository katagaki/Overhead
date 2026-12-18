import Foundation

/// Operator-configured, literal extraction only. No downloaded scripts or regular expressions.
public struct OperatorServiceRule: Decodable, Sendable, Hashable {
    public let format: String
    public let url: String?
    public let interval: Int?
    let operatorWide: Bool?
    public let reportingOperator: String?
    let encoding: String?
    let start: String?
    let end: String?
    let path: [String]?
    let fallbackPath: [String]?
    let matchPath: [String]?
    let records: String?
    let lineKeys: [String: String]?
    let fieldStart: String?
    let fieldEnd: String?
    let lineURLs: [String: String]?
    public let sourceName: String?
    let datedEntry: Bool?
    let closures: [String: [Window]]?

    struct Window: Decodable, Sendable, Hashable {
        let from: String
        let until: String
    }

    func scheduledEnd(for lineID: String, at now: Date) -> Date? {
        guard let windows = closures?[lineID] else { return nil }
        let parser = ISO8601DateFormatter()
        for window in windows {
            if let start = parser.date(from: window.from), let end = parser.date(from: window.until),
               start <= now, now < end { return end }
        }
        return nil
    }

    let statuses: [String: String]?

    public enum Status: String, Sendable {
        case normal, delayed, suspended, partial, disrupted

        public var label: LocalizedText {
            switch self {
            case .normal: LocalizedText(ja: "平常運転", en: "Normal service")
            case .delayed: LocalizedText(ja: "遅延", en: "Delays")
            case .suspended: LocalizedText(ja: "運転見合わせ", en: "Service suspended")
            case .partial: LocalizedText(ja: "一部運休", en: "Partial cancellations")
            case .disrupted: LocalizedText(ja: "ダイヤ乱れ", en: "Service disruption")
            }
        }
    }

    public func source(statusPage: String, lineID: String) -> URL? {
        guard lineKeys == nil || lineKeys?[lineID] != nil,
              (fieldStart == nil) == (fieldEnd == nil),
              (records == nil) == (matchPath == nil),
              ["html", "xml", "json", "text", "schedule"].contains(format),
              let address = URL(string: lineURLs?[lineID] ?? url ?? statusPage), address.scheme == "https",
              let host = address.host, host.contains("."), address.user == nil, address.password == nil,
              address.port == nil, !host.hasSuffix(".local"), !host.contains(":"),
              host.last?.isLetter == true else { return nil }
        return address
    }

    /// A missing or unrecognised field must never clear an incident as "normal".
    public func parse(_ data: Data, lineID: String, at now: Date = Date()) -> Status? {
        guard data.count <= 1_500_000 else { return nil }
        let key = lineKeys?[lineID]
        if lineKeys != nil && key == nil { return nil }
        let text: String
        switch format {
        case "json":
            guard let path, var node = try? JSONSerialization.jsonObject(with: data) else { return nil }
            func read(_ root: Any, _ fields: [String]) -> String? {
                var item = root
                for component in fields {
                    let field = component.replacingOccurrences(of: "{line}", with: key ?? "")
                    if let array = item as? [Any], let index = Int(field), array.indices.contains(index) {
                        item = array[index]
                    } else if let value = (item as? [String: Any])?[field] {
                        item = value
                    } else { return nil }
                }
                return item as? String
            }
            if let records, let matchPath, let key {
                guard let entries = (node as? [String: Any])?[records] as? [Any],
                      let match = entries.first(where: { read($0, matchPath) == key }) else { return nil }
                node = match
            }
            guard let value = read(node, path) ?? fallbackPath.flatMap({ read(node, $0) }) else { return nil }
            text = value
        case "html", "xml", "text":
            guard let start, let end, !start.isEmpty, !end.isEmpty else { return nil }
            var page: String
            if encoding == "euc-jp" {
                // Legacy pages can mix encodings in unrelated footer assets.
                // Decode only the rule's delimited EUC-JP field.
                guard let left = start.data(using: .ascii), let right = end.data(using: .ascii),
                      let a = data.range(of: left)?.upperBound,
                      let b = data.range(of: right, in: a..<data.endIndex)?.lowerBound,
                      let value = String(data: data[a..<b], encoding: .japaneseEUC) else { return nil }
                page = start + value + end
            } else {
                page = String(decoding: data, as: UTF8.self)
            }
            if format != "text" {
                page = page.replacingOccurrences(of: #"(?is)<!--.*?-->|<(script|style|template|noscript)\b[^>]*>.*?</\1\s*>"#,
                                                 with: "", options: .regularExpression)
            }
            let marker = start.replacingOccurrences(of: "{line}", with: key ?? "")
            guard let begin = page.range(of: marker)?.upperBound,
                  let finish = page[begin...].range(of: end)?.lowerBound,
                  page[begin..<finish].utf8.count <= 16000 else { return nil }
            var raw = String(page[begin..<finish])
            if datedEntry == true {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
                let today = "\(calendar.component(.month, from: now))月\(calendar.component(.day, from: now))日"
                let entry = raw.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
                guard entry.filter({ !$0.isWhitespace }).hasPrefix(today) else { return nil }
            }
            if let fieldStart, let fieldEnd {
                guard let a = raw.range(of: fieldStart)?.upperBound,
                      let b = raw[a...].range(of: fieldEnd)?.lowerBound else { return nil }
                raw = String(raw[a..<b])
            }
            text = raw.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        default: return nil
        }
        let field = text.filter { !$0.isWhitespace && $0 != "\u{feff}" }
        guard !field.isEmpty, field.count <= 2000 else { return nil }
        if let mapped = statuses?[field] { return Status(rawValue: mapped) }
        let uncertain = ["見込", "平常に戻", "運転を再開", "遅れは解消", "場合", "予定", "恐れ", "おそれ"]
        if uncertain.contains(where: field.contains) { return nil }
        if field.contains("運転時刻を変更しております") { return .disrupted }
        let suspensions = ["運転を見合わせています", "運転を見合わせております", "運転見合わせ中", "運行を見合わせています"]
        if field == "運転見合わせ" || field.hasPrefix("【運転見合わせ】") || suspensions.contains(where: field.contains) {
            return .suspended
        }
        if field.hasPrefix("全線運休") || field == "運休" { return .suspended }
        if field.hasPrefix("一部区間運休") || field == "一部運休" || field.contains("一部運休しています") { return .partial }
        let delays = ["遅れが出ています", "遅れがでています", "遅延しています", "遅れが生じています",
                      "遅れが発生しています", "遅れが出ております"]
        if field == "遅れ" || field == "遅延" || field.hasPrefix("【遅延】") || delays.contains(where: field.contains) {
            return .delayed
        }
        if ["ダイヤ乱れ", "障害", "運転変更"].contains(field) { return .disrupted }
        if field.range(of: #"^(?:[○◯]|[0-9０-９]{1,2}月[0-9０-９]{1,2}日(?:（.）[０-９]+：[０-９]+)?)?(?:現在[、は]?)?(?:[^。]{1,22}線[は、]*(?:[^。]{1,20}駅間で、)?)?(?:平常|通常|時刻表)(?:通り|どおり)?(?:列車を)?(?:運行|運転)?(?:中(?:です)?|して(?:い|おり)ます|いたしております)?。?(?:（[0-9月日:]+更新）)?$"#, options: .regularExpression) != nil { return .normal }
        return nil
    }
}
