import SwiftUI
import UIKit
import Backbone

// MARK: - Tube LCD View

struct TubeLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color

    private static let designWidth: CGFloat = 360
    private static let gridColumns = 150
    private static let gridRows = MonoLEDRaster.rows
    private static let dotPitch: CGFloat = 2.2
    private static let bezelX: CGFloat = (designWidth - CGFloat(gridColumns) * dotPitch) / 2
    private static let bezelY: CGFloat = 9
    private static let designHeight: CGFloat = CGFloat(gridRows) * dotPitch + bezelY * 2
    private static let staticPageSeconds: Double = 3.6
    private static let scrollDotsPerSecond: Double = 42
    private static let amber = Color(hex: "#FF8E00")
    private static let amberCore = Color(hex: "#FFE099")
    private static let offAmber = Color(hex: "#211709")

    @MainActor private static var pageCache: [String: [TubePage]] = [:]

    var body: some View {
        let pages = currentPages
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "#120D07"), Color(hex: "#090603")],
                    startPoint: .top, endPoint: .bottom
                )
                offDots
                onDots(pages)
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.055), location: 0.0),
                        .init(color: .white.opacity(0.015), location: 0.35),
                        .init(color: .clear, location: 0.44),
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
            for row in 0..<Self.gridRows {
                for col in 0..<Self.gridColumns {
                    ctx.fill(
                        Path(ellipseIn: Self.dotRect(col: col, row: row)),
                        with: .color(Self.offAmber)
                    )
                }
            }
        }
    }

    private func onDots(_ pages: [TubePage]) -> some View {
        LCDTimeline(animationInterval: 1.0 / 30.0) { context in
            Canvas { ctx, _ in
                guard !pages.isEmpty else { return }
                let (page, columnOffset, shown) = frame(at: context.date, pages: pages,
                                                        reduceMotion: context.reduceMotion)
                for col in 0..<Self.gridColumns {
                    let sourceColumn = col + columnOffset
                    guard shown.contains(sourceColumn) else { continue }
                    for row in 0..<Self.gridRows where page.raster.isOn(column: sourceColumn, row: row) {
                        let rect = Self.dotRect(col: col, row: row)
                        ctx.fill(
                            Path(ellipseIn: rect.insetBy(dx: -Self.dotPitch * 0.45, dy: -Self.dotPitch * 0.45)),
                            with: .color(Self.amber.opacity(0.24))
                        )
                        ctx.fill(
                            Path(ellipseIn: rect),
                            with: .color(Self.amber)
                        )
                        ctx.fill(
                            Path(ellipseIn: rect.insetBy(dx: rect.width * 0.28, dy: rect.height * 0.28)),
                            with: .color(Self.amberCore.opacity(0.65))
                        )
                    }
                }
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

    private func frame(at date: Date, pages: [TubePage], reduceMotion: Bool) -> (TubePage, Int, Range<Int>) {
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

    private func duration(of page: TubePage, reduceMotion: Bool) -> Double {
        guard page.scrolls else { return Self.staticPageSeconds }
        return reduceMotion
            ? Double(staticWindows(of: page).count) * Self.staticPageSeconds
            : Double(page.raster.width + Self.gridColumns) / Self.scrollDotsPerSecond
    }

    private func staticWindows(of page: TubePage) -> [Range<Int>] {
        LCDRasterPaging.windows(width: page.raster.width, visible: Self.gridColumns) { column in
            (0..<Self.gridRows).allSatisfy { !page.raster.isOn(column: column, row: $0) }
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

    private var currentPages: [TubePage] {
        let key = pageKey
        if let cached = Self.pageCache[key] { return cached }
        let built = buildPages()
        Self.pageCache[key] = built
        return built
    }

    private func buildPages() -> [TubePage] {
        guard let station = headlineStation else { return [] }
        let dwelling = state.currentStationIndex != nil
        let destEn = journey.destinationNameEn
        var pages: [TubePage] = []
        pages.append(TubePage(text: dwelling
            ? "This station is \(station.nameEn)"
            : "Next station: \(station.nameEn)"))
        pages.append(TubePage(text: "This train is for \(destEn)"))
        if state.delayMinutes > 0 {
            pages.append(TubePage(text: "This train is delayed by approx. \(state.delayMinutes) min"))
        }
        return pages.map { page in
            page.raster.width > Self.gridColumns
                ? TubePage(text: page.text, scrolls: true)
                : page
        }
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }
}

// MARK: - Tube Page

private struct TubePage {
    let text: String
    let scrolls: Bool
    let raster: MonoLEDRaster

    init(text: String, scrolls: Bool = false) {
        self.text = text
        self.scrolls = scrolls
        self.raster = MonoLEDRaster(text: text)
    }
}

// MARK: - Mono LED Raster

private struct MonoLEDRaster {
    static let rows = 16

    let width: Int
    private let dots: [Bool]

    func isOn(column: Int, row: Int) -> Bool {
        dots[row * width + column]
    }

    init(text: String) {
        // Rendered 2× with antialiasing, then downsampled by coverage —
        // aliasing directly makes each stem a 1-or-2 dot lottery.
        let font = UIFont(name: "HelveticaNeue-Medium", size: 26)
            ?? UIFont.systemFont(ofSize: 26, weight: .medium)

        let attributed = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: UIColor.white,
        ])

        let width = max(1, Int(ceil(attributed.size().width / 2)))
        let height = Self.rows

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: width * 2, height: height * 2), format: format
        ).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width * 2, height: height * 2))
            // Baseline pinned to (2×) row 28 = dot row 14.
            attributed.draw(at: CGPoint(x: 0, y: 28 - font.ascender))
        }

        var dots = [Bool](repeating: false, count: width * height)
        if let cg = image.cgImage,
           let data = cg.dataProvider?.data,
           let bytes = CFDataGetBytePtr(data) {
            let bytesPerRow = cg.bytesPerRow
            let bytesPerPixel = cg.bitsPerPixel / 8
            for row in 0..<height {
                for col in 0..<width {
                    var sum = 0
                    for dy in 0..<2 {
                        for dx in 0..<2 {
                            let y = row * 2 + dy, x = col * 2 + dx
                            guard y < cg.height, x < cg.width else { continue }
                            let p = y * bytesPerRow + x * bytesPerPixel
                            sum += max(Int(bytes[p]), Int(bytes[p + 2])) + Int(bytes[p + 1])
                        }
                    }
                    // 4 subpixels × 510 max; a dot lights at ~45% coverage.
                    if sum > 900 { dots[row * width + col] = true }
                }
            }
        }
        self.width = width
        self.dots = dots
    }
}
