import SwiftUI
import UIKit
import Backbone

// MARK: - Shinkansen Ticker View

/// JR East E5 passenger information window, excluding the adjacent seat sign.
struct ShinkansenTickerView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    @AppStorage(LCDLanguageRotation.storageKey) private var languagesRaw = ""
    @Environment(\.motionReduced) private var reduceMotion

    private static let designWidth: CGFloat = 360
    // The E5 window has a narrow rim around a 192 × 32 display.
    // Keep the pitch square as the rim changes.
    private static let rimX: CGFloat = 3
    private static let rimY: CGFloat = 2
    private static let designHeight = (designWidth - 2 * rimX) * 32 / columns + 2 * rimY
    private static let smallSpeed: Double = 192 / 3.2
    private static let white = Color(hex: "#EBEDFF")
    private static let serviceGreen = Color(hex: "#38DAB1")
    private static let red = Color(hex: "#FF4438")

    // JR East's cool white LEDs have a violet fringe. Tint the diffuse
    // light separately so the dot centers retain their original colors.
    private static func drawStrip(_ image: Image, in ctx: GraphicsContext, rect: CGRect, pitch: CGFloat) {
        ctx.drawLayer { glow in
            glow.addFilter(.blur(radius: pitch * 0.85))
            glow.addFilter(.colorMultiply(Color(hex: "#9B90FF")))
            glow.opacity = 0.68
            glow.draw(image, in: rect)
        }
        ctx.draw(image, in: rect)
    }

    private struct Segment {
        let text: String
        let color: Color
        let phrases: [String]

        // Scrolling uses the complete message. Static pages may break at
        // phrase boundaries without splitting a station name or its macrons.
        init(_ phrases: String..., color: Color) {
            self.phrases = phrases
            self.text = phrases.joined()
            self.color = color
        }
    }

    var body: some View {
        Self.panel(window)
    }

    private static func panel(_ window: some View) -> some View {
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            window
                .padding(.horizontal, Self.rimX)
                .padding(.vertical, Self.rimY)
                .frame(width: Self.designWidth, height: Self.designHeight)
                .background(Color(hex: "#252326"))
                .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(Self.designWidth / Self.designHeight, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    // A 192 × 32 dot window. After departure, one line of 24-dot type
    // occupies the middle of the panel. Stops and arrivals use two 16-dot rows.
    private static let columns: CGFloat = 192
    private static let largeSpeed: CGFloat = 192 / 2.2

    private struct LargeLine {
        let image: Image
        let width: CGFloat

        private static let font = UIFont(name: "HiraMinProN-W3", size: 24) ?? UIFont.systemFont(ofSize: 22)

        // The E5's fixed 次は legend occupies two 24 × 24 cells. Its
        // diagonal and long lower strokes differ from typeset Mincho.
        private static let nextPrompt: [[UInt32]] = [[
            0x000c00, 0x000e00, 0x200c00, 0x188c00, 0x0c9800, 0x0d1800,
            0x013004, 0x023ffe, 0x026306, 0x04630c, 0x04c318, 0x098310,
            0x090680, 0x180680, 0x7806c0, 0x380c40, 0x180c60, 0x181830,
            0x181838, 0x18301c, 0x18600e, 0x006007, 0x01c002, 0x070000
        ], [
            0x000000, 0x000380, 0x300180, 0x180180, 0x180180, 0x180180,
            0x1881fc, 0x18fffc, 0x187f80, 0x180180, 0x300180, 0x300180,
            0x300180, 0x300180, 0x320180, 0x320180, 0x343fc0, 0x3c61f0,
            0x3c41bc, 0x18618e, 0x183f86, 0x181f00, 0x000000, 0x000000
        ]]

        // The fixed E5 station display uses full 24-dot cells. Keep the
        // stepped strokes from the Kōriyama panel in other short names too.
        private static let stationGlyphs: [Character: [UInt32]] = [
            "郡": [
                0x000000, 0x006106, 0x7ff1ff, 0x0c6186, 0x0c618c, 0x0c6d8c,
                0xfffd88, 0x0c6198, 0x0c6190, 0x0c6190, 0x7fe198, 0x18618c,
                0x180186, 0x303186, 0x3ff983, 0x783183, 0x583183, 0xd83187,
                0x9831be, 0x98318c, 0x183180, 0x1ff180, 0x183180, 0x183180
            ],
            "山": [
                0x000000, 0x000000, 0x001c00, 0x001800, 0x001800, 0x001800,
                0x38180e, 0x30180c, 0x30180c, 0x30180c, 0x30180c, 0x30180c,
                0x30180c, 0x30180c, 0x30180c, 0x30180c, 0x30180c, 0x30180c,
                0x30180c, 0x30180c, 0x3ffffc, 0x30000c, 0x30000c, 0x30000c
            ]
        ]

        // Full-height strokes from the E5 scrolling 七戸十和田 announcement.
        private static let scrollingGlyphs: [Character: [UInt32]] = [
            "次": nextPrompt[0],
            "は": nextPrompt[1],
            "で": [
                0x000000, 0x000000, 0x000018, 0x0001fe, 0x000ffe, 0x407f00,
                0x63e300, 0x7e060c, 0x380c06, 0x001830, 0x003018, 0x00300c,
                0x006000, 0x006000, 0x006000, 0x006000, 0x006000, 0x003000,
                0x003800, 0x001e00, 0x000ffc, 0x0003fc, 0x000000, 0x000000
            ],
            "七": [
                0x000000, 0x00f000, 0x00c000, 0x00c000, 0x00c000, 0x00c01f,
                0x00c0fc, 0x00c7e0, 0x00ff00, 0x01f800, 0x0fc000, 0x7ec000,
                0xf0c000, 0x00c000, 0x00c000, 0x00c010, 0x00c010, 0x00c010,
                0x00c010, 0x00c010, 0x00c018, 0x00fffc, 0x007ff8, 0x000000
            ],
            "戸": [
                0x000004, 0x00000e, 0x3fffff, 0x000000, 0x000000, 0x000008,
                0x06001c, 0x07fffe, 0x060018, 0x060018, 0x060018, 0x060018,
                0x060018, 0x07fff8, 0x060018, 0x060018, 0x060000, 0x060000,
                0x0c0000, 0x0c0000, 0x180000, 0x300000, 0x600000, 0xc00000
            ],
            "十": [
                0x001c00, 0x001800, 0x001800, 0x001800, 0x001800, 0x001800,
                0x001800, 0x001808, 0x00181c, 0x7ffffe, 0x7fffff, 0x001800,
                0x001800, 0x001800, 0x001800, 0x001800, 0x001800, 0x001800,
                0x001800, 0x001800, 0x001800, 0x001800, 0x001800, 0x001800
            ],
            "和": [
                0x000c00, 0x003e00, 0x01f000, 0x7b0002, 0x0303ff, 0x030303,
                0x031303, 0x033b03, 0x7fff03, 0x030303, 0x078303, 0x07c303,
                0x0f6303, 0x0f3303, 0x1b1303, 0x331303, 0x630303, 0xc303ff,
                0x0303ff, 0x030303, 0x030303, 0x030300, 0x030000, 0x030000
            ],
            "田": [
                0x000000, 0x300006, 0x3fffff, 0x301806, 0x301806, 0x301806,
                0x301806, 0x301806, 0x301806, 0x301806, 0x3ffffe, 0x3ffffe,
                0x301806, 0x301806, 0x301806, 0x301806, 0x301806, 0x301806,
                0x301806, 0x3ffffe, 0x3ffffe, 0x300006, 0x300006, 0x000000
            ]
        ]

        static func measure(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }

        init(_ segments: [Segment], nextStation: String? = nil, fitted: Bool = false, japaneseScroll: Bool = false) {
            // The E5 scrolling Mincho strokes must survive binary sampling
            // at 24 dots. Keep the lighter face for the romanized line.
            let font = japaneseScroll ? (UIFont(name: "HiraMinProN-W6", size: 24) ?? Self.font) : Self.font
            let string = NSMutableAttributedString()
            for segment in segments {
                string.append(NSAttributedString(string: segment.text, attributes: [
                    .font: font, .foregroundColor: UIColor(segment.color),
                    .kern: fitted && segment.text.allSatisfy(\.isASCII) ? 1 : 0
                ]))
            }
            let naturalWidth = max(1, ceil(string.size().width))
            let width = nextStation != nil ? ShinkansenTickerView.columns
                : fitted ? min(naturalWidth, ShinkansenTickerView.columns) : naturalWidth
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let raster = UIGraphicsImageRenderer(size: CGSize(width: width, height: 24), format: format)
                .image { renderer in
                    let context = renderer.cgContext
                    context.setShouldSmoothFonts(false)
                    // Each element in the 24-dot strip drives one LED. Keep
                    // fractional coverage only for horizontally fitted text.
                    context.setShouldAntialias(fitted && naturalWidth > width)
                    let y = 21 - font.ascender
                    func drawCell(_ glyph: [UInt32], at origin: Int) {
                        for (row, bits) in glyph.enumerated() {
                            for bit in 0..<24 where bits & (1 << bit) != 0 {
                                renderer.fill(CGRect(x: origin + 23 - bit, y: row, width: 1, height: 1))
                            }
                        }
                    }
                    if let name = nextStation {
                        // The two-cell prompt is followed by a four-cell name
                        // field with one empty cell on either side.
                        let attributes: [NSAttributedString.Key: Any] = [
                            .font: font, .foregroundColor: UIColor(ShinkansenTickerView.white)
                        ]
                        UIColor(ShinkansenTickerView.white).setFill()
                        let stacked = name.count > 6
                        if stacked {
                            let small = UIFont(name: "HiraMinProN-W6", size: 12) ?? UIFont.systemFont(ofSize: 12)
                            let prompt: [NSAttributedString.Key: Any] = [
                                .font: small, .foregroundColor: UIColor(ShinkansenTickerView.white)
                            ]
                            ("次" as NSString).draw(at: CGPoint(x: 1, y: 10 - small.ascender), withAttributes: prompt)
                            ("は" as NSString).draw(at: CGPoint(x: 10, y: 22 - small.ascender), withAttributes: prompt)
                        } else {
                            for (cell, glyph) in Self.nextPrompt.enumerated() {
                                drawCell(glyph, at: cell * 24)
                            }
                        }
                        if (2...4).contains(name.count) {
                            for (i, c) in name.enumerated() {
                                let x = 72 + CGFloat(i) * 72 / CGFloat(name.count - 1)
                                if let glyph = Self.stationGlyphs[c] {
                                    drawCell(glyph, at: Int(x))
                                } else {
                                    (String(c) as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attributes)
                                }
                            }
                        } else {
                            let text = NSAttributedString(string: name, attributes: attributes)
                            let w = max(1, text.size().width)
                            let scale = min(1, (stacked ? 168 : 144) / w)
                            context.translateBy(x: (stacked ? 108 : 120) - w * scale / 2, y: 0)
                            context.scaleBy(x: scale, y: 1)
                            text.draw(at: CGPoint(x: 0, y: y))
                        }
                    } else {
                        // Fit before sampling to keep each lit column on the
                        // 192-dot grid, including long romanized names.
                        let line = CTLineCreateWithAttributedString(string)
                        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                        guard !ink.isEmpty else { return }
                        let scale = min(1, 23 / ink.height)
                        let baseline = min(23.5 + ink.minY * scale, max(21, 0.5 + ink.maxY * scale))
                        context.saveGState()
                        context.translateBy(x: 0, y: baseline)
                        context.scaleBy(x: width / naturalWidth, y: -scale)
                        CTLineDraw(line, context)
                        context.restoreGState()
                        if japaneseScroll {
                            // Keep the original Core Text advances and segment colors.
                            var index = 0
                            for character in string.string {
                                defer { index += character.utf16.count }
                                guard let glyph = Self.scrollingGlyphs[character] ?? Self.stationGlyphs[character],
                                      let color = string.attribute(.foregroundColor, at: index, effectiveRange: nil) as? UIColor
                                else { continue }
                                let x = CTLineGetOffsetForStringIndex(line, index, nil).rounded()
                                context.clear(CGRect(x: x, y: 0, width: 24, height: 24))
                                color.setFill()
                                drawCell(glyph, at: Int(x))
                            }
                        }
                    }
                }
            self.width = width
            image = Image(uiImage: raster).interpolation(.none)
        }

        func draw(in ctx: GraphicsContext, size: CGSize, x: CGFloat) {
            let pitch = size.height / 32
            let rect = CGRect(x: x * pitch, y: 4 * pitch, width: width * pitch, height: 24 * pitch)
            ShinkansenTickerView.drawStrip(image, in: ctx, rect: rect, pitch: pitch)
        }
    }

    @ViewBuilder private var window: some View {
        if state.status == .suspended {
            // Do not announce a departure, an opening door or a delay
            // estimate while this train's service is suspended.
            let languages = LCDLanguageRotation.tickerLanguages(raw: languagesRaw)
            let japanese = LargeLine([Segment("運転見合わせ", color: Self.red)], fitted: true)
            let english = LargeLine([Segment("Service suspended", color: Self.red)], fitted: true)
            LCDTimeline(every: 0.5) { context in
                let language = LCDLanguageRotation.current(at: context.date, reduceMotion: context.reduceMotion,
                                                           languages: languages)
                let useEnglish = language == .en
                let line = useEnglish ? english : japanese
                Canvas { ctx, size in
                    let bounds = CGRect(origin: .zero, size: size)
                    ctx.fill(Path(bounds), with: .color(Color(hex: "#101017")))
                    line.draw(in: ctx, size: size, x: ((Self.columns - line.width) / 2).rounded())
                    ctx.draw(Self.dotMask, in: bounds)
                }
                .accessibilityLabel(Text(verbatim: useEnglish ? "Service suspended" : "運転見合わせ"))
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
        } else {
            serviceWindow
        }
    }

    private var serviceWindow: some View {
        let service = namedService
        let stops = journey.remainingServiceCalls(from: state)
        let station = stops.first ?? headlineStation
        let following = stops.dropFirst().first
        let languages = LCDLanguageRotation.tickerLanguages(raw: languagesRaw)
        let showEnglish = languages.contains(.en)
        let showJapanese = languages.contains(.ja)
        let messages = travelMessages(service: service, station: station)
        let runs = (showJapanese ? [messages.ja] : []) + (showEnglish ? [messages.en] : [])
        // Pre-render before entering the animation closure. Moving the strip
        // by whole pixels keeps the same dots lit across successive frames.
        let scrolling = reduceMotion ? [] : runs.enumerated().map { index, segments in
            LargeLine(segments, japaneseScroll: showJapanese && index == 0)
        }
        let next = LargeLine([], nextStation: station?.name ?? "")
        let english = LargeLine([Segment(station.map { TrainLCDLanguage.en.name($0) } ?? "", color: Self.white)], fitted: true)
        let holds = (showJapanese ? [next] : []) + (showEnglish ? [english] : [])
        let stationary = reduceMotion ? runs.flatMap { travelPages($0) } + holds : []
        // Crossing a skipped platform must not restart the scrolling message.
        let timetable = journey.service.timetable
        let remaining = journey.upcomingTimetable(from: state)
        let call = remaining.indices.first
        // Some timetables give only one time per stop. Anchor the message
        // to that stop even when only the other timestamp is available.
        let previous = call.flatMap { $0 > 0 ? timetable[$0 - 1] : nil }
        let departure = previous?.departureSeconds() ?? previous?.arrivalSeconds()
        let arrival = call.flatMap { index in
            let stop = timetable[index]
            if let arrival = stop.arrivalSeconds() { return arrival }
            // At the origin the train can already be boarding before departure.
            return index == 0 ? nil : stop.departureSeconds()
        }
        let terminal = journey.isServiceTerminus(stationId: station?.id)
            && (call == nil || call == timetable.indices.last)
        let entry = arrival.map { journey.serviceDay.date(atRailSeconds: $0 + state.delayMinutes * 60) }
        let start = departure.map { journey.serviceDay.date(atRailSeconds: $0 + state.delayMinutes * 60) }
            ?? journey.startedAt
        let side: PlatformGuide.DoorSide? = call.flatMap { index in
            let stop = timetable[index]
            if let side = stop.arrivalDoorSide { return side }
            guard !terminal, !journey.transferStationIds.contains(stop.stationId),
                  !journey.line.isCustom, index > 0,
                  let line = StaticTrainData.line(containingStationId: stop.stationId, on: journey.serviceDay.midday),
                  journey.line.id.split(separator: "+").contains(Substring(line.id)),
                  let ascending = line.arrivalAscends(
                    from: timetable[index - 1].stationId, to: stop.stationId,
                    incomingLine: StaticTrainData.line(containingStationId: timetable[index - 1].stationId,
                                                       on: journey.serviceDay.midday))
            else { return nil }
            return line.doorSide(for: stop, ascending: ascending, calendar: journey.serviceDay.scheduleCalendar,
                                 service: journey.service)
        }
        // A shortened transfer leg or an unresolved station must never
        // appear to be the complete list of stops before the terminus.
        let complete = state.currentStationIndex != nil && journey.hasSchedule
            && remaining.count == stops.count && journey.isServiceTerminus(stationId: stops.last?.id)
        let intermediate: ArraySlice<Station> = complete ? stops.dropFirst().dropLast() : []
        let arrivals = station.map {
            arrivalRows(station: $0, following: following, terminal: terminal,
                        service: service, intermediate: intermediate, atOrigin: call == 0,
                        side: side, japanese: showJapanese, english: showEnglish)
        }
        // The two strips move at 60 and about 87 columns per second.
        // Allow every display refresh while keeping the raster on whole dots.
        return LCDTimeline(animationInterval: 1.0 / 120.0) { context in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "#101017")))
                guard let station else { return }
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: station)
                let row = CGSize(width: size.width, height: size.height / 2)
                let baseline = phase == .approaching ? entry?.addingTimeInterval(-Double(LCDPhase.approachSeconds)) : entry
                let anchor = phase == .next ? start : (baseline ?? journey.startedAt)
                let elapsed = max(0, context.date.timeIntervalSince(anchor > context.date ? journey.startedAt : anchor))
                if phase == .next {
                    if !stationary.isEmpty {
                        let index = Int(elapsed / LCDTextPaging.pageSeconds) % stationary.count
                        let line = stationary[index]
                        line.draw(in: ctx, size: size, x: ((Self.columns - line.width) / 2).rounded())
                    } else {
                        let hold = LCDLanguageRotation.flipSeconds
                        let duration = scrolling.reduce(0.0) { $0 + ($1.width + Self.columns) / Self.largeSpeed }
                        let cycle = duration + hold * Double(runs.count)
                        var time = elapsed.truncatingRemainder(dividingBy: cycle)
                        if time < duration {
                            for line in scrolling {
                                let length = (line.width + Self.columns) / Self.largeSpeed
                                if time < length {
                                    line.draw(in: ctx, size: size, x: Self.columns - floor(time * Self.largeSpeed))
                                    break
                                }
                                time -= length
                            }
                        } else {
                            let en = !showJapanese || (showEnglish && time >= duration + hold)
                            let line = en ? english : next
                            line.draw(in: ctx, size: size, x: ((Self.columns - line.width) / 2).rounded())
                        }
                    }
                } else {
                    guard let arrivals else { return }
                    let frames = phase == .dwelling ? arrivals.stopped : arrivals.approaching
                    Self.draw(frames, elapsed: elapsed, in: ctx, row: row)
                }
                ctx.draw(Self.dotMask, in: CGRect(origin: .zero, size: size))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
    }

    private static func draw(_ frames: [ArrivalFrame], elapsed: TimeInterval, in ctx: GraphicsContext, row: CGSize) {
        var time = elapsed.truncatingRemainder(dividingBy: frames.reduce(0) { $0 + $1.duration })
        for frame in frames {
            if time < frame.duration {
                frame.top.draw(in: ctx, size: row, y: 0)
                let offset = frame.scrolls ? Self.columns - floor(time * Self.smallSpeed) : 0
                frame.bottom?.draw(in: ctx, size: row, y: row.height, x: offset)
                break
            }
            time -= frame.duration
        }
    }

    private struct WalkKey: Hashable {
        let messages: [WalkStripMessage]
        let reduceMotion: Bool
    }

    @MainActor private static var walkCache: [WalkKey: [ArrivalFrame]] = [:]

    static func walk(_ messages: [WalkStripMessage], clock: LCDTimelineContext) -> some View {
        let frames = walkFrames(messages, reduceMotion: clock.reduceMotion)
        return panel(StripTimeline(clock: clock, scrolling: frames.contains(where: \.scrolls)) { context in
            Canvas { ctx, size in
                let bounds = CGRect(origin: .zero, size: size)
                ctx.fill(Path(bounds), with: .color(Color(hex: "#101017")))
                draw(frames, elapsed: context.date.timeIntervalSinceReferenceDate, in: ctx,
                     row: CGSize(width: size.width, height: size.height / 2))
                ctx.draw(dotMask, in: bounds)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 2)))
    }

    private static func walkFrames(_ messages: [WalkStripMessage], reduceMotion: Bool) -> [ArrivalFrame] {
        let key = WalkKey(messages: messages, reduceMotion: reduceMotion)
        if let cached = walkCache[key] { return cached }
        var frames = [ArrivalFrame]()
        for message in messages {
            let cue = [message.distance, message.turn, message.late ? "!" : ""].filter { !$0.isEmpty }.joined(separator: "  ")
            let top = SmallLine(cue,
                                color: message.late ? red : serviceGreen, arrow: message.arrow)
            func append(_ text: String, color: Color = white, moving: Bool = true) {
                guard !text.isEmpty else { return }
                if moving && SmallLine.measure(text) > columns {
                    if !reduceMotion {
                        let line = SmallLine(text, color: color, scrolling: true)
                        frames.append(ArrivalFrame(top: top, bottom: line, duration: (columns + line.width) / smallSpeed, scrolls: true))
                        return
                    }
                    let pages = LCDTextPaging.pages([.init(text: text, style: 0)], width: columns) { SmallLine.measure($0.text) }
                    for page in pages { append(page.map(\.text).joined(), color: color, moving: false) }
                    return
                }
                frames.append(ArrivalFrame(top: top, bottom: SmallLine(text, color: color), duration: LCDTextPaging.pageSeconds))
            }
            let numbered = [message.stationCode, message.destination].compactMap { $0 }.joined(separator: " ")
            let destination = SmallLine.measure(numbered) <= columns ? numbered : message.destination
            let minuteColumns: CGFloat = message.language == .ja ? 88 : 62
            if SmallLine.measure(destination) + minuteColumns <= columns {
                append(destination + "  " + message.minutes, moving: false)
            } else {
                append(destination)
                append(message.minutes, moving: false)
            }
            if let time = message.time {
                append([time, message.countdown].compactMap { $0 }.joined(separator: "  "), color: message.late ? red : white, moving: false)
            }
            if let instruction = message.instruction { append(instruction) }
        }
        if walkCache.count >= 16 { walkCache.removeAll(keepingCapacity: true) }
        walkCache[key] = frames
        return frames
    }

    // Each row occupies twelve full-width or twenty-four half-width cells.
    // Rasterize at the panel resolution once, including any horizontal fit.
    private struct SmallLine {
        let image: Image
        let width: CGFloat
        private static let font = UIFont(name: "DotGothic16-Regular", size: 16) ?? .systemFont(ofSize: 16)

        private static let latin = UIFont(name: "OvertrainPixel12-Regular", size: 12) ?? font
        private static let latinCharacters = CTFontCopyCharacterSet(latin) as CharacterSet

        // The 16-dot service cells use different digit heights. Nasuno 274
        // has a raised foot on 2 and a short base on 4. Hayabusa 108
        // uses a narrow oval 0 and a flat shoulder on 1.
        private static let serviceDigits: [[UInt16]] = [
            [0x0e0, 0x110, 0x208, 0x208, 0x404, 0x404, 0x404, 0x404, 0x404, 0x404, 0x208, 0x208, 0x110, 0x0e0],
            [0x020, 0x3e0, 0x020, 0x020, 0x020, 0x020, 0x020, 0x020, 0x020, 0x020, 0x020, 0x020, 0x7fe],
            [0x1f0, 0x208, 0x404, 0x604, 0x004, 0x008, 0x010, 0x020, 0x040, 0x080, 0x102, 0x202, 0x7fe],
            [0x3f8, 0x404, 0x802, 0x002, 0x002, 0x004, 0x1f8, 0x004, 0x002, 0x002, 0x802, 0x802, 0x404, 0x3f8],
            [0x008, 0x018, 0x028, 0x048, 0x088, 0x108, 0x208, 0x408, 0xfff, 0x008, 0x008, 0x008, 0x03e],
            [0x7fc, 0x400, 0x400, 0x400, 0x800, 0xbf8, 0xc04, 0x002, 0x002, 0x002, 0x802, 0x802, 0x404, 0x3f8],
            [0x1f8, 0x204, 0x400, 0x800, 0x800, 0x9f8, 0xa04, 0xc02, 0x802, 0x802, 0x802, 0x402, 0x204, 0x1f8],
            [0x7fc, 0x404, 0x404, 0x408, 0x008, 0x010, 0x010, 0x010, 0x020, 0x020, 0x020, 0x040, 0x040, 0x040],
            [0x1f0, 0x208, 0x404, 0x404, 0x404, 0x208, 0x1f0, 0x60c, 0x802, 0x802, 0x802, 0x404, 0x3f8],
            [0x3f0, 0x408, 0x804, 0x802, 0x802, 0x802, 0x806, 0x40a, 0x3f2, 0x002, 0x002, 0x004, 0x408, 0x3f0]
        ]

        // E5 departure strip. Each byte is a row, with bit 6 at the left.
        // The 13-row letters start one dot down, leaving room for macrons
        // above capitals and for the short descenders below the baseline.
        private static let departureCells: [Character: [UInt8]] = [
            // Reconstructed Shin-Aomori and intermediate-stop lettering.
            // Match the baseline and x-height of the visible E5 text.
            "A": [8, 8, 20, 20, 20, 34, 34, 34, 62, 34, 65, 65, 99],
            "H": [119, 34, 34, 34, 34, 34, 62, 34, 34, 34, 34, 34, 119],
            "M": [99, 99, 85, 85, 85, 73, 73, 65, 65, 65, 65, 65, 99],
            "W": [119, 65, 65, 65, 65, 73, 73, 73, 85, 85, 85, 34, 34],
            "c": [0, 0, 0, 0, 29, 35, 65, 64, 64, 64, 65, 34, 28],
            "w": [0, 0, 0, 0, 119, 65, 65, 73, 73, 85, 85, 34, 34],
            "-": [0, 0, 0, 0, 0, 0, 0, 62, 0, 0, 0, 0, 0],

            "I": [127, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 127],
            "S": [29, 35, 65, 65, 32, 16, 14, 1, 1, 65, 65, 98, 92],
            "T": [127, 73, 73, 8, 8, 8, 8, 8, 8, 8, 8, 8, 62],
            "U": [119, 34, 34, 34, 34, 34, 34, 34, 34, 34, 34, 34, 28],
            "Ō": [62, 0, 28, 34, 65, 65, 65, 65, 65, 65, 65, 65, 34, 28],
            "a": [0, 0, 0, 0, 60, 66, 2, 30, 34, 66, 66, 70, 59],
            "b": [96, 32, 32, 32, 44, 50, 33, 33, 33, 33, 33, 50, 44],
            "d": [6, 2, 2, 2, 26, 38, 66, 66, 66, 66, 66, 38, 27],
            "e": [0, 0, 0, 0, 28, 34, 65, 65, 127, 64, 64, 33, 30],
            "f": [14, 17, 17, 16, 126, 16, 16, 16, 16, 16, 16, 16, 124],
            "h": [96, 32, 32, 32, 44, 50, 34, 34, 34, 34, 34, 34, 119],
            "i": [16, 16, 0, 0, 112, 16, 16, 16, 16, 16, 16, 16, 124],
            "k": [96, 32, 32, 32, 39, 34, 36, 40, 48, 40, 36, 34, 119],
            "m": [0, 0, 0, 0, 118, 73, 73, 73, 73, 73, 73, 73, 73],
            "n": [0, 0, 0, 0, 108, 50, 34, 34, 34, 34, 34, 34, 119],
            "o": [0, 0, 0, 0, 28, 34, 65, 65, 65, 65, 65, 34, 28],
            "ō": [0, 62, 0, 0, 28, 34, 65, 65, 65, 65, 65, 34, 28],
            "p": [0, 0, 0, 0, 108, 50, 33, 33, 33, 33, 33, 50, 44, 32, 112],
            "r": [0, 0, 0, 0, 110, 49, 33, 32, 32, 32, 32, 32, 124],
            "s": [0, 0, 0, 0, 29, 35, 33, 32, 30, 1, 33, 49, 46],
            "t": [0, 0, 16, 16, 126, 16, 16, 16, 16, 16, 17, 17, 14],
            "u": [0, 0, 0, 0, 102, 34, 34, 34, 34, 34, 34, 38, 27],
            "y": [0, 0, 0, 0, 119, 34, 34, 20, 20, 20, 8, 8, 8, 16, 96],
            ".": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 48, 48, 48],
            ",": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 48, 48, 16, 16, 32]
        ]

        private static func departureAdvance(_ letter: Character) -> Int {
            switch letter {
            case "i": 6
            case ".", ",": 4
            default: 8
            }
        }

        static func departureWidth(_ text: String) -> CGFloat {
            CGFloat(text.reduce(0) { $0 + departureAdvance($1) })
        }

        // The E5 English service heading uses square cells with slab serifs.
        // Hayate 40 at Shin-Aomori has five-dot feet on the A, spanning
        // 15 columns. The Y has a two-row shoulder before the diagonal.
        private static let serviceCapitals: [Character: [UInt16]] = [
            "A": [0x0080, 0x0140, 0x0140, 0x0220, 0x0220, 0x0410, 0x0410, 0x0410, 0x0ff8, 0x0808, 0x1004, 0x1004, 0x7c1f],
            "B": [0x1ff8, 0x0404, 0x0402, 0x0402, 0x0402, 0x0404, 0x07f8, 0x0404, 0x0402, 0x0402, 0x0402, 0x0404, 0x1ff8],
            "C": [0x01f2, 0x020e, 0x0402, 0x0802, 0x0800, 0x0800, 0x0800, 0x0800, 0x0800, 0x0802, 0x0404, 0x0208, 0x01f0],
            "E": [0x1ffe, 0x0402, 0x0402, 0x0402, 0x0410, 0x0410, 0x07f0, 0x0410, 0x0410, 0x0402, 0x0402, 0x0402, 0x1ffe],
            "G": [0x01f2, 0x020e, 0x0402, 0x0802, 0x0800, 0x0800, 0x083f, 0x0802, 0x0802, 0x0802, 0x0402, 0x020e, 0x01f2],
            "H": [0x1f1f, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x07fc, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x1f1f],
            "I": [0x07fc, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x07fc],
            "K": [0x1f1f, 0x0404, 0x0408, 0x0410, 0x0420, 0x0440, 0x04c0, 0x0520, 0x0610, 0x0408, 0x0404, 0x0402, 0x1f07],
            "M": [0x1c07, 0x0c06, 0x0a0a, 0x0a0a, 0x0912, 0x0912, 0x08a2, 0x08a2, 0x0842, 0x0842, 0x0802, 0x0802, 0x1c07],
            "N": [0x1c1f, 0x0c04, 0x0a04, 0x0904, 0x0884, 0x0844, 0x0824, 0x0814, 0x080c, 0x0804, 0x0804, 0x0804, 0x1c04],
            "O": [0x01f0, 0x0208, 0x0404, 0x0802, 0x0802, 0x0802, 0x0802, 0x0802, 0x0802, 0x0802, 0x0404, 0x0208, 0x01f0],
            "S": [0x03f2, 0x040e, 0x0802, 0x0802, 0x0400, 0x0380, 0x0070, 0x000c, 0x0002, 0x0802, 0x0802, 0x0e04, 0x09f8],
            "T": [0x1fff, 0x1041, 0x1041, 0x1041, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x07f0],
            "U": [0x1f1f, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x0404, 0x0208, 0x01f0],
            "W": [0x1c07, 0x0802, 0x0802, 0x0842, 0x0842, 0x08a2, 0x08a2, 0x0514, 0x0514, 0x0514, 0x0208, 0x0208, 0x0208],
            "Y": [0x1f1f, 0x0404, 0x0404, 0x0208, 0x0110, 0x0110, 0x00a0, 0x0040, 0x0040, 0x0040, 0x0040, 0x0040, 0x03f8],
        ]

        // Fixed service lettering on the E5 and E6. The same kana in
        // the scrolling announcements use the regular dot-matrix face.
        private static let serviceGlyphs: [Character: [UInt16]] = [
            "な": [0x0000, 0x0600, 0x0100, 0x0240, 0x2384, 0x1c02, 0x0401, 0x041a,
                  0x0411, 0x0810, 0x0810, 0x1010, 0x11f0, 0x221c, 0x0112, 0x00e0],
            "す": [0x0180, 0x0080, 0x0080, 0x47fe, 0x3880, 0x0080, 0x0380, 0x0480,
                  0x0840, 0x0840, 0x04c0, 0x0340, 0x0040, 0x0080, 0x0100, 0x0e00],
            "の": [0x0000, 0x0000, 0x03c0, 0x0d30, 0x1108, 0x2108, 0x2104, 0x4204,
                  0x4204, 0x4204, 0x4404, 0x4408, 0x2808, 0x1030, 0x00c0, 0x0000],
            "号": [0x0008, 0x0ffc, 0x0808, 0x0808, 0x0808, 0x0ff8, 0x0001, 0x7fff,
                  0x0400, 0x0408, 0x0ffc, 0x0808, 0x1008, 0x0008, 0x0010, 0x00e0],
            "は": [0x0020, 0x2010, 0x1010, 0x121e, 0x21e0, 0x2010, 0x2010, 0x2010,
                  0x2010, 0x2010, 0x29f0, 0x321c, 0x3212, 0x1111, 0x00e0, 0x0000],
            "や": [0x0080, 0x1840, 0x0820, 0x0878, 0x0b86, 0x0c01, 0x4801, 0x3401,
                  0x0402, 0x0244, 0x0238, 0x0100, 0x0100, 0x0080, 0x0080, 0x0040],
            "ぶ": [0x0002, 0x0309, 0x00c5, 0x0044, 0x01c0, 0x0200, 0x0204, 0x0102,
                  0x1082, 0x1041, 0x1021, 0x2011, 0x4410, 0x0220, 0x01c0, 0x0000],
            "さ": [0x0200, 0x0100, 0x0108, 0x20b0, 0x1fc0, 0x0040, 0x0020, 0x07e0,
                  0x0810, 0x1008, 0x2000, 0x2000, 0x1000, 0x0c00, 0x03f0, 0x0000]
        ]

        // Fixed 16-dot station cells on the two-row JR East display.
        // The three-character names have eight unlit columns between cells.
        private static let stationCells: [Character: [UInt16]] = [
            "新": [0x0800, 0x0806, 0x7f38, 0x2220, 0x1420, 0x1421, 0x7fbf, 0x0824,
                  0x0824, 0x7f24, 0x0824, 0x2a24, 0x2944, 0x4844, 0x4884, 0x0904],
            "青": [0x0080, 0x0082, 0x3ffe, 0x0080, 0x1ffc, 0x0081, 0x7fff, 0x0000,
                  0x0ff8, 0x0808, 0x0ff8, 0x0808, 0x0ff8, 0x0808, 0x0808, 0x0878],
            "森": [0x0080, 0x0082, 0x3ffe, 0x02a0, 0x0490, 0x188c, 0x6083, 0x0808,
                  0x0809, 0x7f7f, 0x0808, 0x1c1c, 0x1a1a, 0x292a, 0x4849, 0x0808],
            "宇": [0x0080, 0x0080, 0x7fff, 0x4001, 0x4001, 0x0004, 0x1ffc, 0x0080,
                  0x0080, 0x0081, 0x7fff, 0x0080, 0x0080, 0x0080, 0x0080, 0x0780],
            "都": [0x0800, 0x083f, 0x3ea1, 0x0921, 0x0922, 0x0a22, 0x7fa4, 0x0422,
                  0x0822, 0x1f21, 0x3121, 0x5121, 0x1f21, 0x112e, 0x1120, 0x1f20],
            "宮": [0x0080, 0x0080, 0x7fff, 0x4001, 0x4001, 0x0ff8, 0x0808, 0x0808,
                  0x0ff8, 0x0100, 0x0204, 0x1ffe, 0x1004, 0x1004, 0x1004, 0x1ffc],
            "一": [0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x000e, 0xffff,
                  0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000],
            "ノ": [0x0000, 0x0000, 0x0010, 0x0008, 0x0008, 0x0008, 0x0010, 0x0010,
                  0x0020, 0x0040, 0x0080, 0x0100, 0x0600, 0x1800, 0x0000, 0x0000],
            "関": [0x0002, 0x7e7f, 0x4242, 0x7e7e, 0x4242, 0x4242, 0x7e7e, 0x4422,
                  0x4242, 0x4ff2, 0x4102, 0x410a, 0x5ffa, 0x4282, 0x4462, 0x480e]
        ]

        // E6 stop list. The lower row uses full-height station names
        // and gives each punctuation mark a whole 16-column cell.
        private static let listCells: [Character: [UInt16]] = [
            "小": [0x0000, 0x0100, 0x0100, 0x0100, 0x0100, 0x1110, 0x1108, 0x1108,
                  0x2104, 0x2104, 0x4102, 0x8102, 0x0102, 0x0100, 0x0100, 0x0f00],
            "山": [0x0000, 0x0080, 0x0080, 0x0080, 0x2082, 0x2082, 0x2082, 0x2082,
                  0x2082, 0x2082, 0x2082, 0x2082, 0x2082, 0x2082, 0x3ffe, 0x2002],
            "大": [0x0080, 0x0080, 0x0080, 0x0080, 0x0082, 0x7fff, 0x0140, 0x0140,
                  0x0220, 0x0220, 0x0410, 0x0410, 0x0808, 0x1004, 0x2002, 0xc001],
            "上": [0x0000, 0x0100, 0x0100, 0x0100, 0x0100, 0x0104, 0x01fe, 0x0100,
                  0x0100, 0x0100, 0x0100, 0x0100, 0x0100, 0x0102, 0x7fff, 0x0000],
            "野": [0x0004, 0xfefe, 0x9224, 0x9218, 0xfe10, 0x9208, 0x92ff, 0xfe11,
                  0x1012, 0x1014, 0xfe10, 0x1010, 0x1010, 0x1e10, 0xe010, 0x0070],
            "で": [0x0000, 0x0000, 0x0000, 0x00fc, 0x4780, 0x3880, 0x0108, 0x0224,
                  0x0210, 0x0410, 0x0400, 0x0400, 0x0200, 0x0200, 0x0180, 0x0078],
            "す": [0x0180, 0x0080, 0x0080, 0x0080, 0x47fe, 0x3880, 0x0080, 0x0380,
                  0x0440, 0x0840, 0x0840, 0x04c0, 0x0340, 0x0040, 0x0080, 0x0700],
            "、": [0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000,
                  0x0000, 0x0000, 0x0000, 0x0000, 0x8000, 0x6000, 0x1000, 0x1000],
            "。": [0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000,
                  0x0000, 0x0000, 0x0000, 0x7000, 0x8800, 0x8800, 0x8800, 0x7000]
        ]

        // The E5 approach and current-station legends use fixed 16-dot
        // kana, with stepped crossbars unlike the scrolling Gothic face.
        private static let promptGlyphs: [Character: [UInt16]] = [
            "ま": [0x0000, 0x0180, 0x0080, 0x40fc, 0x3f80, 0x0080, 0x00b8, 0x1fe0,
                  0x0080, 0x0080, 0x0080, 0x1fc0, 0x20b0, 0x108c, 0x0f80, 0x0000],
            "も": [0x0000, 0x0600, 0x0200, 0x4200, 0x3fc0, 0x0200, 0x0200, 0x4408,
                  0x3fc8, 0x0404, 0x0404, 0x0404, 0x0404, 0x0208, 0x01f0, 0x0000],
            "な": [0x0000, 0x0c00, 0x0200, 0x0480, 0x4708, 0x3c04, 0x0814, 0x0822,
                  0x0822, 0x1020, 0x1020, 0x2020, 0x23f0, 0x442c, 0x0222, 0x01e0],
            "く": [0x0000, 0x0040, 0x0020, 0x0040, 0x0080, 0x0300, 0x0400, 0x0800,
                  0x1000, 0x0800, 0x0400, 0x0200, 0x0180, 0x0040, 0x0020, 0x0010],
            "た": [0x0000, 0x0c00, 0x0400, 0x0460, 0x4700, 0x3800, 0x0800, 0x083c,
                  0x09c0, 0x1000, 0x1000, 0x1000, 0x2200, 0x2100, 0x40fe, 0x0000],
            "だ": [0x0000, 0x0c04, 0x0412, 0x046a, 0x4708, 0x3800, 0x0800, 0x083c,
                  0x09c0, 0x1000, 0x1000, 0x1000, 0x2200, 0x2100, 0x40fe, 0x0000],
            "今": [0x0080, 0x0140, 0x0120, 0x0210, 0x0408, 0x0804, 0x17f2, 0x2001,
                  0xc000, 0x0010, 0x3ff8, 0x0020, 0x0040, 0x0040, 0x0080, 0x0000]
        ]

        // Fixed E5 door legend. The spacing varies by character, especially
        // across ドア. Offsets are relative to the 160-dot text area so only
        // the three arrows switch direction on the opposite side.
        private static let doorLegend: [(offset: Int, rows: [UInt16])] = [
            (3, [0x0000, 0x0000, 0x4000, 0x3fe0, 0x0180, 0x0200, 0x0000, 0x0000,
                  0x0000, 0x0000, 0x8000, 0x8000, 0x4000, 0x3ff0, 0x0000, 0x0000]), // こ
            (16, [0x0000, 0x1800, 0x0800, 0x8800, 0x7fe0, 0x0800, 0x1000, 0x11e0,
                  0x1610, 0x1808, 0x1008, 0x0008, 0x0008, 0x0030, 0x07c0, 0x0000]), // ち
            (30, [0x0000, 0x6000, 0x1800, 0x4400, 0x4000, 0x4000, 0x8000, 0x87c0,
                  0x9820, 0xa010, 0xc010, 0x8010, 0x0020, 0x00c0, 0x1f00, 0x0000]), // ら
            (43, [0x0000, 0x0000, 0x0f80, 0x3260, 0x4210, 0x4208, 0x8208, 0x8408,
                  0x8408, 0x8408, 0x8810, 0x4810, 0x3060, 0x0180, 0x0000, 0x0000]), // の
            (58, [0x0000, 0xc000, 0x4080, 0x4240, 0x4140, 0x4100, 0x7000, 0x4c00,
                  0x4200, 0x4100, 0x4000, 0x4000, 0x4000, 0x4000, 0x4000, 0x0000]), // ド
            (70, [0x0000, 0x0000, 0x8010, 0x7ff8, 0x0010, 0x0120, 0x01c0, 0x0100,
                  0x0100, 0x0100, 0x0200, 0x0200, 0x0400, 0x0800, 0x3000, 0x0000]), // ア
            (84, [0x0000, 0x0c0c, 0x0402, 0x0418, 0x8704, 0x7ca0, 0x0890, 0x0888,
                  0x1088, 0x10b8, 0x2088, 0x2080, 0x4100, 0x4500, 0x8200, 0x0000]), // が
            (100, [0x0000, 0xfcfc, 0x8484, 0xfcfc, 0x8484, 0xfcfc, 0x8004, 0x9fe4,
                  0x8484, 0x8484, 0xbff4, 0x8484, 0x8884, 0x9084, 0x801c, 0x0000]), // 開
            (115, [0x0000, 0x0c00, 0x0400, 0x44e0, 0x3f00, 0x0418, 0x82e0, 0x7f00,
                  0x0080, 0x1fc0, 0x2020, 0x4000, 0x4000, 0x2000, 0x1fc0, 0x0000]), // き
            (129, [0x0000, 0x0300, 0x0100, 0x81f8, 0x7f00, 0x0100, 0x0100, 0x21f0,
                  0x1f00, 0x0100, 0x0100, 0x1f80, 0x2160, 0x1118, 0x0e00, 0x0000]), // ま
            (143, [0x0000, 0x0300, 0x0100, 0x8100, 0x7ff8, 0x0100, 0x0100, 0x0f00,
                  0x1100, 0x1100, 0x1100, 0x0f00, 0x0100, 0x0200, 0x0c00, 0x0000]), // す
        ]

        private static func attributes(_ text: String) -> [NSAttributedString.Key: Any] {
            // Romanized names such as Jōmō-Kōgen stay on the 12-dot grid.
            if text.unicodeScalars.allSatisfy(latinCharacters.contains) {
                return [.font: latin, .kern: 1]
            }
            return [.font: font]
        }

        static func measure(_ text: String) -> CGFloat {
            let composed = text.precomposedStringWithCanonicalMapping
            return (composed as NSString).size(withAttributes: attributes(composed)).width
        }

        init(_ text: String, color: Color = ShinkansenTickerView.white, prompt: String? = nil,
             side: PlatformGuide.DoorSide? = nil, scrolling: Bool = false, serviceNumber: Bool = false,
             japaneseStopList: Bool = false, englishAnnouncement: Bool = false, arrow: [UInt16]? = nil) {
            let latinList = englishAnnouncement && !text.isEmpty && text.unicodeScalars.allSatisfy { $0.value < 0x0250 }
            let listFont = latinList ? UIFont(name: "CourierNewPSMT", size: 19) : nil
            // The spaces flanking the destination on the E5 are half cells.
            let japaneseCells = japaneseStopList && text.allSatisfy { $0 == " " || !$0.isASCII }
            let stripWidth: CGFloat
            if japaneseCells {
                stripWidth = text.reduce(0) { $0 + ($1 == " " ? 8 : 16) }
            } else {
                stripWidth = listFont == nil ? ceil(Self.measure(text)) : Self.departureWidth(text)
            }
            let width = scrolling ? max(1, stripWidth) : ShinkansenTickerView.columns
            let format = UIGraphicsImageRendererFormat()
            // Sample inside each dot. At 1× the edges of adjacent
            // DotGothic strokes can land on the same pixel boundary.
            format.scale = 2
            let raster = UIGraphicsImageRenderer(size: CGSize(width: width, height: 16), format: format).image { renderer in
                let context = renderer.cgContext
                context.setShouldSmoothFonts(false)
                func write(_ string: String, start: CGFloat, span: CGFloat, centered: Bool = true) {
                    let string = string.precomposedStringWithCanonicalMapping
                    var attributes = Self.attributes(string)
                    let natural = max(1, (string as NSString).size(withAttributes: attributes).width)
                    let scale = min(1, span / natural)
                    context.saveGState()
                    context.translateBy(x: start + (centered ? ((span - natural * scale) / 2).rounded() : 0), y: 0)
                    context.scaleBy(x: scale, y: 1)
                    context.setShouldAntialias(scale < 1)
                    attributes[.foregroundColor] = UIColor(color)
                    let font = attributes[.font] as? UIFont ?? Self.font
                    let baseline: CGFloat = font.pointSize == 12 ? 13 : 14
                    (string as NSString).draw(at: CGPoint(x: 0, y: baseline - font.ascender), withAttributes: attributes)
                    context.restoreGState()
                }
                func writeCell(_ glyph: Character, rows: [UInt16]?, x: CGFloat, columns: Int = 16) {
                    guard let rows else {
                        write(String(glyph), start: x, span: 16)
                        return
                    }
                    writeDots(rows, x: x, columns: columns)
                }
                func writeDots(_ rows: [UInt16], x: CGFloat, columns: Int) {
                    let top = (16 - rows.count) / 2
                    let right = (16 + columns) / 2 - 1
                    for (row, bits) in rows.enumerated() {
                        for bit in 0..<columns where bits & (1 << bit) != 0 {
                            renderer.fill(CGRect(x: x + CGFloat(right - bit), y: CGFloat(top + row), width: 1, height: 1))
                        }
                    }
                }
                if let arrow {
                    let start = max(0, floor((width - stripWidth - 24) / 2))
                    UIColor(color).setFill()
                    writeDots(arrow, x: start, columns: 16)
                    write(text, start: start + 24, span: width - start - 24, centered: false)
                } else if let side {
                    let left = side == .left
                    UIColor(Color(hex: "#FFB58E")).setFill()
                    for i in 0..<3 {
                        for row in 0..<14 {
                            let dots = CGFloat(min(row, 13 - row) + 1)
                            let edge = CGFloat(10 + 10 * i)
                            let x = left ? edge - dots : width - edge
                            renderer.fill(CGRect(x: x, y: CGFloat(row + 1), width: dots, height: 1))
                        }
                    }
                    let start: CGFloat = left ? 32 : 0
                    if text == "こちらのドアが開きます" {
                        UIColor(color).setFill()
                        for glyph in Self.doorLegend {
                            writeDots(glyph.rows, x: start + CGFloat(glyph.offset), columns: 16)
                        }
                    } else {
                        write(text, start: start, span: 160)
                    }
                } else if let listFont {
                    // Keep the E5 lettering on whole dots. Use the system
                    // serif face for letters outside the measured set.
                    let string = text.precomposedStringWithCanonicalMapping
                    let span = min(width, stripWidth)
                    context.saveGState()
                    context.translateBy(x: (width - span) / 2, y: 0)
                    context.scaleBy(x: span / stripWidth, y: 1)
                    UIColor(color).setFill()
                    var x: CGFloat = 0
                    for letter in string {
                        defer { x += CGFloat(Self.departureAdvance(letter)) }
                        if letter == " " { continue }
                        if let rows = Self.departureCells[letter] {
                            let top = rows.count == 14 ? 0 : 1
                            for (row, bits) in rows.enumerated() {
                                for bit in 0..<7 where bits & (1 << bit) != 0 {
                                    renderer.fill(CGRect(x: x + CGFloat(6 - bit), y: CGFloat(top + row), width: 1, height: 1))
                                }
                            }
                            continue
                        }
                        let marked = "ĀĒĪŌŪ".contains(letter)
                        let glyph = marked ? String(letter).folding(options: .diacriticInsensitive, locale: nil) : String(letter)
                        let face = marked ? listFont.withSize(17) : listFont
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: face, .foregroundColor: UIColor(color), .strokeWidth: -2
                        ]
                        if marked { renderer.fill(CGRect(x: x + 2, y: 0, width: 4, height: 1)) }
                        context.saveGState()
                        context.translateBy(x: x, y: 0)
                        context.scaleBy(x: 8 / max(1, (glyph as NSString).size(withAttributes: attrs).width), y: 1)
                        (glyph as NSString).draw(at: CGPoint(x: 0, y: 12.5 - face.ascender), withAttributes: attrs)
                        context.restoreGState()
                    }
                    context.restoreGState()
                } else if japaneseCells, stripWidth <= width {
                    var x = (width - stripWidth) / 2
                    UIColor(color).setFill()
                    for glyph in text {
                        if glyph == " " { x += 8; continue }
                        let rows = Self.listCells[glyph] ?? Self.stationCells[glyph]
                        writeCell(glyph, rows: rows, x: x)
                        x += 16
                    }
                } else if serviceNumber, text.count <= 13 {
                    // Thirteen cells fit a four-digit train by reducing only
                    // the space between glyphs. Never shrink the strokes.
                    let advance = min(16, Int(width) / max(1, text.count))
                    let origin = (width - CGFloat(text.count * advance + 16 - advance)) / 2
                    UIColor(color).setFill()
                    for (index, glyph) in text.enumerated() {
                        let x = origin + CGFloat(index * advance)
                        if glyph == " " { continue }
                        if let rows = Self.serviceCapitals[glyph] {
                            // A four-digit service leaves 14 dots per cell.
                            // Trim just the outer serif dots to keep a gap.
                            if glyph == "A", advance < 16 {
                                writeDots(rows.map { $0 >> 1 }, x: x, columns: 13)
                            } else {
                                writeDots(rows, x: x, columns: glyph == "A" ? 15 : 13)
                            }
                            continue
                        }
                        let rows = glyph.wholeNumberValue.flatMap { digit in
                            Self.serviceDigits.indices.contains(digit) ? Self.serviceDigits[digit] : nil
                        }
                        if let rows {
                            writeCell(glyph, rows: rows, x: x, columns: 12)
                        } else {
                            writeCell(glyph, rows: Self.serviceGlyphs[glyph], x: x)
                        }
                    }
                } else if let prompt {
                    let promptWidth = CGFloat(prompt.count * 16)
                    UIColor(color).setFill()
                    for (index, glyph) in prompt.enumerated() {
                        writeCell(glyph, rows: Self.promptGlyphs[glyph], x: CGFloat(index * 16))
                    }
                    // A fallback glyph must not change the other characters'
                    // positions. JR East centers short names in four cells,
                    // with eight blank dots between glyphs for a three-kanji name.
                    let count = text.count
                    let span = CGFloat(max(4, count) * 16)
                    if count >= 2, span <= width - promptWidth, text.allSatisfy({ !$0.isASCII }) {
                        let origin = (width + promptWidth - span) / 2
                        let pitch = (span - 16) / CGFloat(count - 1)
                        for (index, glyph) in text.enumerated() {
                            let rows = Self.stationCells[glyph] ?? Self.listCells[glyph]
                            writeCell(glyph, rows: rows, x: origin + CGFloat(index) * pitch)
                        }
                    } else {
                        let spacing = text.count == 2 ? "　　" : text.count == 3 ? " " : ""
                        write(text.map(String.init).joined(separator: spacing), start: promptWidth, span: width - promptWidth)
                    }
                } else {
                    write(text, start: 0, span: width)
                }
            }
            self.width = width
            format.scale = 1
            let sampled = UIGraphicsImageRenderer(size: raster.size, format: format).image { renderer in
                renderer.cgContext.interpolationQuality = .none
                raster.draw(at: CGPoint(x: -0.25, y: -0.25))
            }
            image = Image(uiImage: sampled).interpolation(.none)
        }

        func draw(in ctx: GraphicsContext, size: CGSize, y: CGFloat, x: CGFloat = 0) {
            let pitch = size.height / 16
            let rect = CGRect(x: x * pitch, y: y, width: width * pitch, height: size.height)
            ShinkansenTickerView.drawStrip(image, in: ctx, rect: rect, pitch: pitch)
        }
    }

    private struct ArrivalFrame {
        let top: SmallLine
        let bottom: SmallLine?
        let duration: Double
        var scrolls = false
    }

    // Spellings visible on the E5 English departure strip at Shin-Aomori.
    private func departureName(_ name: String) -> String {
        switch name {
        case "Tokyo": "Tōkyō"
        case "Omiya": "Ōmiya"
        default: name
        }
    }

    private func arrivalRows(station: Station, following: Station?, terminal: Bool, service: NamedService?,
                             intermediate: ArraySlice<Station>, atOrigin: Bool,
                             side: PlatformGuide.DoorSide?, japanese: Bool, english: Bool)
        -> (stopped: [ArrivalFrame], approaching: [ArrivalFrame]) {
        let hold = reduceMotion ? LCDLanguageRotation.reducedMotionFlipSeconds : LCDLanguageRotation.flipSeconds
        func frames(_ phase: LCDPhase, latin: Bool) -> [ArrivalFrame] {
            let stopped = phase == .dwelling
            let top: SmallLine
            if stopped, !terminal, let service {
                top = SmallLine(latin ? service.english.uppercased() : service.japanese, color: service.color, serviceNumber: true)
                if !latin {
                    return [ArrivalFrame(top: top, bottom: SmallLine(station.name, prompt: "ただ今"), duration: hold)]
                }
            } else if latin {
                top = SmallLine(TrainLCDLanguage.en.name(station) + (terminal && stopped ? "   Terminal" : ""))
            } else {
                top = SmallLine(station.name, prompt: stopped ? (terminal ? "終点" : "ただ今") : "まもなく")
            }
            if !stopped, let side {
                let doors = SmallLine(latin ? "Doors open this side" : "こちらのドアが開きます", side: side)
                return [ArrivalFrame(top: top, bottom: doors, duration: hold)]
            }
            guard let message = lowerMessage(station, following: following, phase: phase, terminal: terminal, latin: latin) else {
                return [ArrivalFrame(top: top, bottom: nil, duration: hold)]
            }
            let departure = stopped && !terminal && latin && service != nil
            if reduceMotion {
                let pages: [String]
                if stopped, terminal {
                    pages = terminalPhrases(latin: latin)
                } else if stopped, latin, SmallLine.measure(message) > Self.columns {
                    pages = ["We are now at", departureName(TrainLCDLanguage.en.name(station)) + " station."]
                } else {
                    pages = staticPages(message)
                }
                let duration = max(hold / Double(max(1, pages.count)), LCDTextPaging.pageSeconds)
                return pages.map { ArrivalFrame(top: top, bottom: SmallLine($0, englishAnnouncement: departure), duration: duration) }
            }
            let strip = SmallLine(message, scrolling: true, englishAnnouncement: departure)
            let duration = (strip.width + Self.columns) / Self.smallSpeed
            return [ArrivalFrame(top: top, bottom: strip, duration: duration, scrolls: true)]
        }
        func sequence(_ phase: LCDPhase) -> [ArrivalFrame] {
            (japanese ? frames(phase, latin: false) : []) + (english ? frames(phase, latin: true) : [])
        }
        // At Shin-Aomori the E5 repeats the destination and calls in each
        // language, without a separate current-station page. Only replace
        // that page when we can show the complete departure announcement.
        let e5Departure = atOrigin && !intermediate.isEmpty && !terminal
            && (service?.english.hasPrefix("Hayate ") == true || service?.english.hasPrefix("Hayabusa ") == true)
            && !journey.destinationNameJa.isEmpty && !journey.destinationNameEn.isEmpty
            && intermediate.allSatisfy { !$0.name.isEmpty && !TrainLCDLanguage.en.name($0).isEmpty }
        var stopped = e5Departure ? [] : sequence(.dwelling)
        // The E6 keeps the service number above the scrolling list after
        // identifying the current station. The destination is not a via stop.
        if let service, !terminal, !intermediate.isEmpty {
            for latin in [false, true] where latin ? english : japanese {
                let top = SmallLine(latin ? service.english.uppercased() : service.japanese,
                                    color: service.color, serviceNumber: true)
                let names = intermediate.map { latin ? departureName(TrainLCDLanguage.en.name($0)) : $0.name }
                guard names.allSatisfy({ !$0.isEmpty }) else { continue }
                let destination = departureName(journey.destinationNameEn)
                let englishList = latin && !destination.isEmpty && ([destination] + names).allSatisfy {
                    $0.unicodeScalars.allSatisfy { $0.value < 0x0250 }
                }
                let japaneseDestination = e5Departure && !latin ? journey.destinationNameJa : nil
                for text in stopListPages(names, latin: latin, destination: englishList ? destination : japaneseDestination) {
                    let line = SmallLine(text, scrolling: !reduceMotion, japaneseStopList: !latin, englishAnnouncement: englishList)
                    let duration = reduceMotion ? LCDTextPaging.pageSeconds : (line.width + Self.columns) / Self.smallSpeed
                    stopped.append(ArrivalFrame(top: top, bottom: line, duration: duration, scrolls: !reduceMotion))
                }
                if e5Departure && !reduceMotion {
                    // The two Hayate 40 cycles run about 35 s. Leave the
                    // service name lit between lower-row announcements.
                    stopped.append(ArrivalFrame(top: top, bottom: nil, duration: 3.75))
                }
            }
        }
        return (stopped, sequence(.approaching))
    }

    private func stopListPages(_ names: [String], latin: Bool, destination: String?) -> [String] {
        // Break only between stations. Bound the scrolling bitmap on long
        // custom routes and keep punctuation with its name on static pages.
        let limit = reduceMotion ? Self.columns : 4096
        var pages: [String] = []
        var page = latin ? "Intermediate stops:" : "途中の停車駅は、"
        // The English strip on Hayate 40 announces the destination
        // before the list and joins the final pair with “and”.
        if let destination, !latin {
            if reduceMotion {
                pages = ["この列車は、", "\(destination) 行きです。"]
                page = "停車駅は　"
            } else {
                page = "この列車は、 \(destination) 行きです。停車駅は　"
            }
        } else if let destination {
            let bound = "This train is bound for \(destination)."
            if reduceMotion {
                let target = "bound for \(destination)."
                pages += SmallLine.departureWidth(target) <= Self.columns ? ["This train is", target] : ["This train is bound for", "\(destination)."]
                page = "It stops at"
            } else {
                page = bound + "   It stops at"
            }
        }
        for (i, name) in names.enumerated() {
            let last = i == names.count - 1
            let join = latin && destination != nil && last && i > 0 ? "and " : ""
            let comma = destination != nil && i == names.count - 2 ? "" : ","
            let item = join + name + (latin ? (last ? "." : comma) : (last ? "です。" : "、"))
            let candidate = page + (latin ? " " : "") + item
            let width = !latin || destination == nil ? SmallLine.measure(candidate) : SmallLine.departureWidth(candidate)
            if width > limit {
                pages.append(page)
                page = item
            } else {
                page = candidate
            }
        }
        pages.append(page)
        return pages
    }

    // Keep the round LED apertures stationary while the two rows scroll.
    // Render the mask once at eight samples per dot, including the dark
    // gaps between unlit LEDs, instead of drawing 6,144 circles per refresh.
    private static let dotMask: Image = {
        let pitch: CGFloat = 8
        let size = CGSize(width: columns * pitch, height: 32 * pitch)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let mask = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor.black.withAlphaComponent(0.76).setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            let context = renderer.cgContext
            context.setBlendMode(.clear)
            for row in 0..<32 {
                for column in 0..<Int(columns) {
                    let cell = CGRect(x: CGFloat(column) * pitch, y: CGFloat(row) * pitch,
                                      width: pitch, height: pitch)
                    context.fillEllipse(in: cell.insetBy(dx: 0.45, dy: 0.45))
                }
            }
        }
        return Image(uiImage: mask).interpolation(.high)
    }()

    // Reduce Motion keeps the 24-dot departure face and station holds.
    // The name and train number form one colored phrase. Other clauses
    // break at punctuation or words before fitting to the physical grid.
    private func travelPages(_ segments: [Segment]) -> [LargeLine] {
        let limit = Self.columns * 1.25
        return segments.flatMap { segment -> [LargeLine] in
            let text = segment.text.trimmingCharacters(in: .whitespaces)
            func page(_ phrase: String) -> LargeLine {
                LargeLine([Segment(phrase.trimmingCharacters(in: .whitespaces), color: segment.color)], fitted: true)
            }
            if LargeLine.measure(text) <= limit { return [page(text)] }
            if segment.phrases.count > 1 { return segment.phrases.map(page) }
            if let split = text.range(of: " bound for ") {
                let destination = String(text[split.lowerBound...])
                if LargeLine.measure(destination) <= limit {
                    return [page(String(text[..<split.lowerBound])), page(destination)]
                }
                return [page(String(text[..<split.lowerBound])), page("bound for"), page(String(text[split.upperBound...]))]
            }
            let run = LCDTextPaging.Run(text: text, style: 0)
            return LCDTextPaging.pages([run], width: limit) { LargeLine.measure($0.text) }
                .map { page($0.map(\.text).joined()) }
        }
    }

    private func staticPages(_ text: String) -> [String] {
        let limit = Self.columns * 1.35
        if SmallLine.measure(text) <= Self.columns { return [text] }
        // Keep each station intact. Give the prompt its own page if the
        // first clause would otherwise squeeze the 12-dot lettering.
        let prompt = "The stop after "
        if text.hasPrefix(prompt), let split = text.range(of: " will be ", options: .backwards) {
            let first = String(text[..<split.lowerBound])
            let last = String(text[text.index(after: split.lowerBound)...])
            let lead = first + " will be"
            let target = String(text[split.upperBound...])
            if SmallLine.measure(last) > Self.columns && SmallLine.measure(lead) <= Self.columns {
                return [lead, target]
            }
            if SmallLine.measure(first) <= Self.columns && SmallLine.measure(last) <= Self.columns {
                return [first, last]
            }
            let station = String(first.dropFirst(prompt.count))
            let heading = String(prompt.dropLast())
            if SmallLine.measure(last) > Self.columns && SmallLine.measure(station + " will be") <= Self.columns {
                return [heading, station + " will be", target]
            }
            return [heading, station, last]
        }
        if let comma = text.firstIndex(of: "、") {
            let cut = text.index(after: comma)
            let phrases = [String(text[..<cut]), String(text[cut...])]
            if phrases.allSatisfy({ !$0.isEmpty && SmallLine.measure($0) <= limit }) { return phrases }
        }
        let run = LCDTextPaging.Run(text: text, style: 0)
        return LCDTextPaging.pages([run], width: Self.columns) { SmallLine.measure($0.text) }
            .map { $0.map(\.text).joined() }
    }

    // MARK: - Message

    private struct NamedService {
        let japanese: String
        let english: String
        let color: Color
    }

    /// Only use an explicit passenger-facing name and number. An internal
    /// train number alone cannot distinguish Hayabusa, Yamabiko and Nasuno.
    private var namedService: NamedService? {
        let services = [("はやぶさ", "Hayabusa"), ("はやて", "Hayate"), ("やまびこ", "Yamabiko"),
                        ("なすの", "Nasuno"), ("こまち", "Komachi"), ("つばさ", "Tsubasa"),
                        ("とき", "Toki"), ("たにがわ", "Tanigawa"), ("かがやき", "Kagayaki"),
                        ("はくたか", "Hakutaka"), ("あさま", "Asama")]
        for source in [journey.service.id, journey.line.name, journey.line.nameEn] {
            let label = source.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? source
            for (ja, en) in services {
                guard label.contains(ja) || label.localizedCaseInsensitiveContains(en),
                      let range = label.range(of: "(?:\(ja)|\(en))[ -]*[0-9]{1,4}(?![0-9])",
                                              options: [.regularExpression, .caseInsensitive]) else { continue }
                let number = label[range].filter(\.isNumber)
                let digits = number.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? number
                let color: Color = switch ja {
                case "こまち": Color(hex: "#F03BC6")
                case "なすの": Color(hex: "#66ED82")
                default: Self.serviceGreen
                }
                return NamedService(japanese: "\(ja)　\(digits)号", english: "\(en) \(number)", color: color)
            }
        }
        return nil
    }

    // Keep the thank-you and belongings reminder on separate static pages.
    // Each phrase fits in the 12 full-width cells without compressing the dots.
    private func terminalPhrases(latin: Bool) -> [String] {
        latin ? ["Please take all your", "belongings with you.", "Thank you for", "traveling with us."]
              : ["ご乗車", "ありがとうございました。", "お忘れ物のないよう、", "ご注意ください。"]
    }

    private func lowerMessage(_ station: Station, following: Station?, phase: LCDPhase,
                              terminal: Bool, latin: Bool) -> String? {
        let name = TrainLCDLanguage.en.name(station)
        if phase == .dwelling {
            if terminal {
                return terminalPhrases(latin: latin).joined(separator: latin ? " " : "")
            }
            return latin ? "We are now at \(departureName(name)) station." : nil
        }
        // Without a confirmed side, announce only a known onward stop.
        guard let following else { return nil }
        let last = journey.isServiceTerminus(stationId: following.id)
        if latin {
            let target = TrainLCDLanguage.en.name(following)
            return "The stop after \(name) will be \(target)\(last ? " terminal" : "")."
        }
        return last ? "\(station.name)の次は、終点 \(following.name)です。"
                    : "\(station.name)の次は、\(following.name)に停まります。"
    }

    private func travelMessages(service: NamedService?, station: Station?) -> (ja: [Segment], en: [Segment]) {
        guard let station else { return ([], []) }
        if let change = journey.lcdNextChange(state) {
            return ([Segment(change.name, "でお乗り換えです。", color: Self.white)],
                    [Segment("Change trains at ", "\(TrainLCDLanguage.en.name(change)).", color: Self.white)])
        }
        let shinkansen = journey.line.name.contains("新幹線") || journey.line.nameEn.localizedCaseInsensitiveContains("Shinkansen")
        let ja = service?.japanese ?? (shinkansen ? journey.lcdStrippedLineName : journey.lcdTypeNameJa)
        let englishLine = journey.line.nameEn
        let hasLatinName = englishLine.contains { $0.isASCII && $0.isLetter }
        let en = service?.english.uppercased() ?? (shinkansen ? (hasLatinName ? englishLine : "Shinkansen") : journey.service.trainType.spacedName)
        let color = service?.color ?? Self.serviceGreen
        let kind = service == nil ? "train" : "superexpress"
        var japanese = [
            Segment("この列車は、", color: Self.white),
            Segment(ja.replacingOccurrences(of: "　", with: ""), color: color),
            Segment(" \(journey.destinationNameJa)", " 行きです。", color: Self.white),
            Segment(" 次の停車駅は\u{2002}", "\(station.name)です。", color: Self.white)
        ]
        var english = [
            Segment("This is the ", color: Self.white),
            Segment(en, color: color),
            Segment(" \(kind) bound for \(journey.destinationNameEn).", color: Self.white),
            Segment(" The next stop is ", "\(TrainLCDLanguage.en.name(station)).", color: Self.white)
        ]
        if state.delayMinutes > 0 {
            japanese.append(Segment("　約\(state.delayMinutes)分遅れて", "運転しております。", color: Self.red))
            english.append(Segment(" We are running ", "\(state.delayMinutes) minute\(state.delayMinutes == 1 ? "" : "s") late.", color: Self.red))
        }
        return (japanese, english)
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }
}
