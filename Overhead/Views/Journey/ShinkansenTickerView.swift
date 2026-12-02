import SwiftUI
import Backbone

// MARK: - Shinkansen Ticker View

/// Simulation of the Tokaido Shinkansen in-deck full-color ticker.
struct ShinkansenTickerView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color

    private static let designWidth: CGFloat = 360
    private static let stripeHeight: CGFloat = 6
    private static let windowHeight: CGFloat = 40
    private static let designHeight: CGFloat = 5 + stripeHeight + 4 + windowHeight + 7
    private static let scrollPointsPerSecond: Double = 55
    private static let bodyBlue = Color(hex: "#1153A6")
    private static let orange = Color(hex: "#FF9A1F")
    private static let red = Color(hex: "#FF4438")

    private struct Segment {
        let text: String
        let color: Color
    }

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            VStack(spacing: 0) {
                Color.clear.frame(height: 5)
                LinearGradient(
                    colors: [Color(hex: "#1964BE"), Self.bodyBlue, Color(hex: "#0C3F82")],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: Self.stripeHeight)
                .shadow(color: .black.opacity(0.16), radius: 0.8, x: 0, y: 0.8)
                Color.clear.frame(height: 4)
                window
                    .frame(height: Self.windowHeight)
                    .padding(.horizontal, 14)
            }
            .frame(width: Self.designWidth, height: Self.designHeight, alignment: .top)
            .background(LinearGradient(
                colors: [Color(hex: "#FBFBF9"), Color(hex: "#E8ECEF")],
                startPoint: .top, endPoint: .bottom
            ))
            .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(Self.designWidth / Self.designHeight, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    private var window: some View {
        let segments = self.segments
        return LCDTimeline(animationInterval: 1.0 / 30.0) { context in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "#08090B")))
                if context.reduceMotion {
                    drawStaticPage(ctx, size: size, segments: segments, at: context.date)
                } else {
                    let resolved = segments.map { segment in
                        ctx.resolve(
                            Text(verbatim: segment.text)
                                .font(LCDFont.gothic(size: 23, weight: .bold))
                                .foregroundColor(segment.color)
                        )
                    }
                    let widths = resolved.map { $0.measure(in: CGSize(width: .greatestFiniteMagnitude, height: size.height)).width }
                    let total = widths.reduce(0, +)
                    let cycle = total + size.width
                    let t = context.date.timeIntervalSinceReferenceDate
                    let offset = (t * Self.scrollPointsPerSecond).truncatingRemainder(dividingBy: cycle)
                    var x = size.width - offset
                    ctx.clip(to: Path(CGRect(origin: .zero, size: size)))

                    // Soft LED bloom pass behind the scrolling full-color text.
                    ctx.drawLayer { glowLayer in
                        glowLayer.addFilter(.blur(radius: 2.2))
                        glowLayer.opacity = 0.55
                        var gx = x
                        for (text, width) in zip(resolved, widths) {
                            if gx + width > 0 && gx < size.width {
                                glowLayer.draw(text, at: CGPoint(x: gx, y: size.height / 2), anchor: .leading)
                            }
                            gx += width
                        }
                    }

                    for (text, width) in zip(resolved, widths) {
                        if x + width > 0 && x < size.width {
                            ctx.draw(text, at: CGPoint(x: x, y: size.height / 2), anchor: .leading)
                        }
                        x += width
                    }
                }

                // Subtle fine LED pixel-pitch matrix mask (N700A/N700S full-color LED look).
                let pitch: CGFloat = 2.0
                var grid = Path()
                var gy: CGFloat = 0
                while gy < size.height {
                    grid.move(to: CGPoint(x: 0, y: gy))
                    grid.addLine(to: CGPoint(x: size.width, y: gy))
                    gy += pitch
                }
                var gx: CGFloat = 0
                while gx < size.width {
                    grid.move(to: CGPoint(x: gx, y: 0))
                    grid.addLine(to: CGPoint(x: gx, y: size.height))
                    gx += pitch
                }
                ctx.stroke(grid, with: .color(.black.opacity(0.36)), lineWidth: 0.65)
            }
        }
        .overlay {
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.08), location: 0.0),
                    .init(color: .white.opacity(0.02), location: 0.32),
                    .init(color: .clear, location: 0.42),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color(hex: "#26292E"), Color(hex: "#585D65")],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 2
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func drawStaticPage(_ ctx: GraphicsContext, size: CGSize, segments: [Segment], at date: Date) {
        func resolve(_ run: LCDTextPaging.Run) -> GraphicsContext.ResolvedText {
            ctx.resolve(
                Text(verbatim: run.text)
                    .font(LCDFont.gothic(size: 23, weight: .bold))
                    .foregroundColor(segments[run.style].color)
            )
        }
        let runs = segments.enumerated().map { LCDTextPaging.Run(text: $0.element.text, style: $0.offset) }
        let pages = LCDTextPaging.pages(runs, width: size.width - 8) {
            resolve($0).measure(in: CGSize(width: .greatestFiniteMagnitude, height: size.height)).width
        }
        guard !pages.isEmpty else { return }
        let index = Int(date.timeIntervalSinceReferenceDate / LCDTextPaging.pageSeconds) % pages.count
        var x: CGFloat = 4
        for run in pages[index] {
            let text = resolve(run)
            ctx.draw(text, at: CGPoint(x: x, y: size.height / 2), anchor: .leading)
            x += text.measure(in: CGSize(width: .greatestFiniteMagnitude, height: size.height)).width
        }
    }

    // MARK: - Message

    private var segments: [Segment] {
        guard let station = headlineStation else { return [] }
        let dwelling = state.currentStationIndex != nil
        let stops = intermediateStops
        var segments: [Segment] = [
            Segment(text: "この電車は、\(strippedLineName)　", color: .white),
            Segment(text: "\(typeNameJa)　\(journey.destinationNameJa)ゆき", color: Self.orange),
            Segment(text: "です。", color: .white),
        ]
        if !stops.isEmpty {
            segments.append(Segment(text: "途中の停車駅は、", color: .white))
            segments.append(Segment(text: stops.map(\.name).joined(separator: "・"), color: Self.orange))
            segments.append(Segment(text: "です。", color: .white))
        }
        if dwelling {
            segments.append(Segment(text: "ただいま、", color: .white))
            segments.append(Segment(text: station.name, color: Self.orange))
            segments.append(Segment(text: "に停車しております。", color: .white))
        } else {
            segments.append(Segment(text: "次は、", color: .white))
            segments.append(Segment(text: station.name, color: Self.orange))
            segments.append(Segment(text: "に停まります。", color: .white))
        }
        if state.delayMinutes > 0 {
            segments.append(Segment(
                text: "　ただいま、約\(state.delayMinutes)分遅れて運転しております。",
                color: Self.red
            ))
        }
        segments.append(Segment(text: "　　　This is the ", color: .white))
        segments.append(Segment(text: typeNameEn, color: Self.orange))
        segments.append(Segment(text: " train bound for ", color: .white))
        segments.append(Segment(text: journey.destinationNameEn, color: Self.orange))
        segments.append(Segment(
            text: dwelling ? ". We are now stopped at " : ". The next stop is ",
            color: .white
        ))
        segments.append(Segment(text: station.nameEn, color: Self.orange))
        segments.append(Segment(text: ".", color: .white))
        if !stops.isEmpty {
            let names = stops.map(\.nameEn)
            let list = names.count == 1 ? names[0]
                : names.dropLast().joined(separator: ", ") + " and " + names.last!
            segments.append(Segment(text: " We will be stopping at ", color: .white))
            segments.append(Segment(text: list, color: Self.orange))
            segments.append(Segment(
                text: " before arriving at \(journey.destinationNameEn).",
                color: .white
            ))
        }
        segments.append(Segment(text: "　　　", color: .white))
        return segments
    }

    /// Upcoming stops excluding the final one — the 途中の停車駅.
    private var intermediateStops: [Station] {
        let stations = journey.journeyStations
        guard stations.count > 1 else { return [] }
        let served = Set(journey.journeyTimetable.map(\.stationId))
        let ref = max(0, min(state.currentStationIndex ?? state.segmentFrom, stations.count - 1))
        return stations[min(ref + 1, stations.count)...]
            .dropLast()
            .filter { served.contains($0.id) }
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

    private var typeNameEn: String {
        journey.service.trainType.rawValue
            .replacingOccurrences(
                of: "([a-z])([A-Z])", with: "$1 $2",
                options: .regularExpression
            )
    }

    /// First leg's line name without a trailing train-type qualifier.
    private var strippedLineName: String {
        let component = journey.line.name.components(separatedBy: "〜").first
            ?? journey.line.name
        let suffixes = ["通勤快速", "特別快速", "各駅停車", "快速", "急行", "特急"]
        for suffix in suffixes
        where component.hasSuffix(suffix) && component.count > suffix.count {
            return String(component.dropLast(suffix.count))
        }
        return component
    }
}
