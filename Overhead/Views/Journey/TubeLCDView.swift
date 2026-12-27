import SwiftUI
import UIKit
import Backbone

// MARK: - Tube LCD View

struct TubeLCDView: View {
    let journey: Journey
    let state: TrainPositionState

    @MainActor private static var pageCache: [String: [TubePage]] = [:]

    var body: some View {
        TubePanel(pages: currentPages)
    }

    @MainActor private static var walkCache: [WalkStripMessage: [TubePage]] = [:]

    static func walk(_ message: WalkStripMessage, clock: LCDTimelineContext) -> some View {
        if let pages = walkCache[message] { return TubePanel(pages: pages, clock: clock) }
        let prefix = MonoLEDRaster(walk: message)
        let fields = [message.turn, message.destination, message.minutes,
                      message.time, message.countdown]
        let pages = fields.compactMap { $0 }.filter { !$0.isEmpty }.map {
            TubePage(text: $0, prefix: prefix)
        }
        if walkCache.count >= 16 { walkCache.removeAll(keepingCapacity: true) }
        walkCache[message] = pages
        return TubePanel(pages: pages, clock: clock)
    }

    // MARK: - Messages

    private var pageKey: String {
        // A changed through destination or edited custom stop can keep the same ID.
        [headlineStation?.nameEn, headlineStation?.name, journey.destinationNameEn, journey.destinationNameJa,
         journey.lcdNextChange(state).map { TrainLCDLanguage.en.name($0) },
         serviceDescription, String(isAtCall), String(state.delayMinutes)].compactMap { $0 }.joined(separator: "\u{1F}")
    }

    private static let suspension = TubePage(text: "Service suspended")

    private var currentPages: [TubePage] {
        // Suspension can arrive with the same station and delay as the
        // previous running state. Bypass its cached destination pages.
        if state.status == .suspended { return [Self.suspension] }
        let key = pageKey
        if let cached = Self.pageCache[key] { return cached }
        let built = buildPages()
        if Self.pageCache.count >= 64 { Self.pageCache.removeAll(keepingCapacity: true) }
        Self.pageCache[key] = built
        return built
    }

    private var tubeLine: String? {
        let name = journey.line.nameEn.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = name.lowercased().hasSuffix(" line") ? String(name.dropLast(5)) : name
        switch base.lowercased() {
        case "bakerloo", "central", "circle", "district", "hammersmith & city", "jubilee",
             "metropolitan", "northern", "piccadilly", "victoria", "waterloo & city":
            return base
        default:
            return nil
        }
    }

    private var serviceDescription: String? {
        guard let line = tubeLine else { return nil }
        // Use only an explicit service type. A short ride on the common
        // stopping section cannot reveal the train's calling pattern.
        if line.lowercased() == "metropolitan" {
            switch journey.service.trainType {
            case .semiExpress: return "semi-fast Metropolitan"
            case .express: return "fast Metropolitan"
            default: break
            }
        }
        return line
    }

    private func buildPages() -> [TubePage] {
        guard let station = headlineStation else { return [] }
        let change = journey.lcdNextChange(state)
        let name = TrainLCDLanguage.en.name(station)
        let stationLabel = name.hasSuffix(".") ? name : name + "."
        var pages: [TubePage] = []
        pages.append(TubePage(text: isAtCall ? "This is" : "The next station is", station: stationLabel))
        if let change {
            pages.append(TubePage(text: "Change at", station: TrainLCDLanguage.en.name(change)))
        } else {
            let prompt = serviceDescription.map { "This is a \($0) line train to" } ?? "This train is for"
            pages.append(TubePage(text: prompt, station: TrainLCDLanguage.en.destinationName(journey)))
        }
        if state.delayMinutes > 0 {
            pages.append(TubePage(text: "This train is delayed by approx. \(state.delayMinutes) min"))
        }
        return pages
    }

    private var isAtCall: Bool {
        guard let index = state.currentStationIndex else { return false }
        let stations = journey.journeyStations
        return stations.indices.contains(index) && journey.scheduledCall(from: index)?.id == stations[index].id
    }

    private var headlineStation: Station? { journey.lcdHeadlineStation(state) }
}

private struct TubePanel: View {
    let pages: [TubePage]
    var clock: LCDTimelineContext?
    @Environment(\.displayScale) private var displayScale

    private static let designWidth: CGFloat = 360
    fileprivate static let gridColumns = 224
    private static let gridRows = MonoLEDRaster.rows
    // The 207-column Ruislip announcement spans about 62% of the glass.
    private static let dotPitch: CGFloat = 1.08
    private static let bezelX: CGFloat = (designWidth - CGFloat(gridColumns) * dotPitch) / 2
    private static let topInset: CGFloat = 13.3
    private static let bottomInset: CGFloat = 2.5
    private static let designHeight: CGFloat = CGFloat(gridRows) * dotPitch + topInset + bottomInset
    private static let staticPageSeconds: Double = 3.6
    private static let scrollDotsPerSecond: Double = 52.5
    private static let amber = Color(hex: "#FF9B36")
    // At small pitches a continuous stroke represents the amber rim and
    // lighter center together. Keep the individual bulbs for larger displays.
    private static let compactAmber = Color(hex: "#FFAE56")
    private static let amberCore = Color(hex: "#FFE099")
    private static let offAmber = Color(hex: "#211709")

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            // At phone scale the gaps between LEDs can be smaller than a
            // physical pixel. Fill in the strokes as the pitch drops so a
            // moving letter keeps its weight across different pixel phases.
            let pitch = scale * displayScale * Self.dotPitch
            // Fade in the LED texture slowly. At 3× phone scale a 0.12-pitch
            // gap is still under half a pixel, so its apparent width would
            // otherwise vary noticeably from one stem to the next.
            let detail = min(1, max(0, (pitch - 3.6) / 2.4))
            let coverage = 1 - detail * detail * (3 - 2 * detail)
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "#09090A"), Color(hex: "#0B0907")],
                    startPoint: .top, endPoint: .bottom
                )
                offDots(coverage: coverage)
                // The centers resolve before the gaps between bulbs do.
                // Fade them in over a continuous stroke at phone widths.
                let resolved = min(1, max(0, (pitch - 2) / 1.6))
                onDots(pages, coverage: coverage, resolved: resolved)
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.055), location: 0.0),
                        .init(color: .white.opacity(0.015), location: 0.35),
                        .init(color: .clear, location: 0.44),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                TubeGlass().stroke(.white.opacity(0.08), lineWidth: 0.6)
            }
            .frame(width: Self.designWidth, height: Self.designHeight)
            .clipShape(TubeGlass())
            .background(Color(hex: "#151514"))
            .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(Self.designWidth / Self.designHeight, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    private func offDots(coverage: CGFloat) -> some View {
        Canvas { ctx, _ in
            // Keep unlit columns from producing vertical bands behind the text.
            if coverage > 0 {
                let panel = CGRect(x: Self.bezelX, y: Self.topInset,
                                   width: Self.dotPitch * CGFloat(Self.gridColumns),
                                   height: Self.dotPitch * CGFloat(Self.gridRows))
                ctx.fill(Path(panel), with: .color(Self.offAmber.opacity(0.6 * coverage)))
            }
            guard coverage < 1 else { return }
            var grid = Path()
            for row in 0..<Self.gridRows {
                for col in 0..<Self.gridColumns {
                    grid.addEllipse(in: Self.dotRect(col: col, row: row))
                }
            }
            ctx.fill(grid, with: .color(Self.offAmber.opacity(1 - coverage)))
        }
    }

    // Group the system font's antialiased edges by brightness. Each group
    // gets the same glass diffusion, bulb and hot center as the fixed alphabet.
    private struct Lamps {
        static let levels = 16
        var strokes = Path()
        var bulbs = Path()
        var cores = Path()
    }

    private func onDots(_ pages: [TubePage], coverage: CGFloat, resolved: CGFloat) -> some View {
        // A 52.5-column/s scroll needs a display update for each column.
        // At roughly three pixels per lamp the glass diffuses the edges,
        // but the lighter center is already visible. Dim the continuous
        // backing as the cores appear so the stems retain their weight.
        // At the Ruislip photo's pitch (~3.4 px), the gaps in the T stem
        // remain visibly darker than the cores. Keep a solid base below
        // two pixels, then let the individual lamps carry more of the light.
        let diffusion = coverage * resolved
        let backingOpacity = coverage * (1 - 0.54 * diffusion)
        let coreOpacity = (0.78 + 0.1 * diffusion) * resolved
        let tint = Self.amber.mix(with: Self.compactAmber, by: coverage * (1 - resolved))
        return StripTimeline(clock: clock, scrolling: pages.contains(where: \.scrolls)) { context in
            Canvas { ctx, _ in
                guard !pages.isEmpty else { return }
                let (page, columnOffset, shown) = frame(at: context.date, pages: pages,
                                                        reduceMotion: context.reduceMotion)
                var lamps = Array(repeating: Lamps(), count: Lamps.levels)
                for col in 0..<Self.gridColumns {
                    let raster: MonoLEDRaster
                    let sourceColumn: Int
                    if let prefix = page.prefix, col < prefix.width {
                        raster = prefix
                        sourceColumn = col
                    } else {
                        raster = page.raster
                        sourceColumn = col - (page.prefix?.width ?? 0) + columnOffset
                        guard shown.contains(sourceColumn) else { continue }
                    }
                    for row in 0..<Self.gridRows {
                        let light = raster.intensity(column: sourceColumn, row: row)
                        guard light > 0 else { continue }
                        let rect = Self.dotRect(col: col, row: row)
                        let cell = CGRect(x: Self.bezelX + CGFloat(col) * Self.dotPitch,
                                          y: Self.topInset + CGFloat(row) * Self.dotPitch,
                                          width: Self.dotPitch, height: Self.dotPitch)
                        // Multiple passes add light to the same cell. Leave
                        // room between the fine strokes of dense characters.
                        let intensity = light * light.squareRoot()
                        let level = Int((intensity * Double(Lamps.levels)).rounded()) - 1
                        guard level >= 0 else { continue }
                        lamps[level].strokes.addRect(cell)
                        if coverage < 1 {
                            lamps[level].bulbs.addEllipse(in: rect)
                        }
                        if coreOpacity > 0 {
                            lamps[level].cores.addEllipse(in: rect.insetBy(dx: rect.width * 0.19, dy: rect.height * 0.19))
                        }
                    }
                }
                let hasShading = lamps.dropLast().contains { !$0.strokes.isEmpty }
                guard hasShading || !lamps[Lamps.levels - 1].strokes.isEmpty else { return }
                func paint(_ canvas: GraphicsContext, _ path: KeyPath<Lamps, Path>, _ color: Color) {
                    if !hasShading {
                        canvas.fill(lamps[Lamps.levels - 1][keyPath: path], with: .color(color))
                        return
                    }
                    for (index, group) in lamps.enumerated() where !group.strokes.isEmpty {
                        let brightness = Double(index + 1) / Double(Lamps.levels)
                        canvas.fill(group[keyPath: path], with: .color(color.opacity(brightness)))
                    }
                }
                // Diffuse the whole message once. Overlapping halos around
                // individual dots darken thin strokes relative to thick ones.
                ctx.drawLayer { glow in
                    // The amber spill on S Stock extends several unlit rows
                    // beyond the letter. Keep it separate from the solid core.
                    glow.addFilter(.blur(radius: Self.dotPitch * (2.45 - 0.35 * coverage)))
                    let spill = Self.amber.opacity(0.8 - 0.12 * coverage)
                    if hasShading {
                        glow.drawLayer { paint($0, \.strokes, spill) }
                    } else {
                        paint(glow, \.strokes, spill)
                    }
                }
                // Shared edges must be filled together to avoid hairline seams.
                if coverage > 0 {
                    var backing = ctx
                    // At compact sizes soften the stair steps at the outside
                    // of the filled shape without blurring the resolved bulbs.
                    let softness = coverage * (0.16 + 0.06 * resolved)
                    backing.addFilter(.blur(radius: Self.dotPitch * softness))
                    let base = tint.opacity(backingOpacity)
                    if hasShading {
                        backing.drawLayer { paint($0, \.strokes, base) }
                    } else {
                        paint(backing, \.strokes, base)
                    }
                }
                if coverage < 1 {
                    paint(ctx, \.bulbs, tint)
                }
                if coreOpacity > 0 {
                    paint(ctx, \.cores, Self.amberCore.opacity(coreOpacity))
                }
            }
        }
    }

    private static func dotRect(col: Int, row: Int) -> CGRect {
        CGRect(
            x: bezelX + CGFloat(col) * dotPitch,
            y: topInset + CGFloat(row) * dotPitch,
            width: dotPitch, height: dotPitch
        ).insetBy(dx: dotPitch * 0.06, dy: dotPitch * 0.06)
    }

    // MARK: - Page Cycle

    private func frame(at date: Date, pages: [TubePage], reduceMotion: Bool) -> (TubePage, Int, Range<Int>) {
        let cycle = pages.reduce(0) { $0 + duration(of: $1, reduceMotion: reduceMotion) }
        var t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        for page in pages {
            let d = duration(of: page, reduceMotion: reduceMotion)
            if t < d {
                let all = 0..<page.raster.width
                if page.scrolls && reduceMotion {
                    let windows = page.windows
                    let window = windows[min(Int(t / Self.staticPageSeconds), windows.count - 1)]
                    return (page, window.lowerBound - (page.visible - window.count) / 2, window)
                }
                if page.scrolls {
                    let travelled = Int(t * Self.scrollDotsPerSecond)
                    return (page, travelled - page.visible, all)
                }
                return (page, -(page.visible - page.raster.width) / 2, all)
            }
            t -= d
        }
        return (pages[0], 0, 0..<pages[0].raster.width)
    }

    private func duration(of page: TubePage, reduceMotion: Bool) -> Double {
        guard page.scrolls else { return Self.staticPageSeconds }
        return reduceMotion
            ? Double(page.windows.count) * Self.staticPageSeconds
            : Double(page.raster.width + page.visible) / Self.scrollDotsPerSecond
    }

}

// MARK: - Tube Page

private struct TubePage {
    let raster: MonoLEDRaster
    let prefix: MonoLEDRaster?
    var visible: Int { TubePanel.gridColumns - (prefix?.width ?? 0) }
    var scrolls: Bool { raster.width > visible }

    let windows: [Range<Int>]

    init(text: String, station: String? = nil, prefix: MonoLEDRaster? = nil) {
        self.prefix = prefix
        let mask = MonoLEDRaster(text: text, station: station)
        raster = mask
        let limit = TubePanel.gridColumns - (prefix?.width ?? 0)
        guard mask.width > limit else {
            windows = [0..<mask.width]
            return
        }
        // Keep the station together on a static page if it fits. For longer
        // names prefer word spaces, then individual gaps between letters.
        let blank = (0..<mask.width).map { col in
            (0..<MonoLEDRaster.rows).allSatisfy { mask.intensity(column: col, row: $0) == 0 }
        }
        var parts: [Range<Int>] = []
        var start = 0
        while start < mask.width {
            if blank[start] { start += 1; continue }
            var end = min(start + limit, mask.width)
            if end < mask.width {
                let gaps = (start + 1...end).reversed().filter { blank[$0] }
                if let gap = mask.stationGap, start < gap.lowerBound, gap.lowerBound < end,
                   mask.width - gap.upperBound <= limit {
                    end = gap.lowerBound
                } else {
                    end = gaps.first { $0 >= start + 3 && blank[$0 - 1] && blank[$0 - 2] } ?? gaps.first ?? end
                }
            }
            while end > start && blank[end - 1] { end -= 1 }
            parts.append(start..<end)
            start = end
        }
        windows = parts.isEmpty ? [0..<min(mask.width, limit)] : parts
    }
}

// MARK: - Mono LED Raster

private struct MonoLEDRaster {
    static let rows = 16
    let width: Int
    let stationGap: Range<Int>?
    private let dots: [UInt8]

    func intensity(column: Int, row: Int) -> Double {
        Double(dots[row * width + column]) / 255
    }

    init(walk message: WalkStripMessage) {
        let distance = Self(run: message.distance)
        width = message.distance.isEmpty ? 24 : 88
        stationGap = nil
        var levels = [UInt8](repeating: 0, count: width * Self.rows)
        for row in 0..<Self.rows {
            for col in 0..<16 where message.arrow[row] & (0x8000 >> col) != 0 {
                levels[row * width + col] = 255
            }
            if !message.distance.isEmpty {
                let span = min(distance.width, 54)
                for col in 0..<span {
                    levels[row * width + 21 + col] = distance.dots[row * distance.width + col * distance.width / span]
                }
                if message.late {
                    if (0...8).contains(row) || (11...13).contains(row) {
                        for col in 6...8 { levels[row * width + width - col] = 255 }
                    }
                } else if (2...11).contains(row) {
                    levels[row * width + width - 7] = 150
                }
            }
        }
        dots = levels
    }

    init(text: String, station: String?) {
        if let station, !station.isEmpty {
            self.init(prompt: Self(run: text), name: Self(run: station))
        } else {
            self.init(run: text)
        }
    }

    private init(prompt: Self, name: Self) {
        // A name requiring system shaping must not change the announcement
        // lettering. Leave a known blank column for static page breaks.
        let gap = TubeDotLettering.wordGap
        width = prompt.width + gap + name.width
        stationGap = prompt.width..<(prompt.width + gap)
        var levels = [UInt8](repeating: 0, count: width * Self.rows)
        for row in 0..<Self.rows {
            let start = row * width
            let split = start + prompt.width
            levels[start..<split] = prompt.dots[(row * prompt.width)..<((row + 1) * prompt.width)]
            levels[(split + gap)..<(start + width)] = name.dots[(row * name.width)..<((row + 1) * name.width)]
        }
        dots = levels
    }

    private init(run message: String) {
        stationGap = nil
        if let layout = TubeDotLettering.layout(message), let last = layout.last {
            let columns = last.x + last.glyph.width
            var levels = [UInt8](repeating: 0, count: columns * Self.rows)
            for (x, glyph) in layout {
                for (row, bits) in glyph.rows.enumerated() {
                    for bit in 0..<glyph.width where bits & (1 << bit) != 0 {
                        levels[row * columns + x + glyph.width - 1 - bit] = 255
                    }
                }
            }
            width = columns
            dots = levels
            return
        }

        // Use system shaping for names outside the dot alphabet.
        // Sample the glyph mask at 6×. Partial coverage dims edge LEDs so
        // curves and stems keep their weight at every horizontal position.
        let scale = 6
        // The S Stock panel has 13 rows above the baseline and three for descenders.
        let size = 18.2 * CGFloat(scale)
        let font = UIFont(name: "HelveticaNeue-Bold", size: size) ?? UIFont.boldSystemFont(ofSize: size)
        let horizontalScale: CGFloat = 0.92
        let attributed = NSAttributedString(string: message, attributes: [
            .font: font,
            .kern: -0.15 * CGFloat(scale),
            .foregroundColor: UIColor.white,
        ])
        // Fit the actual ink, including fallback faces, accents and tails.
        let line = CTLineCreateWithAttributedString(attributed)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard !ink.isEmpty else {
            width = 1
            dots = Array(repeating: 0, count: Self.rows)
            return
        }
        let unit = CGFloat(scale)
        let fit = min(1, CGFloat(Self.rows) * unit / max(1, ink.height))
        let baseline = min(CGFloat(Self.rows) * unit - ink.maxY * fit, max(3 * unit, -ink.minY * fit))
        let columns = max(1, Int(ceil(ink.width * fit * horizontalScale / unit)))
        let stride = columns * scale
        var levels = [UInt8](repeating: 0, count: columns * Self.rows)
        if let mask = CGContext(data: nil, width: stride, height: Self.rows * scale,
                                bitsPerComponent: 8, bytesPerRow: stride, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.none.rawValue),
           let data = mask.data?.assumingMemoryBound(to: UInt8.self) {
            mask.translateBy(x: 0, y: baseline)
            mask.scaleBy(x: horizontalScale * fit, y: fit)
            mask.textPosition = CGPoint(x: -ink.minX, y: 0)
            CTLineDraw(line, mask)
            for row in 0..<Self.rows {
                for col in 0..<columns {
                    var sum = 0
                    for y in 0..<scale {
                        let start = (row * scale + y) * stride + col * scale
                        for x in 0..<scale { sum += Int(data[start + x]) }
                    }
                    levels[row * columns + col] = UInt8(sum / (scale * scale))
                }
            }
        }
        width = columns
        dots = levels
    }
}

private struct TubeGlass: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Both edges bow out at the middle. The shallow lower arc leaves
        // room for descenders at either end of the moving message.
        path.move(to: CGPoint(x: 0, y: 8))
        path.addLine(to: CGPoint(x: 9, y: rect.height - 9))
        path.addQuadCurve(to: CGPoint(x: 20, y: rect.height - 3),
                          control: CGPoint(x: 12, y: rect.height - 3.3))
        path.addQuadCurve(to: CGPoint(x: rect.width - 20, y: rect.height - 3),
                          control: CGPoint(x: rect.midX, y: rect.height + 3))
        path.addQuadCurve(to: CGPoint(x: rect.width - 9, y: rect.height - 9),
                          control: CGPoint(x: rect.width - 12, y: rect.height - 3.3))
        path.addLine(to: CGPoint(x: rect.width, y: 8))
        path.addQuadCurve(to: CGPoint(x: 0, y: 8), control: CGPoint(x: rect.midX, y: -8))
        path.closeSubpath()
        return path
    }
}
