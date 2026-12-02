import SwiftUI
import UIKit
import Backbone

// MARK: - LED Matrix View

/// Simulation of the 3-color LED dot-matrix above the doors of older stock:
/// two stacked lines, green with orange highlights and red delay notices.
struct LEDMatrixView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color

    private static let designWidth: CGFloat = 360
    private static let gridColumns = 120
    private static let lineRows = LEDRaster.rows
    private static let lineGap = 0  // single matrix carries both lines, no housing gap
    private static let gridRows = lineRows * 2 + lineGap
    private static let dotPitch: CGFloat = 2.8
    private static let bezelX: CGFloat = (designWidth - CGFloat(gridColumns) * dotPitch) / 2
    private static let bezelY: CGFloat = 7
    private static let designHeight: CGFloat = CGFloat(gridRows) * dotPitch + bezelY * 2
    private static let staticPageSeconds: Double = 3.8
    private static let scrollDotsPerSecond: Double = 42

    @MainActor private static var pageCache: [String: LEDPanelPages] = [:]

    var body: some View {
        let pages = currentPages
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "#0D0F0E"), Color(hex: "#070808")],
                    startPoint: .top, endPoint: .bottom
                )
                offDots
                onDots(pages)
                // Smoked acrylic cover sheen & recessed inner frame lip.
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.06), location: 0.0),
                        .init(color: .white.opacity(0.015), location: 0.35),
                        .init(color: .clear, location: 0.42),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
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
            for row in 0..<Self.gridRows where !Self.isGapRow(row) {
                for col in 0..<Self.gridColumns {
                    ctx.fill(
                        Path(ellipseIn: Self.dotRect(col: col, row: row)),
                        with: .color(Color(hex: "#1E221E"))
                    )
                }
            }
        }
    }

    private func onDots(_ pages: LEDPanelPages) -> some View {
        LCDTimeline(animationInterval: 1.0 / 30.0) { context in
            Canvas { ctx, _ in
                drawLine(ctx, pages: pages.top, at: context, rowBase: 0)
                drawLine(ctx, pages: pages.bottom, at: context, rowBase: Self.lineRows + Self.lineGap)
            }
        }
    }

    private func drawLine(_ ctx: GraphicsContext, pages: [LEDPage], at context: LCDTimelineContext, rowBase: Int) {
        guard !pages.isEmpty else { return }
        let (page, columnOffset, shown) = frame(at: context.date, pages: pages, reduceMotion: context.reduceMotion)
        for col in 0..<Self.gridColumns {
            let sourceColumn = col + columnOffset
            guard shown.contains(sourceColumn) else { continue }
            for row in 0..<Self.lineRows {
                let colorIndex = page.raster.dot(column: sourceColumn, row: row)
                guard colorIndex > 0, let led = LEDColor(rawValue: colorIndex - 1) else { continue }
                let rect = Self.dotRect(col: col, row: rowBase + row)
                // Outer LED bloom halo.
                ctx.fill(
                    Path(ellipseIn: rect.insetBy(dx: -Self.dotPitch * 0.42, dy: -Self.dotPitch * 0.42)),
                    with: .color(led.color.opacity(0.22))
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

    private static func isGapRow(_ row: Int) -> Bool {
        row >= lineRows && row < lineRows + lineGap
    }

    private static func dotRect(col: Int, row: Int) -> CGRect {
        CGRect(
            x: bezelX + CGFloat(col) * dotPitch,
            y: bezelY + CGFloat(row) * dotPitch,
            width: dotPitch, height: dotPitch
        ).insetBy(dx: dotPitch * 0.14, dy: dotPitch * 0.14)
    }

    // MARK: - Page Cycle

    private func frame(at date: Date, pages: [LEDPage], reduceMotion: Bool) -> (LEDPage, Int, Range<Int>) {
        let cycle = pages.reduce(0) { $0 + duration(of: $1, reduceMotion: reduceMotion) }
        var t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        for page in pages {
            let d = duration(of: page, reduceMotion: reduceMotion)
            if t < d {
                let all = 0..<page.raster.width
                if page.scrolls && reduceMotion {
                    let windows = staticWindows(of: page)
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
            ? Double(staticWindows(of: page).count) * Self.staticPageSeconds
            : Double(page.raster.width + Self.gridColumns) / Self.scrollDotsPerSecond
    }

    private func staticWindows(of page: LEDPage) -> [Range<Int>] {
        LCDRasterPaging.windows(width: page.raster.width, visible: Self.gridColumns) { column in
            (0..<Self.lineRows).allSatisfy { page.raster.dot(column: column, row: $0) == 0 }
        }
    }

    // MARK: - Messages

    private var pageKey: String {
        let stations = journey.journeyStations
        let ref = state.currentStationIndex ?? state.segmentTo
        let id = stations.indices.contains(ref) ? stations[ref].id : ""
        return "\(journey.line.id)|\(journey.service.destinationStationId)|"
            + "\(id)|\(state.currentStationIndex != nil)|\(state.delayMinutes)"
    }

    private var currentPages: LEDPanelPages {
        let key = pageKey
        if let cached = Self.pageCache[key] { return cached }
        let built = buildPages()
        Self.pageCache[key] = built
        return built
    }

    private func buildPages() -> LEDPanelPages {
        let dwelling = state.currentStationIndex != nil
        guard let station = headlineStation else { return LEDPanelPages(top: [], bottom: []) }
        let type = typeNameJa
        let lineJa = strippedLineName

        var top: [LEDPage] = []
        top.append(LEDPage(segments: [
            .init(text: dwelling ? "ただいま " : "つぎは ", color: .green),
            .init(text: station.name, color: .orange),
        ], scrolls: false))
        top.append(LEDPage(segments: dwelling
            ? [.init(text: station.nameEn, color: .orange)]
            : [.init(text: "Next ", color: .green),
               .init(text: station.nameEn, color: .orange)],
            scrolls: false))
        top = top.map { page in
            page.raster.width > Self.gridColumns
                ? LEDPage(segments: page.segments, scrolls: true)
                : page
        }

        var bottom: [LEDPage] = []
        bottom.append(LEDPage(segments: [
            .init(text: "この電車は、\(lineJa) ", color: .green),
            .init(text: "\(type) \(journey.destinationNameJa)ゆき", color: .orange),
            .init(text: "です。", color: .green),
        ], scrolls: true))
        let isMetro = journey.line.operatorId == "Operator:TokyoMetro"
        bottom.append(LEDPage(segments: [
            .init(text: isMetro ? "This is a " : "This is the ", color: .green),
            .init(text: serviceNameEn, color: .orange),
            .init(text: " train bound for ", color: .green),
            .init(text: journey.destinationNameEn, color: .orange),
            .init(text: ".", color: .green),
        ], scrolls: true))
        if state.delayMinutes > 0 {
            bottom.append(LEDPage(segments: [
                .init(text: "ただいま、約\(state.delayMinutes)分遅れて運転しております。ご迷惑をおかけいたします。", color: .red),
            ], scrolls: true))
        }
        return LEDPanelPages(top: top, bottom: bottom)
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }

    private var typeNameJa: String {
        journey.service.trainType == .local ? "各駅停車" : journey.service.trainType.displayNameJa
    }

    /// First leg's line name without a trailing train-type qualifier.
    private var strippedLineName: String {
        let component = journey.line.name.components(separatedBy: "〜").first
            ?? journey.line.name
        // Longest first so 特別快速 strips before 快速
        let suffixes = ["通勤快速", "特別快速", "各駅停車", "快速", "急行", "特急"]
        for suffix in suffixes
        where component.hasSuffix(suffix) && component.count > suffix.count {
            return String(component.dropLast(suffix.count))
        }
        return component
    }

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
        case .commuterLimitedExpress: service = "Commuter Limited Express"
        default: service = journey.service.trainType.displayNameEn
        }
        return service.isEmpty ? line : "\(line) \(service)"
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
    }

    let segments: [Segment]
    let scrolls: Bool
    let raster: LEDRaster

    init(segments: [Segment], scrolls: Bool) {
        self.segments = segments
        self.scrolls = scrolls
        self.raster = LEDRaster(segments: segments)
    }
}

private enum LEDColor: UInt8 {
    case orange, green, red

    var color: Color {
        switch self {
        case .orange: return Color(hex: "#FF9600")
        case .green: return Color(hex: "#4CE82E")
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
    /// Row-major; 0 = off, else LEDColor.rawValue + 1.
    private let dots: [UInt8]

    func dot(column: Int, row: Int) -> UInt8 {
        dots[row * width + column]
    }

    init(segments: [LEDPage.Segment]) {
        // 16-dot bitmap gothic for Japanese; Ark Pixel 12 (subset, renamed
        // per its OFL reserved name) for Latin runs.
        let jaFont = UIFont(name: "DotGothic16-Regular", size: 15)
            ?? UIFont.systemFont(ofSize: 14, weight: .regular)
        let latinFont = UIFont(name: "OvertrainPixel12-Regular", size: 12) ?? jaFont

        let attributed = NSMutableAttributedString()
        var usedAscender: CGFloat = 0
        for segment in segments {
            // Split into ASCII / non-ASCII runs so each script gets its face.
            var run = ""
            var runIsASCII: Bool?
            func flush() {
                guard !run.isEmpty else { return }
                let font = runIsASCII == true ? latinFont : jaFont
                usedAscender = max(usedAscender, font.ascender)
                attributed.append(NSAttributedString(string: run, attributes: [
                    .font: font,
                    .foregroundColor: segment.color.uiColor,
                ]))
                run = ""
            }
            for char in segment.text {
                let ascii = char.isASCII
                if ascii != runIsASCII { flush(); runIsASCII = ascii }
                run.append(char)
            }
            flush()
        }

        let width = max(1, Int(ceil(attributed.size().width)))
        let height = Self.rows

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: width, height: height), format: format
        ).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Aliased text — one pixel per dot; antialiasing would fatten strokes.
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
            for row in 0..<min(height, cg.height) {
                for col in 0..<min(width, cg.width) {
                    let p = row * bytesPerRow + col * bytesPerPixel
                    // Byte order varies (RGBA/BGRA); green is index 1 in both.
                    let r = max(Int(bytes[p]), Int(bytes[p + 2]))
                    let g = Int(bytes[p + 1])
                    guard r + g > 130 else { continue }  // dark pixel: LED off
                    let led: LEDColor = g > r ? .green : (r > g * 2 ? .red : .orange)
                    dots[row * width + col] = led.rawValue + 1
                }
            }
        }
        self.width = width
        self.dots = dots
    }
}
