import SwiftUI
import UIKit
import Backbone

extension EnvironmentValues {
    @Entry var rinkaiReports: [MetroServiceReport] = []
}

/// 70-000 series over-door strip, with a four-stop perspective map.
struct RinkaiLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    @Environment(\.rinkaiReports) private var reports
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    let classic: Bool

    private static let width: CGFloat = 480
    private static let height: CGFloat = 92
    private static let blue = Color(hex: "#2724C8")

    var body: some View {
        let remaining = (itinerary?.journey ?? journey).remainingServiceCalls(
            from: itinerary?.state ?? state, includingTransfers: true)
        let stops = itinerary == nil ? mapStops(remaining) : Array(remaining.prefix(4))
        let showsTerminus = remaining.count == stops.count && journey.isServiceTerminus(stationId: stops.last?.id)
        let accent = classic && stops.first.map(jrSection) == true ? Color(hex: "#00BCD1") : Self.blue
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: stops.first)
                let showNotice = hasNotice && (state.status == .suspended ||
                    context.informationPage(overview: true, transfers: false) == .local)
                // On the numbered Rinkai panel a network alert alternates
                // with the stopped card. A delay on this train takes priority.
                let alternatesWithNotice = !classic && !hasNotice && phase == .dwelling
                    && stops.first?.id.hasPrefix("Station:TWR.Rinkai.") == true
                let showNetworkPanel = alternatesWithNotice && context.informationPage(overview: true) == .local
                let networkNotices = showNetworkPanel ? Self.bulletins(reports, at: context.date) : []
                Group {
                    if !classic, let station = stops.first, !showNotice, networkNotices.isEmpty,
                       phase == .dwelling || (phase == .approaching && jrSection(station) && !hasNotice) {
                        let language = cardLanguage(context, at: station)
                        let kana = language == .ja && LCDLanguageRotation.secondHalf(at: context.date, reduceMotion: context.reduceMotion)
                        let reading = kana ? LCDStationReadings.rinkai[station.name] : nil
                        stationCard(station, at: context.date, compactPages: alternatesWithNotice,
                                    card: .arrival(phase, language, reading: reading))
                    } else if !classic, phase == .next, !hasNotice, let station = stops.first,
                              let card = departureCard(at: context, station: station) {
                        stationCard(station, at: context.date, card: card)
                    } else {
                        HStack(spacing: 1) {
                            announcement(stops.first, language: context.language, phase: phase, accent: accent)
                                .frame(width: classic ? 255 : 261)
                            if showNotice {
                                notice(language: context.language)
                            } else if !networkNotices.isEmpty {
                                informationPanel {
                                    bulletin(networkNotices, informationPanel: true)
                                        .frame(height: context.reduceMotion ? 44 : 30)
                                        .scaleEffect(x: context.reduceMotion ? 1 : 1.05, y: 1.1, anchor: .leading)
                                        .offset(y: -2)
                                        .frame(maxHeight: .infinity)
                                }
                            } else if classic, context.informationPage(overview: true, transfers: false) == .local,
                                      !Self.bulletins(reports, at: context.date).isEmpty {
                                bulletin(Self.bulletins(reports, at: context.date), alternatingEvery: context.informationPageDuration)
                                    .frame(height: 30)
                                    .background(Color(hex: "#EFF1FC"))
                            } else {
                                // The 2021 Kawagoe frame retains Japanese map labels under the English headline.
                                map(stops, showsTerminus: showsTerminus, language: classic && context.language == .en ? .ja : context.language,
                                    lit: context.isLit(period: 0.5), stopped: phase == .dwelling, accent: accent)
                            }
                        }
                    }
                }
                .padding(.horizontal, classic ? 7 : 3)
                .padding(.vertical, classic ? 5 : 3)
                .frame(width: Self.width, height: Self.height)
                .background(.black)
                .scaleEffect(geo.size.width / Self.width, anchor: .topLeading)
            }
            .aspectRatio(Self.width / Self.height, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    // A trip saved on one section can still have an off-line destination.
    // Fill only empty map rows, leaving the tracked ride intact.
    private func mapStops(_ remaining: [Station]) -> [Station] {
        let visible = Array(remaining.prefix(4))
        guard visible.count < 4, journey.hasSchedule,
              let destination = journey.service.throughDestinationName,
              let last = visible.last, last.id == journey.service.destinationStationId,
              !journey.transferStationIds.contains(last.id) else { return visible }
        let lineID: String
        var trainType: TrainService.TrainType?
        switch last.id {
        case "Station:TWR.Rinkai.Osaki":
            lineID = "Railway:JR-East.SaikyoKawagoe"
        case "Station:JR-East.SaikyoKawagoe.Osaki":
            lineID = "Railway:TWR.Rinkai"
        case "Station:JR-East.SaikyoKawagoe.Omiya":
            lineID = "Railway:JR-East.KawagoeOmiya"
        case "Station:JR-East.KawagoeOmiya.Omiya":
            lineID = "Railway:JR-East.SaikyoKawagoe"
            // Southbound commuter rapids skip Kita-Yono through Naka-Urawa.
            // The JR type carries through Ōmiya but can change at Ōsaki.
            trainType = journey.service.typeChanges?.max(by: { $0.key < $1.key })?.value ?? journey.service.trainType
        default:
            return visible
        }
        guard let partner = StaticTrainData.line(withId: lineID, on: journey.serviceDay.midday),
              let junction = partner.stations.first(where: { $0.name == last.name }) else { return visible }
        return visible + partner.commonThroughStops(from: junction.id, toward: destination,
                                                    calendar: journey.serviceDay.scheduleCalendar,
                                                    trainType: trainType, limit: 4 - visible.count)
    }

    // The two possible IDs at the through-service boundary describe the
    // same platform. Leave the line label empty at the boundary.
    private func isOsaki(_ station: Station) -> Bool {
        station.id == "Station:TWR.Rinkai.Osaki" || station.id == "Station:JR-East.SaikyoKawagoe.Osaki"
    }

    private func isJR(_ station: Station) -> Bool {
        station.id.hasPrefix("Station:JR-East.SaikyoKawagoe.") ||
        station.id.hasPrefix("Station:JR-East.KawagoeOmiya.")
    }

    private func jrSection(_ station: Station) -> Bool {
        if isOsaki(station), state.currentStationIndex == nil {
            let path = journey.journeyStations
            if path.indices.contains(state.segmentFrom) { return isJR(path[state.segmentFrom]) }
        }
        return isJR(station)
    }

    private func cardLanguages(at station: Station) -> [TrainLCDLanguage] {
        let selected = LCDLanguageRotation.selected()
        // Both station IDs at Ōsaki display the dual-badge card, including
        // the Chinese stop caption seen on car 5. Resume JR rotation on departure.
        let jrOnly = jrSection(station) && !(isOsaki(station) && state.currentStationIndex != nil)
        let order: [TrainLCDLanguage] = jrOnly ? [.ja, .en] : [.ja, .en, .ko, .zh]
        let languages = order.filter { selected.contains($0) }
        return languages.isEmpty ? selected : languages
    }

    private func cardLanguage(_ context: LCDTimelineContext, at station: Station) -> TrainLCDLanguage {
        guard jrSection(station) || (station.id.hasPrefix("Station:TWR.Rinkai.") &&
              (context.language == .ko || context.language == .zh)) else { return context.language }
        let languages = cardLanguages(at: station)
        guard !languages.isEmpty else { return context.language }
        let interval = context.reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds : LCDLanguageRotation.flipSeconds
        let index = Int(context.date.timeIntervalSinceReferenceDate / interval)
        return languages[((index % languages.count) + languages.count) % languages.count]
    }

    private var hasNotice: Bool {
        state.status == .suspended || (state.status == .delayed && state.delayMinutes > 0)
    }

    private func stationName(_ station: Station, _ language: TrainLCDLanguage) -> String {
        if language == .en, station.id == "Station:TWR.Rinkai.Oimachi", station.nameEn == "Oimachi" {
            return "Ōimachi"
        }
        if language == .en, station.id == "Station:JR-East.SaikyoKawagoe.TodaKoen", station.nameEn == "Toda-Koen" {
            return "Toda-Kōen"
        }
        return language.name(station)
    }

    private enum Card {
        case departing(TrainLCDLanguage, caution: Bool)
        case next(TrainLCDLanguage, reading: String?)
        case arrival(LCDPhase, TrainLCDLanguage, reading: String?)

        var language: TrainLCDLanguage {
            switch self {
            case .departing(let language, _), .next(let language, _), .arrival(_, let language, _): return language
            }
        }

        var reading: String? {
            switch self {
            case .departing: return nil
            case .next(_, let reading), .arrival(_, _, let reading): return reading
            }
        }

        var caption: String {
            switch self {
            case .departing: return ""
            case .arrival(.dwelling, .zh, _): return "当前停车站"
            case .arrival(let phase, let language, _): return language.headline(phase) { $0 == .approaching ? "まもなく" : "ただいま" }
            case .next(.ja, let reading): return reading == nil ? "次は" : "つぎは"
            case .next(.en, _): return "Next"
            case .next(.ko, _): return "다음 정차역"
            case .next(.zh, _): return "前方到站"
            }
        }
    }

    // Train Z9 shows a departure panel, then one full-width sequence before
    // the curved map. Anchor it to the preceding call, not the wall-clock flip.
    private func departureCard(at context: LCDTimelineContext, station: Station) -> Card? {
        guard station.id.hasPrefix("Station:TWR.Rinkai.") || isJR(station), !journey.line.isCustom else { return nil }
        let calls = journey.upcomingTimetable(from: state)
        guard !calls.isEmpty, calls.startIndex > 0,
              let departure = journey.service.timetable[calls.startIndex - 1].departureSeconds() else { return nil }
        var elapsed = journey.railSeconds(at: context.date) - departure - state.delayMinutes * 60
        guard elapsed >= 0 else { return nil }
        let interval = Int(context.reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds
                                                : LCDLanguageRotation.flipSeconds)
        guard elapsed < interval / 2 + interval * TrainLCDLanguage.allCases.count else { return nil }
        let languages = cardLanguages(at: station)
        guard let first = languages.first else { return nil }
        if elapsed < interval / 2 { return .departing(first, caution: elapsed >= interval / 4) }
        elapsed -= interval / 2
        let slot = elapsed / interval
        guard languages.indices.contains(slot) else { return nil }
        let language = languages[slot]
        let kana = language == .ja && elapsed % interval >= interval / 2
        return .next(language, reading: kana ? LCDStationReadings.rinkai[station.name] : nil)
    }

    struct Bulletin {
        let issued: Date
        let headline: MetroServiceReport.TickerHeading
        let details: [String]

        var text: String { ([headline.text] + details).joined(separator: " ") }

        func pages(compact: Bool, twoLineHeadings: Bool = false) -> [String] {
            func cells(_ text: String) -> CGFloat {
                text.reduce(CGFloat.zero) { $0 + (LCDTextPaging.isLatin($1) ? 1 : 2) }
            }
            func balancedPages(_ text: String, capacity: CGFloat) -> [String] {
                let count = cells(text)
                if count <= capacity { return [text] }
                let target = max(1, ceil(count / capacity))
                let limit = min(capacity, ceil(count / target) + 2)
                func split(at width: CGFloat) -> [String] {
                    LCDTextPaging.pages([.init(text: text, style: 0)], width: width) { run in
                        cells(run.text)
                    }.map { $0.map(\.text).joined() }
                }
                let balanced = split(at: limit)
                // A whole word or bracketed label can push the last few
                // characters onto an extra page. Use the spare cells first.
                if limit < capacity, balanced.count > Int(target) {
                    let wider = split(at: capacity)
                    if wider.count < balanced.count { return wider }
                }
                return balanced
            }
            // Allow modest compression to keep a short heading intact.
            // Longer line names and disruption messages need word breaks.
            let headings = compact || cells(headline.text) > 58 ? headline.compactPages : [headline.text]
            let headingPages = headings.map { title -> String in
                // A standalone “Service suspended” page loses the affected
                // line. Keep the two parts on one page in both layouts.
                guard twoLineHeadings, cells(title) > 32 else { return title }
                let lines = balancedPages(title, capacity: max(32, ceil(cells(title) / 2) + 2))
                return lines.count == 2 ? lines.joined(separator: "\n") : title
            }
            return headingPages + details.flatMap { balancedPages($0, capacity: compact ? 22 : 42) }
        }
    }

    static func bulletins(_ reports: [MetroServiceReport], at date: Date) -> [Bulletin] {
        MetroServiceReport.active(reports, at: date).compactMap { report in
            var headline = report.tickerHeading(fallback: nil)
            if headline == nil, let line = StaticTrainData.line(withId: report.lineID, on: date)?.trainLine {
                headline = report.tickerHeading(fallback: LocalizedText(ja: line.name, en: line.nameEn))
            }
            guard let headline else { return nil }
            return Bulletin(issued: report.issued, headline: headline, details: report.tickerDetails)
        }
    }

    // The JA18 strip uses approximately two Latin cells per kanji.
    private struct TickerRun {
        // The JA18 frame uses a square dot, a short curved foot and
        // wider brackets than the system faces. Preserve the cell pitches.
        enum Glyph {
            case stroke(Character), dot, foot, opening, closing

            init?(_ letter: Character) {
                switch letter {
                case "i": self = .dot
                case "l": self = .foot
                case "【": self = .opening
                case "】": self = .closing
                case "Ō", "ō", "ū", "-": self = .stroke(letter)
                case "A"..."Z" where letter.isASCII, "a"..."z" where letter.isASCII:
                    self = .stroke(letter)
                default: return nil
                }
            }

            var advance: CGFloat {
                switch self {
                case .opening, .closing: 27.5
                default: 13.70
                }
            }

            func draw(in context: GraphicsContext) {
                var path = Path()
                switch self {
                case .stroke(let letter):
                    // The bulletin shares the station card’s straight bowls and
                    // open terminals, scaled to its Latin cells.
                    var cell = context
                    cell.translateBy(x: 0, y: 1.95)
                    cell.scaleBy(x: advance / 20, y: 0.69)
                    // The ticker has a lighter, longer y and a wide capital D.
                    // Adjust the ink inside each cell without moving the next one.
                    let weight: CGFloat
                    switch letter {
                    case "y":
                        // In “Delay” the descending stroke rounds into a short
                        // foot just above the strip edge, below the bracket.
                        path.move(to: CGPoint(x: 3.6, y: 13.8))
                        path.addLine(to: CGPoint(x: 10.9, y: 33.2))
                        path.move(to: CGPoint(x: 17.7, y: 13.8))
                        path.addLine(to: CGPoint(x: 10.3, y: 35.1))
                        path.addQuadCurve(to: CGPoint(x: 5.2, y: 38.85), control: CGPoint(x: 9, y: 38.85))
                        path.addLine(to: CGPoint(x: 4, y: 38.85))
                        weight = 2.46
                    case "g", "j", "p", "q":
                        cell.translateBy(x: 0, y: 1.4)
                        cell.scaleBy(x: 1, y: 0.90)
                        weight = 2.8
                    case "D":
                        cell.scaleBy(x: 1.055, y: 0.99)
                        weight = 2.85
                    case "S":
                        cell.translateBy(x: -0.12, y: 0.28)
                        weight = 2.96
                    case "h", "n":
                        // The notice has a high, round shoulder and a lighter
                        // upright than the station lettering on the same panel.
                        path.move(to: CGPoint(x: 4, y: letter == "h" ? 6 : 14.4))
                        path.addLine(to: CGPoint(x: 4, y: 36))
                        path.move(to: CGPoint(x: 4, y: 18.3))
                        path.addCurve(to: CGPoint(x: 16, y: 21.2),
                                      control1: CGPoint(x: 7.5, y: 12.9),
                                      control2: CGPoint(x: 16, y: 13.3))
                        path.addLine(to: CGPoint(x: 16, y: 36))
                        weight = 2.64
                    case "s":
                        // The strip has shallower terminals than the station card.
                        path.move(to: CGPoint(x: 16.2, y: 17.2))
                        path.addCurve(to: CGPoint(x: 4.1, y: 20), control1: CGPoint(x: 11.3, y: 13),
                                      control2: CGPoint(x: 4.1, y: 14.8))
                        path.addCurve(to: CGPoint(x: 16.1, y: 29.6), control1: CGPoint(x: 4.1, y: 27.4),
                                      control2: CGPoint(x: 16.1, y: 21.6))
                        path.addCurve(to: CGPoint(x: 3.7, y: 32.6), control1: CGPoint(x: 16.1, y: 35.4),
                                      control2: CGPoint(x: 9.3, y: 36.5))
                        weight = 2.82
                    case "e":
                        cell.translateBy(x: 0, y: -0.40)
                        cell.scaleBy(x: 1, y: 1.011)
                        weight = 2.67
                    case "a":
                        weight = 2.67
                    case "k":
                        weight = 2.68
                        // The ticker cuts both diagonals level at the x-height and baseline.
                        path.move(to: CGPoint(x: 4, y: 6))
                        path.addLine(to: CGPoint(x: 4, y: 36))
                        cell.stroke(path, with: .color(.black), lineWidth: weight)
                        cell.clip(to: Path(CGRect(x: 0, y: 14, width: 20, height: 22)))
                        path = Path()
                        path.move(to: CGPoint(x: 17.8, y: 12.4))
                        path.addLine(to: CGPoint(x: 4, y: 27.5))
                        path.move(to: CGPoint(x: 9.6, y: 21.4))
                        path.addLine(to: CGPoint(x: 18.2, y: 37.6))
                    default:
                        weight = 2.8
                    }
                    cell.stroke(path.isEmpty ? RinkaiLCDView.stationStroke(letter) : path, with: .color(.black),
                                style: StrokeStyle(lineWidth: weight, lineJoin: letter == "e" || letter == "D" || letter == "L" ? .miter : .bevel))
                    if letter == "j" {
                        cell.fill(Path(CGRect(x: 8.5, y: 6.5, width: 3, height: 3.6)), with: .color(.black))
                    }
                case .dot:
                    path.addRect(CGRect(x: 5.8, y: 6, width: 2.1, height: 2.5))
                    path.addRect(CGRect(x: 5.85, y: 11.75, width: 1.85, height: 15.2))
                    context.fill(path, with: .color(.black))
                case .foot:
                    path.move(to: CGPoint(x: 6.95, y: 6))
                    path.addLine(to: CGPoint(x: 6.95, y: 23.2))
                    path.addQuadCurve(to: CGPoint(x: 9, y: 25.6), control: CGPoint(x: 6.95, y: 25.6))
                    path.addLine(to: CGPoint(x: 10.45, y: 25.6))
                    context.stroke(path, with: .color(.black), lineWidth: 1.85)
                case .opening, .closing:
                    path.move(to: CGPoint(x: 4, y: 4.4))
                    path.addLine(to: CGPoint(x: 13, y: 4.4))
                    path.addLine(to: CGPoint(x: 13, y: 28))
                    path.addLine(to: CGPoint(x: 4, y: 28))
                    path.addCurve(to: CGPoint(x: 4, y: 4.4),
                                  control1: CGPoint(x: 11.6, y: 22.5), control2: CGPoint(x: 11.6, y: 10))
                    if case .opening = self {
                        path = path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: advance, ty: 0))
                    }
                    context.fill(path, with: .color(.black))
                }
            }
        }

        let text: Text
        let scale: CGFloat
        let latin: Bool
        let glyph: Glyph?

        init(_ string: String, latin: Bool, weight: Font.Weight) {
            glyph = string.count == 1 ? string.first.flatMap(Glyph.init) : nil
            let font = latin ? Font.system(size: 27, design: .monospaced) : LCDFont.gothic(size: 27.5, weight: weight)
            text = Text(verbatim: string).font(font).foregroundColor(.black)
            scale = latin ? 0.823 : 1
            self.latin = latin
        }

        static func split(_ message: String, weight: Font.Weight = .regular) -> [Self] {
            var runs: [Self] = []
            var start = message.startIndex
            while start < message.endIndex {
                let latin = LCDTextPaging.isLatin(message[start])
                let end = Glyph(message[start]) != nil ? message.index(after: start)
                    : message[start...].firstIndex { LCDTextPaging.isLatin($0) != latin || Glyph($0) != nil } ?? message.endIndex
                runs.append(Self(String(message[start..<end]), latin: latin, weight: weight))
                start = end
            }
            return runs
        }
    }

    // Only the classic strip alternates the ticker with a full map. Count
    // time in the first half of each cycle, including a partial initial page.
    static func bulletinTime(at date: Date, alternatingEvery duration: TimeInterval?) -> TimeInterval {
        let seconds = date.timeIntervalSinceReferenceDate
        guard let duration else { return seconds }
        let cycles = floor(seconds / (2 * duration))
        return cycles * duration + min(duration, seconds - cycles * 2 * duration)
    }

    @ViewBuilder
    private func bulletin(_ notices: [Bulletin], alternatingEvery duration: TimeInterval? = nil,
                          informationPanel: Bool = false, compactPages: Bool = false) -> some View {
        if let latest = notices.first {
            let weight: Font.Weight = informationPanel ? .semibold : .regular
            let runs = TickerRun.split(notices.map(\.text).joined(separator: "　　"), weight: weight)
            let start = Self.bulletinTime(at: latest.issued, alternatingEvery: duration)
            LCDTimeline(animationInterval: 1.0 / 30) { clock in
                let elapsed = max(0, Self.bulletinTime(at: clock.date, alternatingEvery: duration) - start)
                if clock.reduceMotion {
                    let alternates = informationPanel || compactPages
                    let pages = notices.flatMap { $0.pages(compact: classic || alternates, twoLineHeadings: alternates) }
                    let step = Int(floor(elapsed / LCDTextPaging.pageSeconds))
                    let index = (step % pages.count + pages.count) % pages.count
                    let page = pages[index]
                    let text = page.replacingOccurrences(of: "\n", with: " ")
                    Group {
                        if informationPanel && page.contains("\n") {
                            VStack(spacing: 0) {
                                ForEach(Array(page.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                                    ticker(TickerRun.split(line, weight: weight), elapsed: nil)
                                        .frame(height: 30)
                                        .scaleEffect(y: 0.72)
                                        .frame(height: 22)
                                }
                            }
                        } else {
                            ticker(TickerRun.split(text, weight: weight), elapsed: nil)
                                .frame(height: 30)
                        }
                    }
                    .padding(.horizontal, 3)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: text))
                } else {
                    ticker(runs, elapsed: elapsed)
                }
            }
            .clipped()
        }
    }

    private func ticker(_ runs: [TickerRun], elapsed: TimeInterval?) -> some View {
        Canvas { context, size in
            let measured = runs.map { run -> (GraphicsContext.ResolvedText?, CGFloat, TickerRun) in
                if let glyph = run.glyph { return (nil, glyph.advance, run) }
                let label = context.resolve(run.text)
                // Measure at natural height. Constraining the line
                // box triggers automatic scaling before drawing.
                let width = label.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
                return (label, width * run.scale, run)
            }
            let width = measured.reduce(CGFloat.zero) { $0 + $1.1 }
            if elapsed == nil {
                // Fit a stationary page as one line, retaining the scrolling
                // strip's letter shapes and leaving room for descenders.
                guard width > 0 else { return }
                let heightScale: CGFloat = classic ? 0.66 : 0.85
                let widthScale = min(classic ? 0.82 : 1, size.width / width)
                context.translateBy(x: (size.width - width * widthScale) / 2,
                                    y: size.height * (1 - heightScale) / 2)
                context.scaleBy(x: widthScale, y: heightScale)
            }
            let stride = width + 40
            let offset = ((elapsed ?? 0) * 62)
                .truncatingRemainder(dividingBy: stride)
            let lastCopy = elapsed == nil ? 0 : Int(ceil(size.width / stride))
            for copy in 0...lastCopy {
                var x = CGFloat(copy) * stride - offset
                for (label, width, run) in measured {
                    if elapsed != nil && x >= size.width { break }
                    if x + width > 0 {
                        var layer = context
                        layer.translateBy(x: x, y: 0)
                        if let glyph = run.glyph {
                            glyph.draw(in: layer)
                        } else if let label {
                            if run.latin {
                                // The strip places the baseline low, with a short
                                // tail on y. Fit descenders into the last 3.5 points.
                                let baseline = size.height - 3.5
                                layer.translateBy(x: 0, y: baseline)
                                layer.scaleBy(x: run.scale, y: 1)
                                let origin = CGPoint(x: 0, y: -10)
                                var body = layer
                                body.clip(to: Path(CGRect(x: -1, y: -baseline, width: width / run.scale + 2, height: baseline)))
                                body.scaleBy(x: 1, y: 1.04)
                                body.draw(label, at: origin, anchor: .leading)
                                layer.clip(to: Path(CGRect(x: -1, y: 0, width: width / run.scale + 2, height: 3.5)))
                                layer.scaleBy(x: 1, y: 0.57)
                                layer.draw(label, at: origin, anchor: .leading)
                            } else {
                                layer.draw(label, at: CGPoint(x: 0, y: size.height / 2 + 0.9), anchor: .leading)
                            }
                        }
                    }
                    x += width
                }
            }
        }
    }

    // Both Shin-kiba’s 1 and the first digit in Ōsaki’s 10 have a short, shallow flag.
    private static func carOne(at stem: CGFloat) -> Path {
        var one = Path()
        one.move(to: CGPoint(x: stem - 5.8, y: 6.1))
        one.addLine(to: CGPoint(x: stem - 1.5, y: 4))
        one.addLine(to: CGPoint(x: stem + 1.6, y: 4))
        one.addLine(to: CGPoint(x: stem + 1.6, y: 20.5))
        one.addLine(to: CGPoint(x: stem - 1.6, y: 20.5))
        one.addLine(to: CGPoint(x: stem - 1.6, y: 7.5))
        one.addLine(to: CGPoint(x: stem - 4.8, y: 9))
        one.closeSubpath()
        return one
    }

    private var carNumber: some View {
        Group {
            switch lcdCar.number {
            case 1:
                Canvas { context, _ in
                    context.fill(Self.carOne(at: 22), with: .color(.black))
                }
            case 5:
                Canvas { context, _ in
                    // The Shibuya card has a slanted spine and a flat shoulder.
                    var five = Path()
                    five.move(to: CGPoint(x: 27, y: 5.2))
                    five.addLine(to: CGPoint(x: 20, y: 5.2))
                    five.addLine(to: CGPoint(x: 19.2, y: 10.7))
                    five.addCurve(to: CGPoint(x: 26.1, y: 14.8),
                                  control1: CGPoint(x: 23.8, y: 10.1), control2: CGPoint(x: 26.1, y: 11.9))
                    five.addCurve(to: CGPoint(x: 17.4, y: 18),
                                  control1: CGPoint(x: 26.1, y: 18.6), control2: CGPoint(x: 22, y: 19.7))
                    context.stroke(five, with: .color(.black), lineWidth: 2.8)
                }
            case 7:
                Canvas { context, _ in
                    // The diagonal ends in a horizontal cut on the Z9 display.
                    var seven = Path()
                    seven.move(to: CGPoint(x: 16.6, y: 3.8))
                    seven.addLine(to: CGPoint(x: 27.6, y: 3.8))
                    seven.addLine(to: CGPoint(x: 27.6, y: 6.3))
                    seven.addLine(to: CGPoint(x: 20.5, y: 20.5))
                    seven.addLine(to: CGPoint(x: 17.1, y: 20.5))
                    seven.addLine(to: CGPoint(x: 24.2, y: 6.5))
                    seven.addLine(to: CGPoint(x: 16.6, y: 6.5))
                    seven.closeSubpath()
                    context.fill(seven, with: .color(.black))
                }
            case 9:
                Canvas { context, _ in
                    // JA18's 9 curls back under the bowl, ending in a vertical cut.
                    let bowl = CGRect(x: 16.6, y: 4.9, width: 9.2, height: 8.9)
                    var nine = Path(ellipseIn: bowl)
                    nine.move(to: CGPoint(x: bowl.maxX, y: bowl.midY))
                    nine.addCurve(to: CGPoint(x: 16.3, y: 19.6),
                                  control1: CGPoint(x: 25.8, y: 17), control2: CGPoint(x: 22.5, y: 19.6))
                    context.stroke(nine, with: .color(.black), lineWidth: 2.8)
                }
            case 10:
                Canvas { context, _ in
                    context.fill(Self.carOne(at: 15), with: .color(.black))
                    let zero = Path(ellipseIn: CGRect(x: 23.7, y: 5.65, width: 9.1, height: 13.9))
                    context.stroke(zero, with: .color(.black), lineWidth: 3)
                }
            default:
                Text(verbatim: String(lcdCar.number))
                    .font(.custom("AvenirNext-DemiBold", fixedSize: 25))
                    .scaleEffect(x: lcdCar.number < 10 ? 1.28 : 1.2, y: 1.26)
                    .foregroundStyle(.black)
            }
        }
        .accessibilityLabel(Text(verbatim: String(lcdCar.number)))
    }

    private func stationCard(_ station: Station, at date: Date, compactPages: Bool = false, card: Card) -> some View {
        let language = card.language
        let title: String
        let departing: Bool
        switch card {
        case .departing(_, let caution):
            departing = true
            switch language {
            case .ja: title = caution ? "ご注意ください" : "発車します"
            case .en: title = caution ? "Please take care" : "Departing"
            case .ko: title = caution ? "주의해 주세요" : "출발합니다"
            case .zh: title = caution ? "请注意安全" : "即将发车"
            }
        case .next(_, let reading), .arrival(_, _, let reading):
            departing = false
            title = reading ?? stationName(station, language)
        }
        let boundary = isOsaki(station) && state.currentStationIndex != nil
        let jr = jrSection(station)
        // Shibuya uses heavier white lettering at both ends of the stop card.
        let jrStopCard: Bool
        if case .arrival(.dwelling, .en, _) = card {
            jrStopCard = jr && !boundary
        } else {
            jrStopCard = false
        }
        let stripe = Color(hex: jr && !boundary ? "#00A369" : "#103BBE")
        // The widely spaced kanji turn into a continuous reading on the kana card.
        let spaced = (language == .ja || language == .zh) && title.count <= 4
            && title == stationName(station, language)
        let tracking: CGFloat = spaced ? (title.count == 4 ? 26 : (boundary ? 36 : 39)) : language == .ko ? 4 : 0
        // Z9 keeps the short caption against the right edge of the line label.
        let captionWidth: CGFloat = switch language {
        case .ja: card.caption.count <= 2 ? 26 : card.caption.count == 3 ? 38 : 49
        case .en: 36
        case .zh where boundary: 51
        default: 52
        }
        let carLabels: (prefix: String, suffix: String) = switch language {
        case .ja: ("ここは", language.carLabel)
        case .en: (language.carLabel, "")
        case .ko: ("여기는", "호 객실")
        case .zh: ("这里是", "号车厢")
        }
        return VStack(spacing: 2) {
            HStack(spacing: 5) {
                VStack(spacing: 2) {
                    if boundary {
                        Color.clear.frame(width: 52, height: 29)
                    } else {
                        VStack(spacing: 1) {
                            LCDMapLabel(text: jr ? "JR東日本" : "りんかい線",
                                        font: LCDFont.gothic(size: 11, weight: .bold))
                            LCDMapLabel(text: jr ? "JR East" : "Rinkai Line",
                                        font: LCDFont.latin(size: 8, weight: .medium))
                        }
                        .padding(.horizontal, 3)
                        .frame(width: 54, height: 30)
                        .background(Color(hex: "#ECEFFC"), in: RoundedRectangle(cornerRadius: 5))
                        .offset(x: -1.5, y: 0.5)
                        .frame(width: 52, height: 29)
                    }
                    if case .arrival(.dwelling, .en, _) = card {
                        let secondLine = jrStopCard ? "Stopping at" : "stopping at"
                        let weight: CGFloat = jrStopCard ? 5.2 : 4.2
                        VStack(alignment: .leading, spacing: -1) {
                            stripCaption("Now", cell: 4, weight: weight)
                            stripCaption(secondLine, cell: 4, weight: weight)
                        }
                        .offset(x: 3.4, y: 2.45)
                        .frame(width: 52, height: 19, alignment: .leading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "Now \(secondLine)"))
                    } else if language == .en && !departing {
                        // Both "Next" and "Soon" use four cells under the line label.
                        let next = card.caption == "Next"
                        stripCaption(card.caption, cell: 9)
                            .offset(x: next ? (jr ? -1.75 : -3) : -2.4, y: next ? 3.2 : 2.6)
                            .frame(width: 52, height: 19, alignment: .trailing)
                    } else {
                        LCDMapLabel(text: card.caption,
                                    font: language.isLatin ? .system(size: 19, weight: .regular, design: .monospaced)
                                                           : LCDFont.gothic(size: 17, weight: .medium),
                                    color: .white, anchor: .trailing)
                            .frame(width: captionWidth, height: 19)
                            .padding(.trailing, language == .ja || language == .en || (boundary && language == .zh) ? 3 : 0)
                            .offset(x: language == .en ? 0.6 : 0, y: language == .en ? 2.6 : 1.5)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        if departing {
                            Color.clear.frame(width: jr ? 48 : 43)
                        } else if boundary {
                            HStack(spacing: 2) {
                                badge("R08", size: 33, onCard: true)
                                    .offset(x: 0.75)
                                osakiBadge
                                    .frame(width: 26.5)
                                    .offset(x: 1.25)
                            }
                            .offset(x: -7.5, y: 4)
                        } else if !station.stationCode.isEmpty {
                            if jr {
                                jrBadge(isOsaki(station) ? "JA08" : station.stationCode, size: 31, onCard: true)
                                    .frame(width: 48)
                                    .offset(x: station.stationCode == "JA11" ? 2.5 : 0.5, y: 4)
                            } else {
                                badge(isOsaki(station) ? "R08" : station.stationCode, size: 44, onCard: true)
                                    .padding(.leading, 3)
                                    .offset(x: -2, y: 1)
                            }
                        }
                        if language.isLatin && !title.isEmpty {
                            // Condense the whole run so long names cannot push
                            // the badge or car number out of the card.
                            let letters = Array(title)
                            let hasDescenders = title.contains { "gjpq".contains($0) }
                            // The dual-code Osaki card has a wider O at a slightly tighter pitch.
                            let dualName = boundary && !departing
                            let rinkaiFace = !jr && !boundary && !departing
                            // The stopped JR card has a tighter pitch than the approach card.
                            let face: StationFace = dualName ? .dual : rinkaiFace ? .rinkai : jrStopCard ? .jrStop
                                : jr && !boundary && !departing ? .jrApproach : .standard
                            let pitch: CGFloat = dualName ? 0.97 : jrStopCard ? 0.978 : 0.9875
                            let baselineOffset: CGFloat = if hasDescenders { -3 }
                                else if boundary { 1 }
                                else if departing { 0 }
                                else if jrStopCard { -0.5 }
                                else { jr ? -0.75 : 0.25 }
                            GeometryReader { proxy in
                                // Use half spaces on compressed names before narrowing the letters.
                                let compact = CGFloat(letters.count) * 20 > proxy.size.width
                                let width = letters.reduce(CGFloat.zero) { $0 + (compact && $1 == " " ? 10 : 20) }
                                // Short names keep the inset used to center them alongside the badge.
                                // Long station names can use its outer portion before squeezing the cells.
                                let extra = departing || boundary ? 0 : min(14, max(0, width * pitch - proxy.size.width))
                                let scale = min(pitch, (proxy.size.width + extra) / width)
                                // Shorten very narrow text while keeping room for tails above the stripe.
                                let heightScale = min(hasDescenders ? 0.9 : 1, max(0.8, scale * 1.65))
                                HStack(spacing: 0) {
                                    ForEach(letters.indices, id: \.self) { index in
                                        let letter = letters[index]
                                        if compact && letter == " " {
                                            Color.clear.frame(width: 10, height: 44)
                                        } else {
                                            latinCell(letter, face: face)
                                                .frame(width: 20, height: 44)
                                                .scaleEffect(x: dualName ? (letter == "O" ? 1.18 : 1.06) : 1, y: 1)
                                        }
                                    }
                                }
                                .scaleEffect(x: scale, y: heightScale)
                                // The dual-badge and stopped JR cards have shorter ascenders
                                // while retaining the standard station baseline.
                                .scaleEffect(x: 1, y: boundary || jrStopCard ? 0.98 : 1, anchor: UnitPoint(x: 0.5, y: 36 / 44))
                                .frame(width: proxy.size.width)
                                .offset(x: departing ? 0 : boundary ? -2 : jrStopCard ? -1.7 : jr ? -0.9 : -0.5,
                                        y: baselineOffset)
                                .offset(x: extra / 2)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: title))
                        } else if language == .ja, let reading = card.reading {
                            kanaName(reading)
                                .offset(x: jr ? -1 : 1.5, y: -1.25)
                        } else {
                            LCDMapLabel(text: title, font: LCDFont.gothic(size: language == .ko ? 42 : 40),
                                        tracking: tracking)
                                .padding(.leading, tracking)
                                .offset(x: spaced ? (boundary ? -5 : 3) : 0, y: -2)
                                .offset(x: spaced && language == .ja ? (boundary ? 4 : jr ? -1.25 : -0.75) : 0,
                                        y: spaced && language == .ja && jr && !boundary ? 1.25 : 0)
                        }
                    }
                    .padding(.trailing, language.isLatin ? (boundary ? 34 : 19) : (boundary ? 12 : 0))
                    .frame(height: 44)
                    // The line color stays solid across the name and fades only at the ends.
                    LinearGradient(stops: [
                        .init(color: stripe.opacity(0), location: 0),
                        .init(color: stripe, location: 0.14),
                        .init(color: stripe, location: 0.86),
                        .init(color: stripe.opacity(0), location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 5)
                        // The Z9 card leaves a narrow light gap below R07.
                        .offset(y: 2)
                }
                .padding(.horizontal, 10)
                .frame(height: 54)
                .background(Color(hex: "#F1F3FF"), in: RoundedRectangle(cornerRadius: 4))
                // The number stays fixed as the captions rotate. Independent
                // positions keep the different script metrics out of its layout.
                ZStack {
                    if language == .en {
                        stripCaption(carLabels.prefix, cell: 5.65, weight: jrStopCard ? 4.4 : 3.65)
                            .scaleEffect(x: 1, y: 1.04)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .offset(x: jr || boundary ? -1 : -0.25, y: jrStopCard ? -20.95 : -20.5)
                    } else {
                        Text(verbatim: carLabels.prefix)
                            .scaleEffect(x: language == .ja ? 0.96 : language == .zh ? 0.91 : 1, y: 1, anchor: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .offset(x: language == .ja ? -1.5 : 0, y: language == .zh ? -20.25 : -21)
                    }
                    carNumber
                        .frame(width: 42, height: 25)
                        .offset(x: lcdCar.number == 9 ? 1 : 0)
                        .background {
                            RoundedRectangle(cornerSize: CGSize(width: 9, height: 7), style: .circular)
                                .fill(Color(hex: "#E5E8F6"))
                                .frame(height: 26)
                        }
                        .offset(y: -1)
                    if language != .en {
                        // The Korean caption spans most of the number plate.
                        // Keep the last character at the right edge as the script changes.
                        let stretch: CGFloat = language == .ko ? 1.2 : language == .zh ? 1.055 : 1
                        Text(verbatim: carLabels.suffix)
                            .scaleEffect(x: stretch, y: language == .ja ? 1 : 1.06, anchor: .trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .offset(x: language == .zh ? 1.25 : 0.5, y: 20.25)
                    }
                }
                .font(LCDFont.gothic(size: 11, weight: .medium))
                .frame(width: 44, height: 54)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 54)
            Color(hex: "#EFF1FC")
                // Both halves of the rotation must index the same stationary
                // pages, even when the station card has room for both languages.
                .overlay { bulletin(Self.bulletins(reports, at: date), compactPages: compactPages) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.35)
    }

    // The Z9 kana card has level bars on ま and こ. Center the proportional
    // glyphs in equal cells and compress the entire reading for long stops.
    private func kanaName(_ reading: String) -> some View {
        Canvas { context, size in
            guard !reading.isEmpty else { return }
            let font = Font.custom("BIZUDPGothic-Regular", fixedSize: 40)
            let width = CGFloat(reading.count) * 40
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: min(1, size.width / width), y: 1)
            for (index, character) in reading.enumerated() {
                let label = Text(verbatim: String(character)).font(font).foregroundColor(.black)
                let x = CGFloat(index) * 40 + 20 - width / 2
                context.draw(label, at: CGPoint(x: x, y: 0))
            }
        }
        .accessibilityLabel(Text(verbatim: reading))
    }

    // The white captions follow the station grid at smaller sizes.
    // Keep the period square and the r free of the system mono face’s foot.
    private func stripCaption(_ text: String, cell: CGFloat, weight: CGFloat = 3) -> some View {
        Canvas { context, _ in
            context.scaleBy(x: cell / 20, y: cell / 20)
            // On the English car plate, “Car” sits closer to “No.” than a
            // full blank cell would allow. Leave the number plate centered.
            let carLabel = text == TrainLCDLanguage.en.carLabel
            if carLabel { context.translateBy(x: 2, y: 0) }
            for letter in text {
                if letter == "i" {
                    context.fill(Path(CGRect(x: 7.6, y: 6, width: 4.8, height: 5)), with: .color(.white))
                    context.fill(Path(CGRect(x: 7.9, y: 14, width: 4.2, height: 22)), with: .color(.white))
                } else if letter == "." {
                    context.fill(Path(CGRect(x: 7, y: 30, width: 6, height: 6)), with: .color(.white))
                } else if text == "Next" && (letter == "N" || letter == "e") {
                    // Both Z9 and JA18 have a lighter N and a heavier, square-ended e.
                    var glyph = context
                    glyph.translateBy(x: letter == "N" ? -0.45 : 0.3, y: 0)
                    glyph.stroke(Self.stationStroke(letter), with: .color(.white),
                                 style: StrokeStyle(lineWidth: letter == "N" ? 2.75 : 3.2, lineJoin: .miter))
                } else if letter == "x" && text == "Next" {
                    // The caption has horizontal cuts at the x-height and baseline.
                    var cross = Path()
                    cross.move(to: CGPoint(x: 3, y: 12))
                    cross.addLine(to: CGPoint(x: 17, y: 38))
                    cross.move(to: CGPoint(x: 17, y: 12))
                    cross.addLine(to: CGPoint(x: 3, y: 38))
                    var clipped = context
                    clipped.clip(to: Path(CGRect(x: 0, y: 14, width: 20, height: 22)))
                    clipped.stroke(cross, with: .color(.white), lineWidth: weight + 0.2)
                } else if letter == "t" && text == "Next" {
                    // Short crossbar and a flat foot on the large Z9 caption.
                    var stem = Path()
                    stem.move(to: CGPoint(x: 8, y: 8))
                    stem.addLine(to: CGPoint(x: 8, y: 31))
                    stem.addQuadCurve(to: CGPoint(x: 11, y: 34.5), control: CGPoint(x: 8, y: 34.5))
                    stem.addLine(to: CGPoint(x: 15, y: 34.5))
                    stem.move(to: CGPoint(x: 4, y: 15.3))
                    stem.addLine(to: CGPoint(x: 15, y: 15.3))
                    context.stroke(stem, with: .color(.white), lineWidth: weight)
                } else {
                    context.stroke(Self.stationStroke(letter), with: .color(.white),
                                   style: StrokeStyle(lineWidth: weight, lineJoin: .bevel))
                }
                context.translateBy(x: carLabel && letter == " " ? 18.75 : 20, y: 0)
            }
        }
        .frame(width: CGFloat(text.count) * cell, height: cell * 2.2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
    }

    // The strip uses fixed 20 × 44 cells. These letters have straight
    // sides and level terminals that the system face loses when condensed.
    private static func stationStroke(_ letter: Character, face: StationFace = .standard) -> Path {
        var path = Path()
        func move(_ x: CGFloat, _ y: CGFloat) {
            path.move(to: CGPoint(x: x, y: y))
        }
        func line(_ x: CGFloat, _ y: CGFloat) {
            path.addLine(to: CGPoint(x: x, y: y))
        }
        func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
        }
        switch letter {
        case "&":
            // Keep both loops legible when the airport name compresses the cells.
            move(17.5, 36)
            line(6, 16)
            curve(2.8, 10.4, 5.3, 7.1, 9.2, 7.1)
            curve(14, 7.1, 15.2, 13.6, 10.4, 18)
            line(6.1, 22)
            curve(0.5, 27.1, 3.9, 35, 9, 35)
            curve(13.2, 35, 15.8, 30.6, 16.7, 23.3)
        case "1":
            move(4, 13)
            line(11, 6.5)
            line(11, 36)
        case "2":
            move(4, 14)
            curve(4, 4.4, 16, 4.4, 16, 13)
            curve(16, 19, 9, 24, 4, 34.8)
            line(17, 34.8)
        case "3":
            move(4, 13)
            curve(4, 5, 16, 4.4, 16, 13.5)
            curve(16, 18, 14, 20, 9, 20)
            curve(14, 20, 16, 22, 16, 27.5)
            curve(16, 37, 4, 37.4, 4, 28.5)
        case "A":
            move(2.4, 36)
            line(9.7, 6.7)
            line(10.3, 6.7)
            line(17.6, 36)
            move(5, 26)
            line(15, 26)
        case "B", "D", "P", "R":
            // Keep both departure initials on the same cap line as E and F.
            let bottom: CGFloat = letter == "D" ? 34.8 : 21
            move(4, 36)
            line(4, 7.2)
            line(9, 7.2)
            curve(13.7, 7.2, 16, 9.9, 16, 14)
            line(16, bottom - 6.8)
            curve(16, bottom - 2.7, 13.7, bottom, 9, bottom)
            line(4, bottom)
            if letter == "B" {
                move(9, bottom)
                curve(19, bottom, 19, 34.8, 9, 34.8)
                line(4, 34.8)
            } else if letter == "R" {
                move(9, bottom)
                line(17, 36)
            }
        case "L":
            move(4, 6)
            line(4, 34.8)
            line(17, 34.8)
        case "O", "Ō", "Q":
            let top: CGFloat = letter == "Ō" ? 8 : 6
            path.addRoundedRect(in: CGRect(x: 4, y: top, width: 12, height: 35 - top),
                                cornerSize: CGSize(width: 6, height: 6))
            if letter == "Ō" {
                move(2.3, 3.75)
                line(17.7, 3.75)
            } else if letter == "Q" {
                move(11, 28)
                line(18, 37)
            }
        case "E", "F":
            move(17, 7.2)
            line(4, 7.2)
            line(4, letter == "E" ? 34.8 : 36)
            if letter == "E" { line(17, 34.8) }
            move(4, 20.5)
            line(15.5, 20.5)
        case "H":
            for x: CGFloat in [4, 16] {
                move(x, 6)
                line(x, 36)
            }
            move(4, 21)
            line(16, 21)
        case "I":
            move(10, 6)
            line(10, 36)
        case "J":
            move(4, 7.2)
            line(15.5, 7.2)
            line(15.5, 28.5)
            curve(15.5, 36.8, 4, 37.4, 4, 28.5)
        case "M":
            move(2.8, 36)
            line(2.8, 6.5)
            line(10, 25)
            line(17.2, 6.5)
            line(17.2, 36)
        case "U":
            move(4, 6)
            line(4, 28)
            curve(4, 37.2, 16, 37.2, 16, 28)
            line(16, 6)
        case "Y":
            move(2.6, 6)
            line(10, 21.5)
            line(17.4, 6)
            move(10, 21.5)
            line(10, 36)
        case "N":
            move(4, 36)
            line(4, 6)
            move(4, 6.5)
            line(16, 35.5)
            move(16, 36)
            line(16, 6)
        case "C", "G":
            move(16, 14)
            curve(16, 4.5, 4, 4.5, 4, 14)
            line(4, 28)
            curve(4, 37.5, 16, 37.5, 16, 28)
            if letter == "G" {
                line(16, 22)
                line(10, 22)
            }
        case "p", "g", "q":
            path = Path(roundedRect: CGRect(x: 4, y: 15, width: 12, height: 18), cornerRadius: 6)
            if letter == "p" {
                path.move(to: CGPoint(x: 4, y: 14))
                path.addLine(to: CGPoint(x: 4, y: 41))
            } else if letter == "q" {
                move(16, 14)
                line(16, 41)
            } else {
                path.move(to: CGPoint(x: 16, y: 14))
                path.addLine(to: CGPoint(x: 16, y: 34))
                path.addCurve(to: CGPoint(x: 4, y: 37.5), control1: CGPoint(x: 16, y: 41.5),
                              control2: CGPoint(x: 8, y: 42.5))
            }
        case "b", "d":
            path = stationBowl(letter)
        case "f":
            move(8, 36)
            line(8, 12)
            curve(8, 7.5, 11, 6, 16, 7.5)
            move(3, 15.3)
            line(16, 15.3)
        case "V", "v":
            let top: CGFloat = letter == "V" ? 6 : 14
            move(3, top)
            line(10, 35.5)
            line(17, top)
        case "W":
            move(2, 6)
            line(5.5, 35)
            line(10, 13)
            line(14.5, 35)
            line(18, 6)
        case "X":
            move(3, 6)
            line(17, 36)
            move(17, 6)
            line(3, 36)
        case "Z":
            move(3, 7.2)
            line(17, 7.2)
            line(3, 34.8)
            line(17, 34.8)
        case "o", "ō":
            if letter == "ō" {
                move(2.3, 10.15)
                line(17.7, 10.15)
            }
            path.addRoundedRect(in: CGRect(x: 4, y: 15, width: 12, height: 20),
                                cornerSize: CGSize(width: 6, height: 6))
        case "y":
            // Keep the tail above the station stripe and inside the bulletin strip.
            move(3, 14)
            line(10, 34)
            move(17, 14)
            line(9, 37)
            path.addQuadCurve(to: CGPoint(x: 5.5, y: 40), control: CGPoint(x: 8, y: 40))
            line(2, 40)
        case "x":
            move(3.5, 14)
            line(16.5, 36)
            move(16.5, 14)
            line(3.5, 36)
        case "S":
            move(15.8, 12.2)
            curve(15.1, 4.2, 4, 4.5, 4, 13.4)
            curve(4, 23.6, 16.2, 16.8, 16.2, 27.9)
            curve(16.2, 37.5, 4.4, 37.8, 3.7, 28.9)
        case "h", "n":
            move(4, letter == "h" ? 6 : 14)
            line(4, 36)
            // The Ōimachi and stopped Shibuya cards share the lower h shoulder.
            if (face == .jrStop || face == .rinkai) && letter == "h" {
                move(4, 19.5)
                curve(8.5, 13.1, 16, 13.9, 16, 20.8)
            } else {
                move(4, 19)
                curve(8.5, 12.6, 16, 13.3, 16, 20.3)
            }
            line(16, 36)
        case "m":
            move(3, 14)
            line(3, 36)
            for x: CGFloat in [3, 10] {
                if face == .rinkai {
                    move(x, 18.8)
                    curve(x + 2.2, 13.4, x + 7, 13.6, x + 7, 19.6)
                } else {
                    move(x, 18)
                    curve(x + 2.2, 13, x + 7, 13.2, x + 7, 19.2)
                }
                line(x + 7, 36)
            }
        case "u", "ū":
            if letter == "ū" {
                move(2.3, 10.15)
                line(17.7, 10.15)
            }
            let top: CGFloat = face == .jrStop ? 14.45 : 14
            move(4, top)
            line(4, 29.8)
            if face == .jrStop {
                curve(4, 36.8, 11.6, 37.2, 16, 31.9)
            } else {
                curve(4, 36.8, 11.6, 36.5, 16, 31)
            }
            move(16, top)
            line(16, 36)
        case "c", "e":
            let left: CGFloat = letter == "c" ? 4.4 : 3.9
            if letter == "e" {
                move(3.9, 24.8)
                line(16.25, 24.8)
                line(16.25, 21.6)
                curve(16.25, 12.7, 3.9, 12.4, 3.9, 22)
            } else {
                move(16, 18.7)
                curve(13.2, 12.9, 4.4, 13.7, 4.4, 22)
            }
            line(left, 27)
            curve(left, 36.4, 12.7, 37.4, 16, 31.5)
        case "a":
            move(4, 18.8)
            curve(6.6, 13, 16, 13.4, 16, 21)
            line(16, 36)
            move(16, 24)
            curve(10, 24, 4, 24, 4, 30)
            curve(4, 36.6, 11.5, 36.6, 16, 31)
        case "s":
            move(16, 18.6)
            curve(12.8, 13, 4.4, 14.6, 4.4, 20)
            curve(4.4, 26.8, 15.8, 22.5, 15.8, 29.9)
            curve(15.8, 35.8, 7.6, 36.8, 4, 31.5)
        case "j":
            move(10, 14)
            line(10, 36)
            curve(10, 40, 7, 41, 3, 40)
        case "t", "l":
            move(8, letter == "t" ? 8 : 6)
            line(8, 30)
            curve(8, 34, 10, 35.5, 16, 34.5)
            if letter == "t" {
                move(3, 15.3)
                line(16, 15.3)
            }
        case "r":
            move(5, 14)
            line(5, 36)
            move(5, 22)
            curve(7, 17, 11, 14.5, 16, 15.5)
        case "w":
            move(2, 14)
            line(6, 35)
            line(10, 17)
            line(14, 35)
            line(18, 14)
        case "z":
            move(3.5, 15.3)
            line(16, 15.3)
            line(4, 34.8)
            line(16.5, 34.8)
        case "T":
            move(2, 7.2)
            line(18, 7.2)
            move(10, 7.2)
            line(10, 36)
        case "-":
            move(4.8, 24.5)
            line(15.4, 24.5)
        case "K", "k":
            let top: CGFloat = letter == "K" ? 6 : 14
            let elbow: CGFloat = letter == "K" ? 25 : 27
            move(4, 6)
            line(4, 36)
            move(16.5, top)
            line(4, elbow)
            // Start the leg on the diagonal so the joint stays closed
            // even when the full name is scaled down.
            let joint: CGFloat = letter == "K" ? 9.7 : 10
            move(joint, elbow + (top - elbow) * ((joint - 4) / 12.5))
            line(letter == "K" ? 17.5 : 17, 36)
        default:
            break
        }
        return path
    }

    private static func stationBowl(_ letter: Character) -> Path {
        let bowl = CGRect(x: 3.8, y: 15, width: 12.4, height: 20)
        var path = Path(roundedRect: bowl, cornerRadius: 6.2)
        if letter == "b" || letter == "d" {
            let x = letter == "b" ? bowl.minX : bowl.maxX
            path.move(to: CGPoint(x: x, y: 6))
            path.addLine(to: CGPoint(x: x, y: 36))
        }
        return path
    }

    private enum StationFace { case standard, dual, rinkai, jrApproach, jrStop }

    // On the Z9 station card the macron spans the full width of the
    // straight-sided O. The square dot on i aligns with the ascenders.
    @ViewBuilder
    private func latinCell(_ letter: Character, face: StationFace) -> some View {
        switch letter {
        case "O", "Ō":
            Canvas { context, _ in
                if letter == "Ō" {
                    let bar = face == .rinkai
                        ? CGRect(x: 2, y: 2.8, width: 16, height: 2.1)
                        : CGRect(x: 2.3, y: 2.6, width: 15.4, height: 2.3)
                    context.fill(Path(bar), with: .color(.black))
                }
                let top: CGFloat = letter == "Ō" ? (face == .rinkai ? 8.4 : 8) : face == .dual ? 6.5 : 6
                let bottom: CGFloat = letter == "Ō" && face == .rinkai ? 35.4 : 35
                let bowl = CGRect(x: 4, y: top, width: 12, height: bottom - top)
                context.stroke(Path(roundedRect: bowl, cornerRadius: 6), with: .color(.black), lineWidth: face == .dual ? 2.35 : 2.2)
            }
            .offset(x: letter == "Ō" && face == .rinkai ? 0.2 : 0)
        case "b" where face == .jrStop:
            // On the stopped Shibuya card the bowl meets the stem at
            // an angle, leaving a visible notch above and below the join.
            Canvas { context, _ in
                var path = Path()
                path.move(to: CGPoint(x: 4, y: 6))
                path.addLine(to: CGPoint(x: 4, y: 36))
                path.move(to: CGPoint(x: 4, y: 19.5))
                path.addCurve(to: CGPoint(x: 16.5, y: 22), control1: CGPoint(x: 9, y: 12.6),
                              control2: CGPoint(x: 16.5, y: 14.6))
                path.addLine(to: CGPoint(x: 16.5, y: 28))
                path.addCurve(to: CGPoint(x: 4, y: 32), control1: CGPoint(x: 16.5, y: 36),
                              control2: CGPoint(x: 9, y: 37))
                context.stroke(path, with: .color(.black), lineWidth: 2.35)
            }
        case "y" where face == .jrStop:
            Canvas { context, _ in
                var path = Path()
                path.move(to: CGPoint(x: 3.3, y: 14.25))
                path.addLine(to: CGPoint(x: 10.6, y: 34))
                path.move(to: CGPoint(x: 17.4, y: 14.25))
                path.addLine(to: CGPoint(x: 10, y: 36))
                path.addQuadCurve(to: CGPoint(x: 6, y: 39.6), control: CGPoint(x: 9, y: 39.6))
                path.addLine(to: CGPoint(x: 4, y: 39.6))
                context.stroke(path, with: .color(.black), lineWidth: 2.15)
            }
        case "o", "ō", "b", "d":
            Canvas { context, _ in
                if letter == "ō" {
                    context.fill(Path(CGRect(x: 2.3, y: face == .jrApproach ? 9.3 : 9, width: 15.4, height: 2.3)), with: .color(.black))
                }
                // Toda-Kōen has a heavier first bowl than the one under the macron.
                let weight: CGFloat = switch letter {
                case "ō": face == .jrApproach ? 2.25 : 2.4
                case "o" where face == .jrApproach: 2.72
                case "d" where face == .jrApproach: 2.55
                case "b": 2.35
                default: 2.8
                }
                var bowl = Self.stationBowl(letter)
                if face == .jrApproach && (letter == "o" || letter == "ō") {
                    // The macron sits over a taller arch with shorter straight sides.
                    if letter == "ō" {
                        bowl = Path(roundedRect: CGRect(x: 3.8, y: 14.8, width: 12.4, height: 20.2),
                                    cornerSize: CGSize(width: 6.2, height: 7.6))
                    }
                    bowl = bowl.offsetBy(dx: 0.3, dy: 0)
                }
                context.stroke(bowl, with: .color(.black), lineWidth: weight)
            }
        case "K" where face == .jrApproach:
            // The Toda-Kōen panel has a narrow upright and a lower diagonal
            // join. Extend both diagonals through the cap and baseline cuts.
            Canvas { context, _ in
                context.clip(to: Path(CGRect(x: 0, y: 6, width: 20, height: 30)))
                var path = Path()
                path.move(to: CGPoint(x: 3.45, y: 6))
                path.addLine(to: CGPoint(x: 3.45, y: 36))
                path.move(to: CGPoint(x: 17.4, y: 5))
                path.addLine(to: CGPoint(x: 3.45, y: 27))
                path.move(to: CGPoint(x: 9.25, y: 17.85))
                path.addLine(to: CGPoint(x: 17.2, y: 37))
                context.stroke(path, with: .color(.black), lineWidth: 2.52)
            }
        case "k" where face == .dual:
            // The dual-badge display has a low join and a flat foot on the diagonal.
            Canvas { context, _ in
                var stem = Path()
                stem.move(to: CGPoint(x: 4.25, y: 6))
                stem.addLine(to: CGPoint(x: 4.25, y: 36))
                stem.move(to: CGPoint(x: 16.4, y: 14.4))
                stem.addLine(to: CGPoint(x: 4.25, y: 27.45))
                stem.move(to: CGPoint(x: 9.95, y: 21.35))
                stem.addLine(to: CGPoint(x: 17.05, y: 37))
                context.clip(to: Path(CGRect(x: 0, y: 6, width: 20, height: 30)))
                context.stroke(stem, with: .color(.black), lineWidth: 2.55)
            }
        case "i":
            Canvas { context, _ in
                if face == .rinkai { context.translateBy(x: 0.17, y: 0) }
                let dotTop: CGFloat = face == .rinkai ? 6 : 6.5
                context.fill(Path(CGRect(x: 8.6, y: dotTop, width: 2.8, height: face == .rinkai ? 3.55 : 10.1 - dotTop)), with: .color(.black))
                let stem: CGFloat = face == .rinkai ? 2.8 : face == .jrStop ? 2.2 : 2.4
                context.fill(Path(CGRect(x: 10 - stem / 2, y: 14, width: stem, height: 22)), with: .color(.black))
            }
        case ".", "·", "'":
            // Use the square dot from the station alphabet on the baseline
            // or the hyphen axis. Align the apostrophe with the cap line.
            Canvas { context, _ in
                let mark: CGRect = switch letter {
                case "'": CGRect(x: 8.6, y: 6, width: 2.8, height: 9)
                case "·": CGRect(x: 8, y: 22.5, width: 4, height: 4)
                default: CGRect(x: 8, y: 32, width: 4, height: 4)
                }
                context.fill(Path(mark), with: .color(.black))
            }
        case "A"..."Z" where letter.isASCII, "a"..."z" where letter.isASCII, "-", "ū", "&", "1"..."3":
            // Keep the station alphabet in the same fixed cells as the ticker.
            Canvas { context, _ in
                let weight: CGFloat = switch letter {
                case "T" where face == .jrApproach: 2.65
                case "n" where face == .jrApproach: 2.5
                case "a" where face == .jrApproach: 2.47
                case "-": 3.1
                case "c", "e", "K", "T", "n": 2.8
                case "a": face == .rinkai ? 2.7 : 2.35
                case "h": face == .rinkai ? 2.7 : 2.35
                case "s" where face == .dual: 2.45
                case "S": face == .jrStop ? 2.6 : 2.45
                case "m": face == .rinkai ? 2.32 : 2.48
                case "y": 2.18
                case "u" where face == .jrStop: 2.45
                default: 2.3
                }
                // The capital K has horizontal cuts at cap height and the baseline.
                // Keep this trim local to the station card, away from the ticker.
                if letter == "c" && face == .rinkai {
                    // Align the open bowl with the right stem of the following h.
                    context.translateBy(x: 0.34, y: 0)
                } else if letter == "h" && face == .rinkai {
                    context.translateBy(x: 0.28, y: 0)
                } else if letter == "a" && face == .jrStop {
                    // Align the bowl and foot with the stopped JR card’s baseline.
                    context.translateBy(x: 0.3, y: 0.3)
                } else if letter == "n" && face == .jrApproach {
                    // Lower the shoulder and keep both feet on the baseline.
                    context.translateBy(x: 0, y: 1)
                    context.scaleBy(x: 1, y: 35.0 / 36)
                } else if letter == "e" && face == .jrApproach {
                    context.translateBy(x: 0.3, y: 0.3)
                } else if letter == "a" && face == .jrApproach {
                    context.translateBy(x: 0.3, y: 0)
                } else if letter == "T" && face == .jrApproach {
                    context.translateBy(x: 0.5, y: 0)
                } else if letter == "K" {
                    context.clip(to: Path(CGRect(x: 0, y: 6, width: 20, height: 30)))
                    context.translateBy(x: 0, y: -1.4)
                    context.scaleBy(x: 1, y: 1 + 1 / 15)
                } else if letter == "y" {
                    context.translateBy(x: 0, y: 0.55)
                    context.scaleBy(x: 1, y: 0.965)
                }
                // The crossbar meets the right edge of the e at a square corner.
                context.stroke(Self.stationStroke(letter, face: face), with: .color(.black),
                               style: StrokeStyle(lineWidth: weight, lineJoin: letter == "e" ? .miter : .bevel))
                if letter == "j" {
                    context.fill(Path(CGRect(x: 8.6, y: 6.5, width: 2.8, height: 3.6)), with: .color(.black))
                }
            }
        default:
            // Fit the regular face into each fixed cell. The condensed face
            // leaves large gaps on both sides of the round lowercase glyphs.
            LCDMapLabel(text: String(letter), font: LCDFont.latin(size: 42, weight: .regular))
                .offset(y: 0.5)
        }
    }

    // On the dual-code card OSK fills the black header. The inset green
    // square uses a compact JA and uncondensed digits beside the R08 circle.
    private var osakiBadge: some View {
        VStack(spacing: 0) {
            Text(verbatim: "OSK")
                .font(LCDFont.latin(size: 8, weight: .bold))
                .tracking(0.35)
                .foregroundStyle(.white)
                .frame(height: 8)
            VStack(spacing: -2.5) {
                Text(verbatim: "JA").font(LCDFont.latin(size: 7))
                Text(verbatim: "08").font(LCDFont.latin(size: 10.75))
            }
            .foregroundStyle(.black)
            .frame(width: 23, height: 23)
            .background(.white)
            .overlay(Rectangle().strokeBorder(Color(hex: "#00AC9A"), lineWidth: 2.1))
            .clipShape(RoundedRectangle(cornerRadius: 2))
        }
        .padding([.horizontal, .bottom], 2)
        .background(.black, in: RoundedRectangle(cornerRadius: 5))
        .accessibilityElement(children: .combine)
    }

    // SJK, SBY and JA18 use a short diagonal flag on 1. The other
    // numerals share its baseline but have a wider body.
    private func jrCardNumber(_ digits: String, hub: Bool) -> some View {
        Canvas { context, size in
            for (index, digit) in digits.enumerated() {
                let x = size.width / 2 + (index == 0 ? -4.6 : 2.85)
                if digit == "1" {
                    // SJK has two equal-width columns. A lone 1 sits closer
                    // to its wider neighbour on SBY and Toda-Kōen.
                    let pair = hub && digits == "11"
                    let stem = pair ? size.width / 2 + (index == 0 ? -4.6 : 5.1) : x - (hub ? 0.15 : 0.55)
                    let half: CGFloat = pair ? 0.9 : hub ? 0.65 : 1
                    var one = Path()
                    one.move(to: CGPoint(x: stem - 2.65, y: 1.25))
                    one.addLine(to: CGPoint(x: stem - half, y: 0))
                    one.addLine(to: CGPoint(x: stem + half, y: 0))
                    one.addLine(to: CGPoint(x: stem + half, y: size.height))
                    one.addLine(to: CGPoint(x: stem - half, y: size.height))
                    one.addLine(to: CGPoint(x: stem - half, y: hub ? 1.45 : 2.1))
                    one.addLine(to: CGPoint(x: stem - 2.15, y: hub ? 2.35 : 3))
                    one.closeSubpath()
                    context.fill(one, with: .color(.black))
                } else {
                    let font = LCDFont.latin(size: 14.4, weight: hub ? .regular : .bold)
                    let label = Text(verbatim: String(digit)).font(font).foregroundColor(.black)
                    context.draw(label, at: CGPoint(x: x, y: size.height / 2 + 0.35), anchor: .center)
                }
            }
        }
        .frame(height: 10.3)
        .accessibilityLabel(Text(verbatim: digits))
    }

    private func jrBadge(_ code: String, size: CGFloat, onCard: Bool = false) -> some View {
        let hubs = ["JA08": "OSK", "JA09": "EBS", "JA10": "SBY", "JA11": "SJK",
                    "JA12": "IKB", "JA15": "ABN", "JA26": "OMY"]
        let hub = hubs[code]
        // The black hub plate surrounds the square on SBY and OSK.
        // JA18 has a freestanding square without the black surround.
        let largeHub = onCard && hub != nil
        let side = onCard || hub == nil ? size : size * 0.83
        let surround: CGFloat = largeHub ? 2.5 : 0
        let letterWeight: Font.Weight = onCard && hub != nil ? .regular : .bold
        let digitWeight: Font.Weight = onCard && hub != nil ? .regular : .heavy
        return VStack(spacing: 0) {
            if let hub {
                Text(verbatim: hub)
                    .font(LCDFont.badge(size: largeHub ? 10.5 : size * 0.21, weight: .bold))
                    .tracking(largeHub ? 0.3 : 0)
                    .fixedSize(horizontal: false, vertical: largeHub)
                    .frame(width: side, height: largeHub ? 10 : size * 0.22)
                    .background(.black)
                    .foregroundStyle(.white)
            }
            VStack(spacing: onCard ? 0.65 : -side * 0.07) {
                Text(verbatim: String(code.prefix(2)))
                    .font(LCDFont.latin(size: side * (onCard ? 0.32 : 0.33), weight: letterWeight))
                    .tracking(onCard ? side * 0.075 : 0)
                    .offset(x: onCard ? 0.35 : 0)
                let digits = String(code.dropFirst(2))
                if onCard && digits.count == 2 {
                    jrCardNumber(digits, hub: largeHub)
                } else {
                    Text(verbatim: digits)
                        .font(LCDFont.latin(size: side * (onCard ? 0.46 : 0.42), weight: digitWeight))
                }
            }
            .offset(y: onCard ? -0.55 : 0)
            .foregroundStyle(.black)
            .frame(width: side, height: side)
            .background(.white)
            .overlay(Rectangle().strokeBorder(Color(hex: "#00AC9A"), lineWidth: side * (onCard ? 0.095 : 0.11)))
            .clipShape(RoundedRectangle(cornerRadius: onCard ? side * 0.1 : 0))
        }
        .padding(.horizontal, surround)
        .padding(.bottom, surround)
        .background(onCard && hub != nil ? Color.black : .clear)
        .clipShape(RoundedRectangle(cornerRadius: side * (onCard && hub != nil ? 0.19 : 0.12)))
        .offset(x: largeHub ? -1.25 : 0, y: largeHub ? -3.25 : 0)
    }

    // The four-stop map uses a heavier, straight-sided zero and a round
    // lower bowl on the six. Station cards use a different set of digits.
    private func mapDigits(_ number: Substring) -> some View {
        HStack(spacing: 1) {
            ForEach(Array(number.enumerated()), id: \.offset) { _, digit in
                if digit == "0" || digit == "6" {
                    Canvas { context, _ in
                        var outline = Path()
                        if digit == "0" {
                            outline.addRoundedRect(in: CGRect(x: 0.15, y: 0, width: 7.7, height: 12),
                                                   cornerSize: CGSize(width: 3.85, height: 3.45))
                            outline.addRoundedRect(in: CGRect(x: 2.95, y: 2.32, width: 2.1, height: 7.36),
                                                   cornerSize: CGSize(width: 1.1, height: 1.1))
                        } else {
                            outline.move(to: CGPoint(x: 6.55, y: 0))
                            outline.addLine(to: CGPoint(x: 4.05, y: 4.7))
                            outline.addCurve(to: CGPoint(x: 7.85, y: 8.2),
                                             control1: CGPoint(x: 6.6, y: 4.25), control2: CGPoint(x: 7.85, y: 6))
                            outline.addCurve(to: CGPoint(x: 0.15, y: 8.2),
                                             control1: CGPoint(x: 7.85, y: 13.25), control2: CGPoint(x: 0.15, y: 13.25))
                            outline.addQuadCurve(to: CGPoint(x: 1, y: 5.15), control: CGPoint(x: 0.15, y: 6.95))
                            outline.addLine(to: CGPoint(x: 3.6, y: 0))
                            outline.closeSubpath()
                            outline.addEllipse(in: CGRect(x: 2.9, y: 6.65, width: 2.2, height: 3.2))
                        }
                        context.fill(outline, with: .color(.white), style: FillStyle(eoFill: true))
                    }
                    .frame(width: 8, height: 12)
                } else {
                    Canvas { context, size in
                        let glyph = context.resolve(Text(verbatim: String(digit))
                            .font(.custom("DINCondensed-Bold", fixedSize: 17.16)).foregroundColor(.white))
                        let baseline = glyph.firstBaseline(in: CGSize(width: 24, height: 24))
                        context.translateBy(x: size.width / 2, y: size.height - baseline)
                        context.scaleBy(x: 1.39, y: 1)
                        context.draw(glyph, at: .zero, anchor: .top)
                    }
                    .frame(width: 8, height: 12)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: String(number)))
    }

    private func badge(_ code: String, size: CGFloat, onCard: Bool = false) -> some View {
        let paired = onCard && size < 40
        let rim: CGFloat = onCard ? (paired ? 4 : 5) : 2.6
        let prefix = code.prefix(while: \.isLetter)
        let number = code.dropFirst(prefix.count)
        // Longer codes need room for the corners of both rows inside the circle.
        let inset: CGFloat = max(prefix.count, number.count) > 2 ? 12 : 7
        // The smaller Ōsaki badge shares its row with JA08. Keep the
        // ascender and both digits inside the inner white ring.
        let diameter = size - 2 * (rim + 1.25)
        // The route-map zero has straight sides, unlike the oval on the station card.
        let mapNumber = !onCard && prefix == "R" && number.count == 2 && number.allSatisfy(\.isNumber)
        let spacing = onCard ? -diameter * (paired ? 0.145 : 0.14) : -4.5
        let baseline: CGFloat = onCard ? (paired ? 0.65 : 0.15) : -0.75
        return Group {
            if mapNumber {
                ZStack {
                    Text(verbatim: "R")
                        .font(.system(size: 11.8, weight: .black))
                        .offset(y: -8.4)
                    mapDigits(number).offset(x: -0.25, y: 4.5)
                }
            } else {
                VStack(spacing: spacing) {
                    if !prefix.isEmpty {
                        Text(verbatim: String(prefix)).font(onCard ? .custom("AvenirNext-Bold", fixedSize: diameter * 0.32)
                            : .system(size: size * 0.29, weight: .heavy))
                    }
                    Text(verbatim: String(number))
                        .font(onCard ? .custom("AvenirNextCondensed-DemiBold", fixedSize: diameter * 0.49)
                                     : .custom("AvenirNextCondensed-Bold", fixedSize: size * 0.43))
                        .scaleEffect(x: onCard && !paired && prefix == "R" && number.count == 2 ? 1.08 : 1, y: 1)
                }
                .offset(y: baseline)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .offset(y: mapNumber ? -0.4 : 0)
        .frame(width: size - 2 * rim - inset)
        .frame(width: size, height: size)
        .background(onCard ? Color(hex: "#103BBE") : Self.blue, in: Circle())
        .overlay(Circle().strokeBorder(.white, lineWidth: rim + (onCard ? 1.25 : (mapNumber ? 2.35 : 1.8))))
        .overlay(Circle().strokeBorder(Color(hex: onCard ? "#99DDF6" : "#7DEFFF"), lineWidth: rim))
    }

    private func notice(language: TrainLCDLanguage) -> some View {
        let suspended = state.status == .suspended
        let minutes = state.delayMinutes
        let message: String
        switch language {
        case .ja: message = suspended ? "運転見合わせ" : "この電車は約\(minutes)分遅れています"
        case .en: message = suspended ? "Service suspended" : "This train is about \(minutes) min late"
        case .zh: message = suspended ? "暂停运行" : "本次列车晚点约\(minutes)分钟"
        case .ko: message = suspended ? "운행 중지" : "이 열차는 약 \(minutes)분 지연됩니다"
        }
        return informationPanel {
            LCDTimeline(animationInterval: 1.0 / 24) { context in
                if context.reduceMotion {
                    LCDMapLabel(text: message, font: LCDFont.gothic(size: 24, weight: .bold))
                        .padding(.horizontal, 5)
                } else {
                    Canvas { ctx, size in
                        let text = ctx.resolve(Text(verbatim: message)
                            .font(LCDFont.gothic(size: 31, weight: .semibold)).foregroundColor(.black))
                        let width = text.measure(in: CGSize(width: 4096, height: size.height)).width + 42
                        let elapsed = context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: LCDLanguageRotation.flipSeconds)
                        // Short suspension notices can fit more than once.
                        // Start each repeat as soon as it enters the right edge.
                        var start = -width * elapsed / LCDLanguageRotation.flipSeconds
                        while start < size.width {
                            ctx.draw(text, at: CGPoint(x: start, y: size.height / 2 - 1.5), anchor: .leading)
                            start += width
                        }
                    }
                    .accessibilityLabel(Text(verbatim: message))
                }
            }
        }
    }

    private func informationPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        return VStack(spacing: 0) {
            // The Shin-kiba notice has tighter kana and one character
            // of space before the wider English capitals.
            HStack(spacing: 12) {
                Text(verbatim: "お知らせ")
                    .tracking(-0.75)
                Text(verbatim: "INFORMATION")
                    .tracking(0.15)
            }
            .font(LCDFont.gothic(size: 14, weight: .bold))
            .fixedSize()
            .frame(height: 28)
            .offset(x: 7.25, y: 3)
            Rectangle().fill(Color(hex: "#2C477D")).frame(height: 1)
            LinearGradient(colors: [.white, Color(hex: "#4397F1"), .white],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 3)
            content()
        }
        .foregroundStyle(.black)
        .background(Color(hex: "#F3F6FF"))
        .clipped()
    }

    // The classic headline tucks the diagonals in and leaves more space
    // between round letters. Apply the pair spacing before fitting long names.
    private func classicEnglishName(_ name: String) -> some View {
        Canvas { context, size in
            // Stroke before compression so small counters stay open on long names.
            let font = UIFont.systemFont(ofSize: 37, weight: .bold)
            let title = NSMutableAttributedString(string: name, attributes: [
                .font: font, .foregroundColor: UIColor.white, .strokeWidth: -0.8, .kern: 0
            ])
            for (i, j) in zip(name.indices, name.indices.dropFirst()) {
                let spacing: CGFloat
                switch (name[i], name[j]) {
                case ("K", "a"): spacing = -0.5
                case ("a", "w"): spacing = -1
                case ("w", "a"): spacing = -0.5
                case ("a", "g"): spacing = 0.375
                case ("g", "o"): spacing = 0.625
                case ("o", "e"): spacing = 1
                default: continue
                }
                title.addAttribute(.kern, value: spacing, range: NSRange(i..<j, in: name))
            }
            let line = CTLineCreateWithAttributedString(title)
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            guard width > 0 else { return }
            context.withCGContext { cg in
                cg.translateBy(x: size.width / 2, y: size.height / 2 + 16)
                cg.scaleBy(x: min(1, size.width / width), y: -1)
                cg.textPosition = CGPoint(x: -width / 2, y: 0)
                CTLineDraw(line, cg)
            }
        }
        .accessibilityLabel(Text(verbatim: name))
    }

    private func announcement(_ station: Station?, language: TrainLCDLanguage, phase: LCDPhase, accent: Color) -> some View {
        let type = journey.displayTrainType(at: state)
        let change = journey.lcdNextChange(state)
        let destination = change?.name ?? journey.destinationNameJa
        // JR through destinations use Shin-Kiba in the timetable. The onboard
        // banner uses the Rinkai station spelling on both sides of Ōsaki.
        let destinationText = language == .en && journey.destinationNameJa == "新木場"
            ? "Shin-kiba" : language.destinationName(journey)
        let name = station.map { stationName($0, language) } ?? ""
        let spaced = language == .ja && (2...3).contains(name.count)
        let nameSize: CGFloat = spaced ? 36 : language == .ja ? 32 : 31
        // R06 uses heavy strokes. Beyond eight full-width characters the
        // horizontal compression starts closing the gaps inside kanji.
        let nameWeight: Font.Weight = language == .ja && name.count <= 8 ? .black : .heavy
        let label = classic && language == .en && phase == .dwelling ? "Now Stopping at" : language.headline(phase) {
            switch $0 {
            case .next: return "次は"
            case .approaching: return "まもなく"
            case .dwelling: return "ただいま"
            }
        }
        let rapid = classic && type == .rapid
        // The classic Local divider fades farther inward than the Rapid one.
        let fade: CGFloat = classic && type == .local ? 0.225 : 0.16
        let dividerStops: [Gradient.Stop] = classic ? [
            .init(color: .black, location: 0),
            .init(color: accent, location: fade),
            .init(color: accent, location: 0.5),
            .init(color: accent, location: 1 - fade),
            .init(color: .black, location: 1)
        ] : [
            .init(color: .black, location: 0),
            // On R06 the blue channel reaches full intensity before the
            // lighter center. Keep both shoulders symmetric for reverse trips.
            .init(color: Color(hex: "#0B0BBC"), location: 0.15),
            .init(color: Color(hex: "#3132F6"), location: 0.21),
            .init(color: Color(hex: "#3E47FC"), location: 0.26),
            .init(color: Color(hex: "#3E47FC"), location: 0.74),
            .init(color: Color(hex: "#3132F6"), location: 0.79),
            .init(color: Color(hex: "#0B0BBC"), location: 0.85),
            .init(color: .black, location: 1)
        ]
        // The unnumbered display uses a lighter service label than its destination.
        let classicEnglish = classic && language == .en
        // Rapid sits slightly farther right within its shorter chevron.
        let rapidEnglish = classicEnglish && rapid
        let serviceScale: CGFloat = rapidEnglish ? 0.94 : classicEnglish ? 0.96 : 1
        let serviceY: CGFloat = rapidEnglish ? 0.5 : classicEnglish ? 0.75 : 0
        let classicJapanese = classic && language == .ja
        let stoppedEnglish = classicEnglish && phase == .dwelling
        let serviceFont = classicEnglish ? LCDFont.latin(size: 14.25, weight: .medium)
            : LCDFont.gothic(size: 14, weight: language == .ja ? .black : .heavy)
        return VStack(spacing: 1) {
            HStack(spacing: 0) {
                LCDMapLabel(text: language.typeName(type),
                            font: serviceFont, color: .white)
                    .scaleEffect(x: serviceScale, y: language == .ja ? 1.08 : rapidEnglish ? 0.98 : 1)
                    .offset(x: rapidEnglish ? 0.625 : classicEnglish ? -0.375 : 0,
                            y: language == .ja && !classicJapanese ? -0.5 : serviceY)
                    .padding(.horizontal, 5)
                    // The classic Rapid panel ends two points earlier than Local.
                    .frame(width: rapid ? 75 : 77, height: rapid ? 24 : 25)
                    .shadow(color: .black.opacity(0.3), radius: 0.8, x: 0.5, y: 0.8)
                    .background(LinearGradient(stops: rapid ? [
                        .init(color: Color(hex: "#56BFFF"), location: 0),
                        .init(color: Color(hex: "#0079D9"), location: 0.46),
                        .init(color: Color(hex: "#4AA9FF"), location: 1)
                    ] : [
                        .init(color: Color(hex: "#4BEAE4"), location: 0),
                        .init(color: Color(hex: "#76F6ED"), location: 0.34),
                        .init(color: Color(hex: "#15BEBD"), location: 0.42),
                        .init(color: Color(hex: "#0DB4BE"), location: 0.7),
                        .init(color: Color(hex: "#52DAE5"), location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white, lineWidth: 1))
                    .padding(.top, rapid ? 1 : 0)
                // R06 has a narrow blue insert with a fine black gap
                // between its white rim and the destination panel.
                let chevron = LCDPositionArrow(left: false, moving: true, depth: rapid ? 0.59 : 0.63)
                chevron.fill(accent)
                    .frame(width: 11, height: rapid ? 24 : 25)
                    .overlay(chevron.stroke(.white, lineWidth: 0.65))
                    .padding(.top, rapid ? 1 : 0)
                    .offset(x: classic ? 0.5 : 0.75)
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    if language == .ja {
                        if destination.count <= 3 {
                            Text(verbatim: destination)
                                .tracking(classic && destination.count == 2 ? 31 : 11)
                                .padding(.trailing, classic && destination.count == 2 ? -30 : -10)
                                .font(LCDFont.gothic(size: 15, weight: .bold))
                        } else {
                            LCDMapLabel(text: destination, font: LCDFont.gothic(size: 14, weight: .semibold))
                                .frame(maxWidth: CGFloat(destination.count) * 14)
                                .alignmentGuide(.lastTextBaseline) { $0.height / 2 + 6 }
                        }
                        Text(verbatim: change == nil ? "行" : "まで").font(LCDFont.gothic(size: 11, weight: .bold))
                            .padding(.leading, 1.5)
                    } else if classicEnglish {
                        // The Rapid panel uses lighter, slightly wider lettering than Local.
                        let weight: Font.Weight = rapid ? .medium : .bold
                        let prefix = Text(verbatim: change == nil ? "for " : "to ")
                            .font(LCDFont.latin(size: 12, weight: weight))
                            .kerning(0.25)
                        let target = change.map { stationName($0, language) } ?? destinationText
                        let title = Text(verbatim: target)
                            .font(LCDFont.latin(size: 14.5, weight: weight))
                            .kerning(rapid ? 0.25 : 0.2)
                        Canvas { context, size in
                            let label = context.resolve(Text("\(prefix)\(title)").foregroundColor(.black))
                            let width = label.measure(in: CGSize(width: 4096, height: 32)).width
                            context.translateBy(x: size.width / 2 - (rapid ? 0.375 : 1.25), y: size.height / 2 + (rapid ? 1 : 2))
                            context.scaleBy(x: min(rapid ? 1.024 : 1, size.width / max(1, width)), y: 1)
                            context.draw(label, at: .zero)
                        }
                        .accessibilityLabel(Text("\(prefix)\(title)"))
                    } else {
                        let label = change.map { language.changeLabel(stationName($0, language)) }
                            ?? language.destinationLabel(destinationText)
                        LCDMapLabel(text: label, font: LCDFont.gothic(size: 15, weight: .bold))
                    }
                }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 11)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RinkaiDestination(notchInset: classic ? -1 : 0).fill(.white))
                    .padding(.top, rapid ? 1 : 0)
                    .padding(.leading, classic ? -3.5 : -5)
            }
            .frame(height: 25)
            .padding(.horizontal, classic ? 0 : 2)
            .padding(.bottom, 2)
            VStack(spacing: 0) {
                // The rule crosses the left gutter and meets the map. R06
                // has a wider blue center with short, dark shoulders.
                Rectangle().fill(.white).frame(height: 1)
                    .padding(.leading, classic ? -3.5 : -2.5)
                    .padding(.trailing, -1)
                    .offset(y: classic ? -2.0 / 3 : 0)
                LinearGradient(stops: dividerStops, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 3)
                    .offset(y: classic ? 0 : 1)
            }
            .offset(y: rapid ? 4.0 / 3 : 0)
            if classic {
                HStack(spacing: 1) {
                    LCDMapLabel(text: label, font: language.isLatin
                                ? LCDFont.latin(size: 7.75, weight: .medium) : LCDFont.gothic(size: classicJapanese ? 11.25 : 10.5, weight: .heavy),
                                color: .white, tracking: stoppedEnglish ? -0.28 : 0, anchor: .leading)
                        .frame(width: 49, height: 12)
                        .scaleEffect(x: stoppedEnglish ? 1.015 : 1, y: 1)
                        .offset(x: stoppedEnglish ? -5.92 : classicEnglish ? -5.75 : classicJapanese ? -2.5 : 0)
                        .frame(maxHeight: .infinity, alignment: .top)
                    Group {
                        if classicEnglish {
                            classicEnglishName(name)
                        } else {
                            LCDMapLabel(text: name, font: language.isLatin
                                        ? LCDFont.latin(size: 37, weight: .bold) : LCDFont.gothic(size: 35, weight: classicJapanese ? nameWeight : .heavy),
                                        color: .white, tracking: spaced ? 26 : 0)
                        }
                    }
                        .padding(.leading, spaced ? 26 : 0)
                        // Widen the short names after fitting so tracking
                        // does not squeeze the three Nishi-Ōmiya characters.
                        .scaleEffect(x: spaced ? 1.06 : classicEnglish ? 0.978 : 1, y: classicEnglish ? 1.01 : 1)
                        .offset(x: classicEnglish ? 1.1 : 0, y: classicEnglish || classicJapanese ? 0 : -1)
                }
                .padding(.leading, 7)
                .padding(.trailing, 6)
            } else {
                HStack(spacing: 2) {
                    VStack(spacing: 0) {
                        Text(label).font(LCDFont.gothic(size: language == .ja ? 12 : 11, weight: language == .ja ? .black : .heavy))
                            .offset(y: language == .ja ? -1 : 0)
                        if let station, !station.stationCode.isEmpty {
                            if jrSection(station) {
                                jrBadge(isOsaki(station) ? "JA08" : station.stationCode, size: 36)
                            } else {
                                badge(isOsaki(station) ? "R08" : station.stationCode, size: 39)
                            }
                        }
                    }
                    .frame(width: 53)
                    .offset(x: 1.75)
                    LCDMapLabel(text: name,
                                font: language.isLatin ? LCDFont.latin(size: 28, weight: .bold)
                                                       : LCDFont.gothic(size: nameSize, weight: nameWeight),
                                color: .white, tracking: spaced ? 25 : 0, anchor: spaced ? .center : .leading)
                        .padding(.leading, spaced ? 25 : 0)
                        .padding(.trailing, language == .ja ? 0 : 1)
                        .offset(x: spaced ? 2 : -0.5, y: spaced ? 0 : 0.5)
                }
                .foregroundStyle(.white)
                .frame(maxHeight: .infinity)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.19)
    }

    private func map(_ stops: [Station], showsTerminus: Bool, language: TrainLCDLanguage, lit: Bool, stopped: Bool, accent: Color) -> some View {
        let mirrored = orientation == .left
        return Canvas { ctx, size in
            let h = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: mirrored ? size.width - x : x, y: y)
            }
            let heights: [CGFloat] = classic ? [0.78, 0.55, 0.31, 0.13] : [0.775, 0.545, 0.31, 0.135]
            let centers: [CGFloat] = classic ? [21.25, 27.75, 38, 51] : [20.25, 27.5, 37.5, 51]
            let radii: [CGFloat] = classic ? [11.75, 9.25, 7, 5] : [11.75, 9.25, 7.25, 4.75]
            // End both quadratic edges at the last marker before joining them.
            // The Nishi-Ōmiya panel caps the track at Kawagoe, while the
            // through train at Kawagoe continues past the fourth visible stop.
            let terminus = classic && showsTerminus ? stops.indices.last : nil
            let endY = terminus.map { heights[$0] * h } ?? 0
            func edge(_ start: CGFloat, _ cx: CGFloat, _ cy: CGFloat, _ end: CGFloat) -> (control: CGPoint, tip: CGPoint) {
                // Solve the quadratic for y, then subdivide at that parameter.
                let t = (h - endY) / (h - cy + sqrt(cy * cy + (h - 2 * cy) * endY))
                let controlX = start + t * (cx - start)
                let tipX = controlX + t * (cx + t * (end - cx) - controlX)
                return (point(controlX, h + t * (cy - h)), point(tipX, endY))
            }
            // The unnumbered strip leaves a small inset at the base.
            // Its inner edge turns more sharply between the middle stops.
            let base: CGFloat = classic ? 1.5 : 0.5
            let farCap = terminus == centers.count - 1
            let outer = edge(base, farCap ? 14.75 : 16, 24, 61.5)
            let inner = classic ? edge(33.5, farCap ? 32.5 : 33.5, 27.5, 70.5) : edge(33.5, 35, 30, 70.5)
            // The full classic strip narrows more quickly near the far stops.
            // Convert its quadratic to a cubic so the two shoulders can move
            // independently without moving the cap or either foot.
            func rail(_ path: inout Path, from start: CGPoint, to end: CGPoint, control: CGPoint,
                      startShift: CGFloat, endShift: CGFloat) {
                guard classic && stops.count == 4 else {
                    path.addQuadCurve(to: end, control: control)
                    return
                }
                func handle(_ anchor: CGPoint, _ shift: CGFloat) -> CGPoint {
                    CGPoint(x: (anchor.x + 2 * control.x) / 3 + (mirrored ? -shift : shift),
                            y: (anchor.y + 2 * control.y) / 3)
                }
                path.addCurve(to: end, control1: handle(start, startShift), control2: handle(end, endShift))
            }
            var track = Path()
            track.move(to: point(base, h))
            rail(&track, from: point(base, h), to: outer.tip, control: outer.control,
                 startShift: 1.4, endShift: farCap ? -0.5 : 0.5)
            if farCap, let terminus {
                // At the vanishing end the far cap follows the slant of the
                // rails. Its right shoulder projects past the station oval.
                let x = centers[terminus]
                track.addCurve(to: point(x + 8, endY - 2),
                               control1: point(x - 2, endY - 5.5),
                               control2: point(x + 5, endY - 5))
                track.addLine(to: inner.tip)
            } else if let terminus {
                track.addQuadCurve(to: inner.tip, control: point(centers[terminus], endY - radii[terminus] * 1.7))
            } else {
                track.addLine(to: inner.tip)
            }
            rail(&track, from: inner.tip, to: point(33.5, h), control: inner.control,
                 startShift: farCap ? -2.25 : -2.75, endShift: 2)
            track.closeSubpath()
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: Self.blue.opacity(0.24), radius: 1.4, x: mirrored ? -2 : 2))
                if itinerary != nil {
                    layer.clip(to: track)
                    for run in LCDBandSegments.runs(stops, on: journey, fallback: accent) {
                        let bottom = run.range.lowerBound == 0 ? h : heights[run.range.lowerBound - 1] * h
                        let top = run.range.upperBound == stops.count - 1 ? 0 : heights[run.range.upperBound] * h
                        layer.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)), with: .color(run.color))
                    }
                    return
                }
                if classic {
                    layer.fill(track, with: .color(accent))
                    return
                }
                layer.fill(track, with: .linearGradient(Gradient(stops: [
                    .init(color: Color(hex: "#A3B9FF"), location: 0),
                    .init(color: Color(hex: "#5980FD"), location: 0.2),
                    .init(color: Color(hex: "#2C2DED"), location: 0.41)
                ]), startPoint: point(0, 0), endPoint: point(0, h)))
            }
            for (i, station) in stops.enumerated() {
                let y = h * heights[i]
                let x = centers[i]
                let center = point(x, y)
                let radius = radii[i]
                let ry = radius * (classic && stopped && i == 0 ? 0.36 : 0.41)
                let dot = CGRect(x: center.x - radius, y: y - ry, width: 2 * radius, height: 2 * ry)
                let ellipse = Path(ellipseIn: dot)
                if classic && i == 0 && stopped {
                    ctx.fill(ellipse, with: .color(Color(hex: "#FF5141")))
                    ctx.stroke(ellipse, with: .color(.white), lineWidth: 0.8)
                } else {
                    ctx.fill(ellipse, with: .color(i == 0 && lit ? Color(hex: "#FFFB7D") : .white))
                    ctx.stroke(ellipse, with: .color(Color(hex: "#20215E")), lineWidth: 0.65)
                    if i == 0 && lit {
                        var marker = Path()
                        // The foot follows the near edge of the curved track.
                        // On the numbered map the shoulders spread out below
                        // the oval, with the inside shoulder two points lower.
                        marker.move(to: point(x - (classic ? 16.75 : 17.25), h - (classic ? 2.35 : 2.1)))
                        marker.addLine(to: point(x - (classic ? 14.25 : 14.75), y + (classic ? 10.75 : 10.25)))
                        marker.addLine(to: point(x - (classic ? 1 : 0.75), y + (classic ? 5.5 : 5.25)))
                        marker.addLine(to: point(x + (classic ? 9.75 : 10), y + (classic ? 13.25 : 12.25)))
                        marker.addLine(to: point(x + (classic ? 8.75 : 9.25), h - (classic ? 1.95 : 1.6)))
                        marker.closeSubpath()
                        // The onboard Shinagawa Seaside frame shows a darker
                        // band just right of the tip. Mirror it with the pointer.
                        ctx.fill(marker, with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color(hex: "#FF7659"), location: 0.26),
                                .init(color: Color(hex: "#F55B44"), location: 0.54),
                                .init(color: Color(hex: "#CF432F"), location: 0.69),
                                .init(color: Color(hex: "#FD664F"), location: 0.83),
                                .init(color: Color(hex: "#FE7359"), location: 0.94)
                            ]),
                            startPoint: point(x - 16.75, h - 3), endPoint: point(x + 9, h)))
                        ctx.stroke(marker, with: .color(.white), lineWidth: 0.85)
                    }
                }
                let labelX = CGFloat(classic ? [55, 58, 66, 73.5][i] : [55, 58, 66, 74][i])
                let labelY = y + CGFloat(classic ? [5, 5, 4.75, 1.25][i] : [5.25, 6.5, 5.5, 1.25][i])
                // The foreground rule sits farther below the larger, bold stop name.
                // Leave room for descenders in names such as Tokyo Teleport.
                let ruleOffset: CGFloat = language == .ja ? [10.5, 7, 6.75, 6.5][i] : [10.5, 9, 9, 9][i]
                let ruleY = labelY + ruleOffset - (classic && i == 0 ? 1.5 : 0)
                var leader = Path()
                leader.move(to: point(x + radius * 0.92, y + radius * 0.17))
                leader.addLine(to: point(labelX, ruleY))
                // Fixed staggered endpoints in the four-stop photograph.
                // A long name can extend beyond its rule.
                let end = size.width - CGFloat([58, 52, 44, 36][i])
                leader.addLine(to: point(end, ruleY))
                ctx.stroke(leader, with: .color(classic ? Color(hex: "#647797") : .gray.opacity(0.6)),
                           lineWidth: classic ? 0.4 : 0.7)
                // Keep the code and name in separate columns, even on a long through route.
                let fontSize = CGFloat([14, 12, 12, 11.5][i])
                let code = classic ? "" : isOsaki(station) ? (jrSection(station) ? "JA08" : "R08") : station.stationCode
                // JA08 takes an extra character cell on the through-service map.
                let codeWidth: CGFloat = code.isEmpty ? 0 : fontSize * (code.count > 3 ? 2.7 : 2.13)
                let available = size.width - labelX - 9
                // On the unnumbered map reflect the rule and its text inset together.
                // Anchor the label at the elbow so the glyphs stay upright.
                let alignRight = classic && mirrored
                func draw(_ value: String, x: CGFloat, width: CGFloat, font: Font, tracking: CGFloat = 0, dy: CGFloat = 0) {
                    let label = ctx.resolve(Text(verbatim: value).font(font).kerning(tracking).foregroundColor(.black))
                    let natural = label.measure(in: CGSize(width: 4096, height: 22)).width
                    ctx.drawLayer { layer in
                        layer.translateBy(x: alignRight ? size.width - x : x, y: labelY + dy)
                        layer.scaleBy(x: min(1, width / max(1, natural)), y: 1)
                        // Kerning includes a final blank advance. Keep it away
                        // from the elbow when anchoring at the trailing edge.
                        let origin = CGPoint(x: alignRight ? tracking : 0, y: 0)
                        layer.draw(label, at: origin, anchor: alignRight ? .trailing : .leading)
                    }
                }
                // The three distant Japanese rows use a tighter character pitch.
                let name = stationName(station, language)
                if classic {
                    // Preserve a 15⅔-point pitch for three-character names in
                    // all three distant rows as the track narrows.
                    let classicSize: CGFloat = i == 0 ? 14 : 11.5
                    let spacing: CGFloat = name.count == 2 ? (i == 0 ? 10 : 8)
                        : name.count == 3 ? (i == 0 ? 4.75 : 4.16) : 0
                    let padding: CGFloat = i == 0 ? (name.count == 2 ? 10 : 9) : i == 3 ? 14 : 13.5
                    draw(name, x: labelX + padding, width: available - padding,
                         font: LCDFont.fixedGothic(size: classicSize, weight: .bold), tracking: spacing)
                    continue
                }
                let nameWidth = language == .ja && i > 0 ? CGFloat(name.count) * 11.5 : available
                // Shinagawa Seaside uses the same stroke weight on the first
                // three rows. Only the farthest stop drops to a lighter face.
                let font: Font
                if language == .ja {
                    font = LCDFont.fixedGothic(size: fontSize, weight: i == 3 ? .semibold : .bold)
                } else if language.isLatin {
                    font = LCDFont.latin(size: fontSize, weight: i == 0 ? .bold : .regular)
                } else {
                    font = LCDFont.gothic(size: fontSize, weight: i == 0 ? .heavy : i == 3 ? .medium : .bold)
                }
                let limit = min(nameWidth, available - codeWidth)
                // Keep the code first in either direction. A long row can start
                // beyond the rule, but must finish before the diagonal segment.
                var origin = labelX
                if mirrored {
                    let label = ctx.resolve(Text(verbatim: name).font(font).kerning(0))
                    let natural = label.measure(in: CGSize(width: 4096, height: 22)).width
                    let rowWidth = codeWidth + min(natural, limit)
                    origin = size.width - max(end, labelX + rowWidth)
                }
                if codeWidth > 0 {
                    draw(code, x: origin, width: codeWidth - fontSize * 0.25,
                         font: LCDFont.latin(size: fontSize, weight: i == 0 ? .bold : .regular),
                         tracking: i == 0 ? 0.35 : 0.75)
                }
                // Align the larger Japanese row just below the code baseline.
                let inset: CGFloat = language == .ja && i == 3 ? 0.75 : 0
                let dy: CGFloat = language == .ja ? (i == 0 ? 0.5 : -0.25) : 0
                draw(name, x: origin + codeWidth + inset, width: limit - inset, font: font, dy: dy)
            }
        }
        .background(LinearGradient(colors: [.white, Color(hex: "#ECF0FC")],
                                   startPoint: .top, endPoint: .bottom))
    }
}

private struct RinkaiDestination: Shape {
    let notchInset: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: notchInset, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX - 7, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - 7, y: rect.maxY))
        path.addLine(to: CGPoint(x: notchInset, y: rect.maxY))
        path.addLine(to: CGPoint(x: 7 + notchInset, y: rect.midY))
        path.closeSubpath()
        return path
    }
}
