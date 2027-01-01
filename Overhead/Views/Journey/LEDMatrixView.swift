import SwiftUI
import UIKit
import Backbone

// MARK: - LED Matrix View

/// Simulation of the 3-color LED dot-matrix above the doors of older stock:
/// two stacked lines, green text with amber station names and service notices.
struct LEDMatrixView: View {
    let journey: Journey
    let state: TrainPositionState
    @AppStorage(LCDLanguageRotation.storageKey) private var languagesRaw = ""

    @MainActor private static var pageCache: [String: LEDPanelPages] = [:]

    var body: some View {
        let languages = LCDLanguageRotation.tickerLanguages(raw: languagesRaw)
        let pages = currentPages
        let top = pages.top.filter { languages.contains($0.language) }
        let bottom = pages.bottom.filter { languages.contains($0.language) }
        LEDPanel(pages: LEDPanelPages(top: top, bottom: bottom), departure: originDeparture)
    }

    @MainActor private static var walkCache: [[WalkStripMessage]: LEDPanelPages] = [:]

    static func walk(_ messages: [WalkStripMessage], clock: LCDTimelineContext) -> some View {
        if let pages = walkCache[messages] { return LEDPanel(pages: pages, departure: nil, clock: clock) }
        let top = messages.map { LEDPage(raster: LEDRaster(walk: $0), language: $0.language) }
        var bottom: [LEDPage] = []
        for message in messages {
            func append(_ text: String, _ color: LEDColor) {
                guard !text.isEmpty else { return }
                let segments = [LEDPage.Segment(text: text, color: color)]
                var page = LEDPage(language: message.language, segments: segments, scrolls: false)
                if page.raster.width > LEDPanel.gridColumns {
                    page = LEDPage(language: message.language, segments: segments, scrolls: true)
                }
                bottom.append(page)
            }
            if let code = message.stationCode, code.count <= 5 {
                let station = LEDPage(language: message.language, segments: [
                    .init(text: code + " ", color: .green),
                    .init(text: message.destination, color: .orange)
                ], scrolls: false)
                if station.raster.width <= LEDPanel.gridColumns {
                    bottom.append(station)
                } else {
                    append(message.destination, .orange)
                }
            } else {
                append(message.destination, .orange)
            }
            append(message.minutes, .green)
            if let time = message.time { append(time, message.late ? .red : .orange) }
            if let countdown = message.countdown {
                let text = message.language == .ja ? countdown.replacingOccurrences(of: "発車まで", with: "あと") : countdown
                append(text, message.late ? .red : .green)
            }
            if let instruction = message.instruction { append(instruction, .green) }
        }
        let pages = LEDPanelPages(top: top, bottom: bottom)
        if walkCache.count >= 16 { walkCache.removeAll(keepingCapacity: true) }
        walkCache[messages] = pages
        return LEDPanel(pages: pages, departure: nil, clock: clock)
    }

    // Start both rows together as the train leaves its origin. Match the
    // timetable engine's first timestamp, including any reported delay.
    private var originDeparture: Date? {
        guard state.isTimetableMode, state.segmentFrom == 0, state.segmentProgress > 0,
              state.currentStationIndex == nil, state.status != .suspended,
              journey.hasSchedule, journey.service.originatesAtStart,
              let first = journey.service.timetable.first, first.stationId == journey.boardingStationId,
              let seconds = first.arrivalSeconds() ?? first.departureSeconds() else { return nil }
        return journey.serviceDay.date(atRailSeconds: seconds + state.delayMinutes * 60)
    }

    // MARK: - Messages

    private var pageKey: String {
        // A changed through destination or edited custom stop can keep the same ID.
        let change = journey.lcdNextChange(state)
        return [change?.name, change?.nameEn, headlineStation?.id, headlineStation?.stationCode, headlineStation?.nameEn, headlineStation?.name, journey.destinationNameEn, journey.destinationNameJa,
         journey.lcdTypeNameJa, journey.line.name, journey.line.nameEn, journey.line.operatorId,
         String(state.currentStationIndex != nil), state.status.rawValue, String(state.delayMinutes)].compactMap { $0 }.joined(separator: "\u{1F}")
    }

    private var currentPages: LEDPanelPages {
        let key = pageKey
        if let cached = Self.pageCache[key] { return cached }
        let built = buildPages()
        if Self.pageCache.count >= 64 { Self.pageCache.removeAll(keepingCapacity: true) }
        Self.pageCache[key] = built
        return built
    }

    private func buildPages() -> LEDPanelPages {
        let dwelling = state.currentStationIndex != nil
        guard let station = headlineStation else { return LEDPanelPages(top: [], bottom: []) }
        let type = journey.lcdTypeNameJa
        let lineJa = journey.lcdStrippedLineName

        var top: [LEDPage] = []
        top.append(japaneseHeadline(station.name, dwelling: dwelling))
        if let panels = LEDRaster.numberedStation(station, dwelling: dwelling) {
            top.append(contentsOf: panels.map { LEDPage(raster: $0, language: .en) })
        } else {
            top.append(LEDPage(language: .en, segments: dwelling
                ? [.init(text: TrainLCDLanguage.en.name(station), color: .orange)]
                : [.init(text: "Next ", color: .green),
                   .init(text: TrainLCDLanguage.en.name(station), color: .orange)],
                scrolls: false))
        }
        // The E233-3000 cycles through kanji, English and katakana.
        // Keep the reading on the Japanese channel when filtering languages.
        if let reading = Self.katakana(for: station) {
            if reading.count > (dwelling ? 6 : 4), let split = Self.kanaBreaks[reading] {
                // Preserve the continuous scroll. Static windows break before
                // the place name in ヒガシ / ワシノミヤ, for example.
                var segments: [LEDPage.Segment] = []
                if !dwelling { segments.append(.init(text: "次は", color: .green)) }
                segments.append(.init(text: String(reading.prefix(split)), color: .orange))
                segments.append(.init(text: String(reading.dropFirst(split)), color: .orange))
                top.append(LEDPage(language: .ja, segments: segments, scrolls: true, breakBetweenSegments: true))
            } else {
                top.append(japaneseHeadline(reading, dwelling: dwelling))
            }
        }
        for index in top.indices where top[index].raster.width > LEDPanel.gridColumns {
            top[index].scrolls = true
        }

        var bottom: [LEDPage] = []
        if !dwelling, let change = journey.lcdNextChange(state) {
            bottom.append(LEDPage(language: .ja, segments: [
                .init(text: change.name, color: .orange),
                .init(text: "で", color: .green),
                .init(text: "お乗り換え", color: .green, startsPage: true),
                .init(text: "です。", color: .green, startsPage: true),
            ], scrolls: true))
            bottom.append(LEDPage(language: .en, segments: [
                .init(text: "Change trains at ", color: .green),
                .init(text: TrainLCDLanguage.en.name(change), color: .orange),
                .init(text: ".", color: .green),
            ], scrolls: true))
        } else if !dwelling {
            bottom.append(LEDPage(language: .ja, segments: [
                .init(text: "この電車は、\(lineJa) ", color: .green),
                .init(text: "\(type) \(journey.destinationNameJa)ゆき", color: .orange),
                .init(text: "です。", color: .green),
            ], scrolls: true))
            let isMetro = journey.line.operatorId == "Operator:TokyoMetro"
            bottom.append(LEDPage(language: .en, segments: [
                .init(text: isMetro ? "This is a " : "This is the ", color: .green),
                .init(text: serviceNameEn, color: .orange),
                .init(text: " train bound for ", color: .green),
                .init(text: journey.destinationNameEn, color: .orange),
                .init(text: ".", color: .green),
            ], scrolls: true))
        }
        // A journey delay describes this train only, never the whole line.
        if state.lcdServiceStatus != nil {
            let suspended = state.status == .suspended
            // Keep phrases intact when the 96-dot panel steps through a
            // notice under Reduce Motion. Scrolling uses the joined text.
            let ja = suspended
                ? ["この電車は、", "運転を", "見合わせて", "おります。"]
                : ["この電車は、", "約\(state.delayMinutes)分", "遅れて", "運転して", "おります。"]
            let unit = state.delayMinutes == 1 ? "minute" : "minutes"
            let en = suspended
                ? ["Service ", "on this ", "train is ", "suspended."]
                : ["This train ", "is running ", "about ", "\(state.delayMinutes) \(unit) ", "late."]
            let notices = [
                LEDPage(language: .ja, notice: ja),
                LEDPage(language: .en, notice: en),
            ]
            // Suppress normal running announcements during a suspension.
            bottom = suspended ? notices : notices + bottom
        }
        return LEDPanelPages(top: top, bottom: bottom)
    }

    private func japaneseHeadline(_ text: String, dwelling: Bool) -> LEDPage {
        // The photographed panel reserves the first two cells for 次は.
        // Center the name in the remaining four. At a stop, use all six.
        let count = text.count
        let gap = count == 2 ? "　" : dwelling && count == 3 ? " " : ""
        let name = text.map(String.init).joined(separator: gap)
        let margin = String(repeating: " ", count: max(0, 4 - name.count))
        return LEDPage(language: .ja, segments: dwelling ? [.init(text: name, color: .orange)] : [
            .init(text: "次は", color: .green),
            .init(text: margin + name + margin, color: .orange),
        ], scrolls: false)
    }

    private static func katakana(for station: Station) -> String? {
        let route = station.id.split(separator: ".").dropLast().joined(separator: ".")
        switch route {
        case "Station:JR-East.Tokaido", "Station:JR-East.Takasaki",
             "Station:JR-East.Utsunomiya", "Station:JR-East.ShonanShinjuku":
            return commuterReadings[station.name]
                ?? LCDStationReadings.reading(for: station)?.applyingTransform(.hiraganaToKatakana, reverse: false)
        default: return nil
        }
    }

    private static let kanaBreaks = [
        "サイタマシントシン": 4, "キタアゲオ": 2, "キタコウノス": 2, "ヒガシオオミヤ": 3,
        "シンシラオカ": 2, "ヒガシワシノミヤ": 3, "キタカマクラ": 2, "ヒガシトツカ": 3,
        "シンカワサキ": 2, "ムサシコスギ": 3, "ニシオオイ": 2, "イケブクロ": 2
    ]

    // Additional JR East readings from the route timetables (43, 49, 66, 67, 82).
    // https://timetables.jreast.co.jp/cgi-bin/st_search.cgi?rosen=49
    private static let commuterReadings = [
        "戸塚": "トツカ", "藤沢": "フジサワ", "辻堂": "ツジドウ",
        "茅ケ崎": "チガサキ", "平塚": "ヒラツカ", "大磯": "オオイソ",
        "二宮": "ニノミヤ", "国府津": "コウヅ", "鴨宮": "カモノミヤ",
        "小田原": "オダワラ", "早川": "ハヤカワ", "根府川": "ネブカワ",
        "真鶴": "マナヅル", "湯河原": "ユガワラ", "熱海": "アタミ",
        "尾久": "オク", "宮原": "ミヤハラ", "上尾": "アゲオ",
        "北上尾": "キタアゲオ", "桶川": "オケガワ", "北本": "キタモト",
        "鴻巣": "コウノス", "北鴻巣": "キタコウノス", "吹上": "フキアゲ",
        "行田": "ギョウダ", "熊谷": "クマガヤ", "籠原": "カゴハラ",
        "深谷": "フカヤ", "岡部": "オカベ", "本庄": "ホンジョウ",
        "神保原": "ジンボハラ", "新町": "シンマチ", "倉賀野": "クラガノ",
        "高崎": "タカサキ", "土呂": "トロ", "東大宮": "ヒガシオオミヤ",
        "蓮田": "ハスダ", "白岡": "シラオカ", "新白岡": "シンシラオカ",
        "久喜": "クキ", "東鷲宮": "ヒガシワシノミヤ", "栗橋": "クリハシ",
        "古河": "コガ", "野木": "ノギ", "間々田": "ママダ",
        "小山": "オヤマ", "小金井": "コガネイ", "自治医大": "ジチイダイ",
        "石橋": "イシバシ", "雀宮": "スズメノミヤ", "宇都宮": "ウツノミヤ",
        "逗子": "ズシ", "鎌倉": "カマクラ", "北鎌倉": "キタカマクラ",
        "東戸塚": "ヒガシトツカ", "保土ケ谷": "ホドガヤ", "新川崎": "シンカワサキ",
        "武蔵小杉": "ムサシコスギ", "西大井": "ニシオオイ"
    ]

    private var headlineStation: Station? { journey.lcdHeadlineStation(state) }

    /// Announcement form: "Chuo Line Rapid Service", "Chuo-Sobu Line local",
    /// plain "Keihin-Tohoku Line" for locals.
    private var serviceNameEn: String {
        let component = journey.line.nameEn
            .components(separatedBy: " & ").first?
            .components(separatedBy: " – ").first ?? journey.line.nameEn
        var line = component
            .replacingOccurrences(of: #"\s*\(.*\)$"#, with: "", options: .regularExpression)
        let isLocalLine = line.hasSuffix(" Local Line")
        for qualifier in [" Rapid Line", " Local Line"] where line.hasSuffix(qualifier) {
            line = String(line.dropLast(qualifier.count)) + " Line"
        }
        let service: String
        switch journey.service.trainType {
        case .local: service = isLocalLine ? "local" : ""
        case .rapid: service = "Rapid Service"
        case .commuterRapid: service = "Commuter Rapid Service"
        case .specialRapid: service = "Special Rapid Service"
        case .sectionRapid: service = "Section Rapid Service"
        case .sectionSemiExpress: service = "Section Semi Express"
        case .commuterExpress: service = "Commuter Express"
        case .commuterSemiExpress: service = "Commuter Semi Express"
        case .rapidLimitedExpress: service = "Rapid Limited Express"
        case .semiLimitedExpress: service = "Semi-Limited Express"
        case .commuterLimitedExpress: service = "Commuter Limited Express"
        default: service = journey.service.trainType.displayNameEn
        }
        return service.isEmpty ? line : "\(line) \(service)"
    }
}

private struct LEDPanel: View {
    let pages: LEDPanelPages
    let departure: Date?
    var clock: LCDTimelineContext?

    private static let designWidth: CGFloat = 360
    fileprivate static let gridColumns = 96
    private static let lineRows = LEDRaster.rows
    private static let gridRows = lineRows * 2
    private static let dotPitch: CGFloat = 3.5
    private static let bezelX: CGFloat = (designWidth - CGFloat(gridColumns) * dotPitch) / 2
    private static let bezelY: CGFloat = 5
    private static let designHeight: CGFloat = CGFloat(gridRows) * dotPitch + bezelY * 2
    private static let staticPageSeconds: Double = 3.8
    private static let scrollDotsPerSecond: Double = 42

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            ZStack {
                // The unlit lenses remain visible across both rows, including
                // the empty lower row at a stop. Keep the backing uniform.
                Color(hex: "#241F21")
                offDots
                onDots(pages)
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8)
                    .padding(3)
            }
            .frame(width: Self.designWidth, height: Self.designHeight)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(Self.designWidth / Self.designHeight, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    private var offDots: some View {
        Canvas { ctx, _ in
            var grid = Path()
            for row in 0..<Self.gridRows {
                for col in 0..<Self.gridColumns {
                    grid.addEllipse(in: Self.dotRect(col: col, row: row))
                }
            }
            ctx.fill(grid, with: .color(Color(hex: "#53494B")))
        }
    }

    private func onDots(_ pages: LEDPanelPages) -> some View {
        // Scrolling advances 42 columns per second. A 30 Hz clock skips
        // columns, while stationary name pages only need occasional updates.
        let scrolling = pages.top.contains(where: \.scrolls) || pages.bottom.contains(where: \.scrolls)
        return StripTimeline(clock: clock, scrolling: scrolling, interval: scrolling ? 1.0 / 60.0 : 0.1) { context in
            Canvas { ctx, _ in
                let start = departure.flatMap { $0 <= context.date ? $0 : nil } ?? Date(timeIntervalSinceReferenceDate: 0)
                let elapsed = context.date.timeIntervalSince(start)
                let top: [LEDPage]
                if clock != nil, !pages.bottom.isEmpty {
                    let language = frame(at: elapsed, pages: pages.bottom, reduceMotion: context.reduceMotion).0.language
                    top = pages.top.filter { $0.language == language }
                } else {
                    top = pages.top
                }
                drawLine(ctx, pages: top, elapsed: elapsed, reduceMotion: context.reduceMotion, rowBase: 0)
                drawLine(ctx, pages: pages.bottom, elapsed: elapsed, reduceMotion: context.reduceMotion, rowBase: Self.lineRows)
            }
        }
    }

    private func drawLine(_ ctx: GraphicsContext, pages: [LEDPage], elapsed: TimeInterval, reduceMotion: Bool, rowBase: Int) {
        guard !pages.isEmpty else { return }
        let (page, columnOffset, shown) = frame(at: elapsed, pages: pages, reduceMotion: reduceMotion)
        for col in 0..<Self.gridColumns {
            let sourceColumn = col + columnOffset
            guard shown.contains(sourceColumn) else { continue }
            for row in 0..<Self.lineRows {
                let colorIndex = page.raster.dot(column: sourceColumn, row: row)
                guard colorIndex > 0, let led = LEDColor(rawValue: colorIndex - 1) else { continue }
                let rect = Self.dotRect(col: col, row: rowBase + row)
                // Outer LED bloom halo.
                ctx.fill(
                    Path(ellipseIn: rect.insetBy(dx: -Self.dotPitch * 0.30, dy: -Self.dotPitch * 0.30)),
                    with: .color(led.color.opacity(0.16))
                )
                // Saturated LED lens body.
                ctx.fill(
                    Path(ellipseIn: rect),
                    with: .color(led.color)
                )
                // Bright phosphor center core.
                ctx.fill(
                    Path(ellipseIn: rect.insetBy(dx: rect.width * 0.28, dy: rect.height * 0.28)),
                    with: .color(led.coreColor.opacity(0.6))
                )
            }
        }
    }

    private static func dotRect(col: Int, row: Int) -> CGRect {
        CGRect(
            x: bezelX + CGFloat(col) * dotPitch,
            y: bezelY + CGFloat(row) * dotPitch,
            width: dotPitch, height: dotPitch
        ).insetBy(dx: dotPitch * 0.14, dy: dotPitch * 0.14)
    }

    // MARK: - Page Cycle

    private func frame(at elapsed: TimeInterval, pages: [LEDPage], reduceMotion: Bool) -> (LEDPage, Int, Range<Int>) {
        let cycle = pages.reduce(0) { $0 + duration(of: $1, reduceMotion: reduceMotion) }
        var t = elapsed.truncatingRemainder(dividingBy: cycle)
        for page in pages {
            let d = duration(of: page, reduceMotion: reduceMotion)
            if t < d {
                let all = 0..<page.raster.width
                if page.scrolls && reduceMotion {
                    let windows = page.windows
                    let window = windows[min(Int(t / Self.staticPageSeconds), windows.count - 1)]
                    return (page, window.lowerBound - (Self.gridColumns - window.count) / 2, window)
                }
                if page.scrolls {
                    let travelled = Int(t * Self.scrollDotsPerSecond)
                    return (page, travelled - Self.gridColumns, all)
                }
                return (page, -(Self.gridColumns - page.raster.width) / 2, all)
            }
            t -= d
        }
        return (pages[0], 0, 0..<pages[0].raster.width)
    }

    private func duration(of page: LEDPage, reduceMotion: Bool) -> Double {
        guard page.scrolls else { return Self.staticPageSeconds }
        return reduceMotion
            ? Double(page.windows.count) * Self.staticPageSeconds
            : Double(page.raster.width + Self.gridColumns) / Self.scrollDotsPerSecond
    }
}

// MARK: - LED Page

private struct LEDPanelPages {
    let top: [LEDPage]
    let bottom: [LEDPage]
}

private struct LEDPage {
    struct Segment {
        let text: String
        let color: LEDColor
        var startsPage = false
    }

    let language: TrainLCDLanguage
    var scrolls: Bool
    let raster: LEDRaster
    let windows: [Range<Int>]

    init(raster: LEDRaster, language: TrainLCDLanguage) {
        self.language = language
        self.raster = raster
        scrolls = false
        windows = [0..<raster.width]
    }

    init(language: TrainLCDLanguage, notice: [String]) {
        self.init(language: language, segments: notice.map { Segment(text: $0, color: .orange) },
                  scrolls: true, breakBetweenSegments: true)
    }

    init(language: TrainLCDLanguage, segments: [Segment], scrolls: Bool, breakBetweenSegments: Bool = false) {
        self.language = language
        self.scrolls = scrolls
        // The E233 English crawl uses a different face from the station header.
        let crawl = language == .en && scrolls
            ? LEDRaster(englishCrawl: segments, notice: breakBetweenSegments) : nil
        let raster = crawl ?? LEDRaster(segments: segments, breakBetweenSegments: breakBetweenSegments)
        self.raster = raster
        // Page the station independently of the transfer instruction. The
        // same continuous bitmap still drives the ordinary scrolling strip.
        let cuts = [0] + raster.pageStarts + [raster.width]
        windows = zip(cuts, cuts.dropFirst()).flatMap { start, end in
            LCDRasterPaging.windows(width: end - start, visible: LEDPanel.gridColumns,
                                    breaks: Set(raster.breaks.map { $0 - start }),
                                    preferred: Set(raster.preferred.map { $0 - start })) { col in
                (0..<LEDRaster.rows).allSatisfy { raster.dot(column: start + col, row: $0) == 0 }
            }.map { (start + $0.lowerBound)..<(start + $0.upperBound) }
        }
    }
}

private enum LEDColor: UInt8 {
    case orange, green, red

    var color: Color {
        switch self {
        case .orange: return Color(hex: "#FF9600")
        case .green: return Color(hex: "#72CD30")
        case .red: return Color(hex: "#FF321E")
        }
    }

    var coreColor: Color {
        switch self {
        case .orange: return Color(hex: "#FFE399")
        case .green: return Color(hex: "#C8FFBE")
        case .red: return Color(hex: "#FFB3A8")
        }
    }

    var uiColor: UIColor {
        switch self {
        case .orange: return UIColor(red: 1, green: 0.62, blue: 0, alpha: 1)
        case .green: return UIColor(red: 0.38, green: 0.91, blue: 0.17, alpha: 1)
        case .red: return UIColor(red: 1, green: 0.23, blue: 0.14, alpha: 1)
        }
    }
}

// MARK: - LED Raster

/// Text rasterized to the dot grid, each pixel quantized to off/orange/green/red.
private struct LEDRaster {
    static let rows = 16

    let width: Int
    let breaks: Set<Int>
    let preferred: Set<Int>
    let pageStarts: [Int]
    /// Row-major; 0 = off, else LEDColor.rawValue + 1.
    private let dots: [UInt8]

    func dot(column: Int, row: Int) -> UInt8 {
        dots[row * width + column]
    }

    // Sixteen-dot cells from the Utsunomiya and Manazuru panels. Bit 15
    // is the left edge. The raised dots at the ends of horizontal strokes
    // in 宇, 宮 and 真 are part of the panel lettering.
    private static let panelGlyphs: [Character: [UInt16]] = [
        "次": [0x0100, 0x8100, 0x4100, 0x2204, 0x03fe, 0x1244, 0x1448, 0x2440,
              0x2040, 0x20a0, 0x80a0, 0x4110, 0x4110, 0x4208, 0x0c04, 0x3002],
        "は": [0, 0x0040, 0x4020, 0x2020, 0x243e, 0x23e0, 0x4020, 0x4020,
              0x4020, 0x4020, 0x4020, 0x53f0, 0x5428, 0x2224, 0x21e0, 0],
        "宇": [0x0100, 0x0100, 0xfffe, 0x8002, 0x8002, 0x0008, 0x3ff8, 0x0100,
              0x0100, 0x0102, 0xfffe, 0x0100, 0x0100, 0x0100, 0x0100, 0x0f00],
        "都": [0x1000, 0x107e, 0x7d42, 0x1142, 0x1244, 0x1444, 0xff48, 0x0844,
              0x1044, 0x3e42, 0x6242, 0xa242, 0x3e42, 0x225c, 0x2240, 0x3e40],
        "宮": [0x0100, 0x0100, 0xfffe, 0x8002, 0x8002, 0x1ff0, 0x1010, 0x1010,
              0x1ff0, 0x0200, 0x0408, 0x3ffc, 0x2008, 0x2008, 0x2008, 0x3ff8],
        "真": [0x0100, 0x0104, 0x7ffc, 0x0200, 0x1ff0, 0x1010, 0x1ff0, 0x1010,
              0x1ff0, 0x1010, 0x1ff0, 0x0000, 0xfffe, 0x0820, 0x3018, 0xc006],
        "鶴": [0x1010, 0x1020, 0xfefc, 0xa284, 0x24fc, 0x4884, 0x7efc, 0xc880,
              0x48fe, 0x7e80, 0x48fe, 0x4802, 0x7eaa, 0x48a2, 0x48a2, 0x7e9c],
        // Lower-row line name in the Manazuru photograph.
        "線": [0x2020, 0x2040, 0x49fc, 0x8904, 0x51fc, 0x2104, 0x4904, 0x89fc,
              0xf820, 0x23b2, 0xa8ac, 0xa928, 0xa924, 0xa224, 0xa422, 0x20e0],
    ]

    // E233-3000 numbered English panel at Shinagawa (U632).
    // Each six-column cell has five active columns, bit zero at the top.
    // The top and bottom bands each leave their first dot row unlit.
    private static let compact: [Character: [UInt8]] = [
        "A": [126,9,9,9,126], "B": [127,73,73,73,54], "C": [62,65,65,65,34],
        "D": [127,65,65,65,62], "E": [127,73,73,73,65], "F": [127,9,9,9,1],
        "G": [62,65,73,73,122], "H": [127,8,8,8,127], "I": [0,65,127,65,0],
        "J": [32,64,65,63,1], "K": [127,8,20,34,65], "L": [127,64,64,64,64],
        "M": [127,2,12,2,127], "N": [127,2,4,8,127], "O": [62,65,65,65,62],
        "P": [127,9,9,9,6], "Q": [62,65,81,33,94], "R": [127,9,25,41,70],
        "S": [70,73,73,73,49], "T": [1,1,127,1,1], "U": [63,64,64,64,63],
        "V": [31,32,64,32,31], "W": [63,64,56,64,63], "X": [99,20,8,20,99],
        "Y": [3,4,120,4,3], "Z": [97,81,73,69,67],
        "a": [32,84,84,84,120], "b": [127,72,68,68,56], "c": [56,68,68,68,32],
        "d": [56,68,68,72,127], "e": [56,84,84,84,24], "f": [8,126,9,1,2],
        "g": [76,82,82,82,62], "h": [127,4,4,4,120], "i": [0,68,125,64,0],
        "j": [32,64,68,61,0], "k": [127,16,40,68,0], "l": [0,65,127,64,0],
        "m": [124,4,120,4,120], "n": [124,4,4,4,120], "o": [56,68,68,68,56],
        "p": [124,20,20,20,8], "q": [8,20,20,20,124], "r": [124,8,4,4,8],
        "s": [72,84,84,84,32], "t": [4,62,68,68,32], "u": [60,64,64,64,124],
        "v": [28,32,64,32,28], "w": [60,64,48,64,60], "x": [68,40,16,40,68],
        "y": [12,80,80,80,60], "z": [68,100,84,76,68],
        "0": [62,65,65,65,62], "1": [0,66,127,64,0], "2": [66,97,81,73,70],
        "3": [33,65,69,71,57], "4": [24,20,18,127,16], "5": [39,69,69,69,57],
        "6": [60,74,73,73,48], "7": [1,113,9,5,3], "8": [54,73,73,73,54],
        "9": [6,73,73,41,30], "-": [8,8,8,8,8],
        "(": [0,28,34,65,0], ")": [0,65,34,28,0]
    ]

    static func numberedStation(_ station: Station, dwelling: Bool) -> [LEDRaster]? {
        let code = station.stationCode
        let prefix = String(code.prefix(2))
        let name = TrainLCDLanguage.en.name(station)
        guard station.id.hasPrefix("Station:JR-East."), ["JT", "JU", "JS"].contains(prefix),
              code.count == 4, code.suffix(2).allSatisfy({ $0.isASCII && $0.isNumber }),
              !name.isEmpty, name.allSatisfy({ compact[$0] != nil }) else { return nil }

        // Keep Next and the number fixed when a hyphenated name needs two pages.
        let capacity = dwelling ? 16 : 11
        var pieces = [name]
        if name.count > capacity, let hyphen = name.firstIndex(of: "-") {
            pieces = [String(name[...hyphen]), String(name[name.index(after: hyphen)...])]
        }
        guard pieces.joined() == name, pieces.allSatisfy({ !$0.isEmpty && $0.count <= capacity }) else { return nil }
        return pieces.map { LEDRaster(compactName: $0, number: "(\(prefix)-\(code.suffix(2)))", dwelling: dwelling) }
    }

    init(walk message: WalkStripMessage) {
        let columns = LEDPanel.gridColumns
        let meters = message.distance.replacingOccurrences(of: " ", with: "")
        let distance = LEDRaster(segments: [.init(text: meters, color: .orange)], breakBetweenSegments: false)
        let label = LEDRaster(segments: [.init(text: message.shortTurn, color: .green)], breakBetweenSegments: false)
        let room = columns - 20 - (message.late ? 6 : 0)
        let labelWidth = min(label.width, room - min(distance.width, 40) - 3)
        let distanceWidth = min(distance.width, room - labelWidth - 3)
        let start = (room - distanceWidth - 3 - labelWidth) / 2
        var pixels = [UInt8](repeating: 0, count: columns * Self.rows)
        for row in 0..<Self.rows {
            for col in 0..<16 where message.arrow[row] & (0x8000 >> col) != 0 {
                pixels[row * columns + start + col] = (message.late ? LEDColor.red : .orange).rawValue + 1
            }
            func paste(_ raster: LEDRaster, at x: Int, span: Int) {
                for col in 0..<span {
                    pixels[row * columns + x + col] = raster.dot(column: col * raster.width / span, row: row)
                }
            }
            paste(distance, at: start + 20, span: distanceWidth)
            paste(label, at: start + 23 + distanceWidth, span: labelWidth)
            if message.late, (1...9).contains(row) || (12...14).contains(row) {
                let x = start + 26 + distanceWidth + labelWidth
                for col in x..<(x + 3) { pixels[row * columns + col] = LEDColor.red.rawValue + 1 }
            }
        }
        width = columns
        dots = pixels
        breaks = []
        preferred = []
        pageStarts = []
    }

    private init(compactName: String, number: String, dwelling: Bool) {
        let columns = LEDPanel.gridColumns
        var pixels = [UInt8](repeating: 0, count: columns * Self.rows)
        func write(_ text: String, x: Int, y: Int, color: LEDColor) {
            for (i, character) in text.enumerated() {
                guard let glyph = Self.compact[character] else { continue }
                for (col, bits) in glyph.enumerated() {
                    for row in 0..<7 where bits & (1 << row) != 0 {
                        pixels[(y + row) * columns + x + i * 6 + col] = color.rawValue + 1
                    }
                }
            }
        }
        let center = dwelling ? columns / 2 : 64
        if !dwelling { write("Next", x: 1, y: 1, color: .green) }
        write(compactName, x: center - compactName.count * 3, y: 1, color: .orange)
        write(number, x: center - number.count * 3, y: 9, color: .orange)
        width = columns
        dots = pixels
        breaks = []
        preferred = []
        pageStarts = []
    }

    // Shinagawa (JT-03), lower half. The photographed “refrain” has
    // nine-row lowercase bodies, four extra rows for ascenders and a
    // serif baseline on row 12. Other letters follow those proportions.
    // Each byte is one row from the top, most significant bit on the left.
    private static let crawlRows: [Character: [UInt8]] = [
        "a": [0, 0, 0, 0, 0x7c, 0x82, 0x02, 0x7e, 0x42, 0x82, 0x82, 0x86, 0x79],
        "b": [0xc0, 0x40, 0x40, 0x40, 0x5c, 0x62, 0x41, 0x41, 0x41, 0x41, 0x41, 0x62, 0x5c],
        "c": [0, 0, 0, 0, 0x3e, 0x42, 0x40, 0x80, 0x80, 0x80, 0x40, 0x42, 0x3c],
        "d": [0x06, 0x02, 0x02, 0x02, 0x3a, 0x46, 0x82, 0x82, 0x82, 0x82, 0x82, 0x46, 0x3b],
        "e": [0, 0, 0, 0, 0x3c, 0x42, 0x82, 0xfe, 0x80, 0x80, 0x82, 0x42, 0x3c],
        "f": [0x1e, 0x21, 0x20, 0x20, 0xfe, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0xfc],
        "g": [0, 0, 0, 0, 0x3a, 0x44, 0x82, 0x82, 0x82, 0x44, 0x38, 0x40, 0x80, 0x7c, 0x82, 0x7c],
        "h": [0xc0, 0x40, 0x40, 0x40, 0x5c, 0x62, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0xe7],
        "i": [0x08, 0, 0, 0, 0xf8, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0xff],
        "j": [0x04, 0, 0, 0, 0x7c, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x84, 0x78],
        "k": [0xc0, 0x40, 0x40, 0x40, 0x4f, 0x44, 0x48, 0x50, 0x70, 0x50, 0x48, 0x44, 0xef],
        "l": [0xf8, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0xff],
        "m": [0, 0, 0, 0, 0xea, 0x95, 0x91, 0x91, 0x91, 0x91, 0x91, 0x91, 0xd5],
        "n": [0, 0, 0, 0, 0xdc, 0x62, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0xe7],
        "o": [0, 0, 0, 0, 0x3c, 0x42, 0x81, 0x81, 0x81, 0x81, 0x81, 0x42, 0x3c],
        "p": [0, 0, 0, 0, 0xdc, 0x62, 0x41, 0x41, 0x41, 0x41, 0x41, 0x62, 0x5c, 0x40, 0x40, 0xe0],
        "q": [0, 0, 0, 0, 0x3b, 0x46, 0x82, 0x82, 0x82, 0x82, 0x82, 0x46, 0x3a, 0x02, 0x02, 0x07],
        "r": [0, 0, 0, 0, 0xee, 0x31, 0x21, 0x20, 0x20, 0x20, 0x20, 0x20, 0xfc],
        "s": [0, 0, 0, 0, 0x7e, 0x82, 0x80, 0x40, 0x3c, 0x02, 0x02, 0x82, 0xfc],
        "t": [0, 0, 0x20, 0x20, 0xfc, 0x20, 0x20, 0x20, 0x20, 0x20, 0x21, 0x21, 0x1e],
        "u": [0, 0, 0, 0, 0xc6, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x46, 0x3b],
        "v": [0, 0, 0, 0, 0xe7, 0x42, 0x42, 0x42, 0x24, 0x24, 0x24, 0x18, 0x18],
        "w": [0, 0, 0, 0, 0xeb, 0x49, 0x49, 0x49, 0x55, 0x55, 0x55, 0x22, 0x22],
        "x": [0, 0, 0, 0, 0xe7, 0x42, 0x24, 0x18, 0x18, 0x18, 0x24, 0x42, 0xe7],
        "y": [0, 0, 0, 0, 0xe7, 0x42, 0x42, 0x24, 0x24, 0x14, 0x18, 0x08, 0x08, 0x10, 0x20, 0xc0],
        "z": [0, 0, 0, 0, 0xfe, 0x82, 0x04, 0x08, 0x10, 0x20, 0x40, 0x82, 0xfe],
        "A": [0x18, 0x18, 0x24, 0x24, 0x24, 0x24, 0x42, 0x42, 0x7e, 0x42, 0x81, 0x81, 0xc3],
        "B": [0xfc, 0x42, 0x42, 0x41, 0x41, 0x42, 0x7c, 0x42, 0x41, 0x41, 0x41, 0x42, 0xfc],
        "C": [0x3d, 0x43, 0x81, 0x81, 0x80, 0x80, 0x80, 0x80, 0x80, 0x81, 0x81, 0x42, 0x3c],
        "D": [0xf8, 0x44, 0x42, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x42, 0x44, 0xf8],
        "E": [0xfe, 0x42, 0x41, 0x40, 0x44, 0x44, 0x7c, 0x44, 0x44, 0x40, 0x41, 0x42, 0xfe],
        "F": [0xff, 0x41, 0x41, 0x40, 0x44, 0x44, 0x7c, 0x44, 0x44, 0x40, 0x40, 0x40, 0xe0],
        "G": [0x3d, 0x43, 0x81, 0x81, 0x80, 0x80, 0x80, 0x8f, 0x81, 0x81, 0x81, 0x43, 0x3d],
        "H": [0xe7, 0x42, 0x42, 0x42, 0x42, 0x42, 0x7e, 0x42, 0x42, 0x42, 0x42, 0x42, 0xe7],
        "I": [0x7f, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x7f],
        "J": [0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x84, 0x84, 0x84, 0x78],
        "K": [0xe7, 0x42, 0x44, 0x48, 0x50, 0x50, 0x60, 0x50, 0x50, 0x48, 0x44, 0x42, 0xe7],
        "L": [0xe0, 0x40, 0x40, 0x40, 0x40, 0x40, 0x40, 0x40, 0x40, 0x40, 0x41, 0x41, 0xff],
        "M": [0x81, 0xc3, 0xc3, 0xa5, 0xa5, 0xa5, 0x99, 0x99, 0x81, 0x81, 0x81, 0x81, 0xc3],
        "N": [0xc7, 0x82, 0xc2, 0xc2, 0xa2, 0xa2, 0x92, 0x92, 0x8a, 0x8a, 0x86, 0x86, 0xe2],
        "O": [0x3c, 0x42, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x42, 0x3c],
        "P": [0xfc, 0x42, 0x41, 0x41, 0x41, 0x42, 0x7c, 0x40, 0x40, 0x40, 0x40, 0x40, 0xe0],
        "Q": [0x3c, 0x42, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x99, 0xa5, 0x42, 0x3c, 0x02, 0x01],
        "R": [0xfc, 0x42, 0x41, 0x41, 0x41, 0x42, 0x7c, 0x48, 0x48, 0x44, 0x44, 0x42, 0xe3],
        "S": [0x7d, 0x83, 0x81, 0x81, 0x80, 0x40, 0x3c, 0x02, 0x01, 0x81, 0x81, 0xc1, 0x7e],
        "T": [0xff, 0x99, 0x99, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3c],
        "U": [0xe7, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x42, 0x3c],
        "V": [0xc3, 0x81, 0x81, 0x81, 0x42, 0x42, 0x42, 0x24, 0x24, 0x24, 0x18, 0x18, 0x18],
        "W": [0xc3, 0x81, 0x81, 0x81, 0x81, 0x99, 0x99, 0xa5, 0xa5, 0xa5, 0x42, 0x42, 0x42],
        "X": [0xc3, 0x81, 0x42, 0x24, 0x24, 0x18, 0x18, 0x24, 0x24, 0x42, 0x81, 0x81, 0xc3],
        "Y": [0xc3, 0x81, 0x81, 0x42, 0x42, 0x24, 0x24, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3c],
        "Z": [0xff, 0x81, 0x01, 0x02, 0x04, 0x08, 0x10, 0x10, 0x20, 0x40, 0x80, 0x81, 0xff],
        "0": [0x3c, 0x42, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x81, 0x42, 0x3c],
        "1": [0x08, 0x18, 0x28, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x7f],
        "2": [0x3c, 0x42, 0x81, 0x81, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x81, 0xff],
        "3": [0x3c, 0x42, 0x81, 0x81, 0x01, 0x02, 0x3c, 0x02, 0x01, 0x81, 0x81, 0x42, 0x3c],
        "4": [0x04, 0x0c, 0x14, 0x14, 0x24, 0x24, 0x44, 0x84, 0x84, 0xff, 0x04, 0x04, 0x0e],
        "5": [0xff, 0x80, 0x80, 0x80, 0x80, 0xfc, 0x02, 0x01, 0x01, 0x81, 0x81, 0x42, 0x3c],
        "6": [0x3c, 0x42, 0x80, 0x80, 0x80, 0xbc, 0xc2, 0x81, 0x81, 0x81, 0x81, 0x42, 0x3c],
        "7": [0xff, 0x81, 0x01, 0x02, 0x02, 0x04, 0x04, 0x08, 0x08, 0x10, 0x10, 0x20, 0x20],
        "8": [0x3c, 0x42, 0x81, 0x81, 0x81, 0x42, 0x3c, 0x42, 0x81, 0x81, 0x81, 0x42, 0x3c],
        "9": [0x3c, 0x42, 0x81, 0x81, 0x81, 0x81, 0x43, 0x3d, 0x01, 0x01, 0x01, 0x42, 0x3c],
        " ": [],
        ".": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x60, 0x60],
        "-": [0, 0, 0, 0, 0, 0, 0, 0, 0x7e],
        ",": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x18, 0x18, 0x08, 0x10],
        "'": [0, 0x18, 0x18, 0x08, 0x10],
        "(": [0x04, 0x08, 0x10, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x10, 0x08, 0x04],
        ")": [0x20, 0x10, 0x08, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x08, 0x10, 0x20],
        "/": [0x01, 0x01, 0x02, 0x04, 0x04, 0x08, 0x08, 0x10, 0x10, 0x20, 0x20, 0x40, 0x80],
    ]

    init?(englishCrawl segments: [LEDPage.Segment], notice: Bool) {
        // Short spaces fit “This is the” in 96 columns. Leave room
        // for the final period after a ten-letter destination, too.
        func advance(_ c: Character) -> Int {
            switch c {
            case " ": return 5
            case ".": return 4
            default: return 9
            }
        }
        let columns = segments.reduce(0) { total, segment in
            segment.text.reduce(total) { $0 + advance($1) }
        }
        guard columns > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: columns * Self.rows)
        var words = Set<Int>()
        var phrases = Set<Int>()
        // Only add internal cuts to words too wide for one panel. Splitting
        // at the last blank dot can leave just "a." after "Washinomiy".
        // Prefer a vowel near the middle of each remaining group of cells.
        var syllables: [Int] = []
        var wordStart = 0
        var internalCuts = Set<Int>()
        func finishWord(at end: Int) {
            let limit = LEDPanel.gridColumns
            var start = wordStart
            while end - start > limit {
                let pages = (end - start + limit - 1) / limit
                let target = start + (end - start) / pages
                let earliest = max(start + 18, end - (pages - 1) * limit)
                let latest = min(start + limit, end - 18)
                let cut = syllables.filter { (earliest...latest).contains($0) }
                    .min { abs($0 - target) < abs($1 - target) }
                    ?? start + ((target - start + 4) / 9) * 9
                internalCuts.insert(cut)
                start = cut
            }
            syllables.removeAll(keepingCapacity: true)
        }
        var starts: [Int] = []
        var x = 0
        for segment in segments {
            if segment.startsPage && x > 0 { starts.append(x) }
            for character in segment.text {
                // Keep the font-based path for names outside the dot alphabet.
                guard let rows = Self.crawlRows[character] else { return nil }
                for (y, bits) in rows.enumerated() where bits != 0 {
                    for col in 0..<8 where bits & (0x80 >> col) != 0 {
                        pixels[y * columns + x + col] = segment.color.rawValue + 1
                    }
                }
                x += advance(character)
                if character == " " || character == "-" {
                    finishWord(at: character == " " ? x - advance(character) : x)
                    words.insert(x)
                    wordStart = x
                } else if "aeiouAEIOU".contains(character) {
                    syllables.append(x)
                }
            }
            if notice && x < columns { phrases.insert(x) }
        }
        width = columns
        dots = pixels
        pageStarts = starts
        finishWord(at: x)
        breaks = words.union(phrases).union(internalCuts)
        preferred = notice ? phrases : words
    }

    init(segments: [LEDPage.Segment], breakBetweenSegments: Bool) {
        // 16-dot bitmap gothic for Japanese; Ark Pixel 12 (subset, renamed
        // per its OFL reserved name) for Latin runs.
        let jaFont = UIFont(name: "DotGothic16-Regular", size: 16)
            ?? UIFont.systemFont(ofSize: 14, weight: .regular)
        let latinFont = UIFont(name: "OvertrainPixel12-Regular", size: 12) ?? jaFont

        let attributed = NSMutableAttributedString()
        var usedAscender: CGFloat = 0
        // Use the same coverage test for lettering, spaces and page breaks.
        // A macron belongs to its Latin word, including in decomposed input.
        let latinCharacters = CTFontCopyCharacterSet(latinFont) as CharacterSet
        func usesLatinFont(_ character: Character) -> Bool {
            character.unicodeScalars.allSatisfy(latinCharacters.contains)
        }
        let segments = segments.map {
            LEDPage.Segment(text: $0.text.precomposedStringWithCanonicalMapping, color: $0.color, startsPage: $0.startsPage)
        }
        // A space in a Japanese announcement is half a 16-dot cell.
        let japanese = segments.contains { $0.text.contains { !usesLatinFont($0) } }
        for segment in segments {
            var run = ""
            var runIsLatin: Bool?
            func flush() {
                guard !run.isEmpty else { return }
                let font = runIsLatin == true ? latinFont : jaFont
                usedAscender = max(usedAscender, font.ascender)
                attributed.append(NSAttributedString(string: run, attributes: [
                    .font: font,
                    .foregroundColor: segment.color.uiColor,
                ]))
                run = ""
            }
            for char in segment.text {
                let latin = usesLatinFont(char) && !(japanese && char == " ")
                if latin != runIsLatin { flush(); runIsLatin = latin }
                run.append(char)
            }
            flush()
        }

        let width = max(1, Int(ceil(attributed.size().width)))
        let height = Self.rows
        // Measure the actual shaped line. A Latin space, a Japanese cell
        // and a hyphen all have different advances on the dot matrix.
        let line = CTLineCreateWithAttributedString(attributed)
        var start = 0
        pageStarts = segments.compactMap { segment in
            defer { start += segment.text.utf16.count }
            guard segment.startsPage, start > 0 else { return nil }
            return Int(CTLineGetOffsetForStringIndex(line, start, nil).rounded())
        }
        if breakBetweenSegments {
            var index = 0
            let cuts = Set(segments.dropLast().map { segment in
                index += segment.text.utf16.count
                return Int(CTLineGetOffsetForStringIndex(line, index, nil).rounded())
            })
            breaks = cuts
            self.preferred = cuts
        } else {
            let text = attributed.string
            var boundaries = Set<Int>()
            var preferred = Set<Int>()
            var offset = 0
            for i in text.indices {
                let character = text[i]
                offset += character.utf16.count
                let next = text.index(after: i)
                guard next < text.endIndex, !"。、.,）)ァィゥェォッャュョー".contains(text[next]),
                      character.isWhitespace || character == "-" || (!usesLatinFont(character) && character != "（") else { continue }
                let column = Int(CTLineGetOffsetForStringIndex(line, offset, nil).rounded())
                boundaries.insert(column)
                // Keep kana together before a kanji suffix, as in さいたま / 新都心.
                if character.isWhitespace || character == "-" ||
                    (("ぁ"..."ゖ").contains(character) && ("一"..."鿿").contains(text[next])) {
                    preferred.insert(column)
                }
            }
            breaks = boundaries
            self.preferred = preferred
        }

        let format = UIGraphicsImageRendererFormat()
        // DotGothic outlines straddle half-dot boundaries. Render at twice
        // the pitch and sample inside each stroke instead of on the edge.
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: width, height: height), format: format
        ).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Keep each LED a single solid color.
            ctx.cgContext.setShouldAntialias(false)
            ctx.cgContext.setShouldSmoothFonts(false)
            // Baseline pinned to an integer row so the dot grid stays aligned;
            // the line's ascent is the tallest ascender actually used.
            attributed.draw(at: CGPoint(x: 0, y: 14 - usedAscender))
        }

        var dots = [UInt8](repeating: 0, count: width * height)
        if let cg = image.cgImage,
           let data = cg.dataProvider?.data,
           let bytes = CFDataGetBytePtr(data) {
            let bytesPerRow = cg.bytesPerRow
            let bytesPerPixel = cg.bitsPerPixel / 8
            for row in 0..<min(height, cg.height / 2) {
                for col in 0..<min(width, cg.width / 2) {
                    let p = (row * 2 + 1) * bytesPerRow + (col * 2 + 1) * bytesPerPixel
                    // Byte order varies (RGBA/BGRA); green is index 1 in both.
                    let r = max(Int(bytes[p]), Int(bytes[p + 2]))
                    let g = Int(bytes[p + 1])
                    guard r + g > 130 else { continue }  // dark pixel: LED off
                    let led: LEDColor = g > r ? .green : (r > g * 2 ? .red : .orange)
                    dots[row * width + col] = led.rawValue + 1
                }
            }
        }
        var index = 0
        for segment in segments {
            for char in segment.text {
                let start = index
                index += char.utf16.count
                guard let glyph = Self.panelGlyphs[char] else { continue }
                let x = Int(CTLineGetOffsetForStringIndex(line, start, nil).rounded())
                let end = Int(CTLineGetOffsetForStringIndex(line, index, nil).rounded())
                guard x >= 0, end <= width, end - x == 16 else { continue }
                for (row, bits) in glyph.enumerated() {
                    for column in 0..<16 {
                        dots[row * width + x + column] = bits & (0x8000 >> column) == 0
                            ? 0 : segment.color.rawValue + 1
                    }
                }
            }
        }
        self.width = width
        self.dots = dots
    }
}
