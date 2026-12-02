import SwiftUI
import UIKit
import Backbone

// MARK: - Loop LCD View

/// Simulation of the E231-era loop-line LCD: stops ride a receding 3D arc as
/// shrinking minute circles, with the next station's transfer guidance on the right.
struct LoopLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let headerHeight: CGFloat = 58
    private static let maxStops = 5
    private static let markerRed = Color(hex: "#D71920")
    private static let markerRedDim = Color(hex: "#8E161B")

    // Stop layout, dialed in by hand.
    private static let stopT: [CGFloat] = [0.2, 0.33, 0.44, 0.53, 0.62]
    private static let stopRadius: [CGFloat] = [10.7, 10.0, 9.5, 8.2, 7.9]
    private static let labelDX: [CGFloat] = [-5, -8, -13, -4, -4.35]
    private static let labelDY: [CGFloat] = [-2, -3, -6, -11, -12]
    private static let labelSize: [CGFloat] = [21.2, 19.7, 18.4, 17.4, 14.5]
    private static let arrowT: CGFloat = 0.14
    private static let nextGold = Color(hex: "#EFC13D")

    // Cubic sweep, ends past the white edges so the panel clips them flat.
    private static let arcNear = CGPoint(x: 114, y: 176)
    private static let arcControl1 = CGPoint(x: 113, y: 60)
    private static let arcControl2 = CGPoint(x: 267, y: -5)
    private static let arcFar = CGPoint(x: 401.4, y: -10.3)

    // Eased taper: hold width through the middle, shed it near the tip.
    private static func arcWidth(_ t: CGFloat) -> CGFloat {
        51.4 - 46.8 * pow(t, 1.15)
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / Self.designWidth
                let language = context.language
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date)
                let markerLit = state.currentStationIndex != nil || context.isLit(period: 0.5)
                VStack(spacing: 0) {
                    header(language: language, phase: phase)
                        .frame(height: Self.headerHeight)
                    arcBody(now: context.date, language: language, markerLit: markerLit)
                        .frame(maxHeight: .infinity)
                }
                .frame(width: Self.designWidth, height: Self.designHeight)
                .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    // MARK: - Header

    private func header(language: TrainLCDLanguage, phase: LCDPhase) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .trailing, spacing: 1) {
                if language.isLatin {
                    Text(verbatim: "for")
                        .font(LCDFont.latin(size: 7.5, weight: .bold))
                        .opacity(0.85)
                        .frame(height: 8)
                    Text(language.destinationName(journey))
                        .font(LCDFont.latin(size: 12, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .frame(height: 13)
                } else {
                    Text(language.destinationName(journey))
                        .font(LCDFont.gothic(size: 12.5, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(height: 13)
                    Text(verbatim: language.directionSuffix)
                        .font(LCDFont.gothic(size: 6.5, weight: .bold))
                        .frame(height: 7)
                }
            }
            .foregroundColor(.white)
            .frame(width: 54, alignment: .trailing)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.leading, 6)
            .padding(.bottom, 3)

            Rectangle()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: lineColor, location: 0.0),
                            .init(color: lineColor.opacity(0.95), location: 0.5),
                            .init(color: arcShadow(lineColor), location: 1.0),
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.28)).frame(width: 1.5)
                }
                .frame(width: 13)
                .padding(.bottom, 3)
                .padding(.leading, 7)

            Text(headlineLabel(language: language, phase: phase))
                .font(language.isLatin ? LCDFont.latin(size: 10, weight: .bold)
                              : LCDFont.gothic(size: 10, weight: .bold))
                .foregroundColor(.white)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 3)
                .padding(.leading, 7)

            spreadName(language: language)
                .frame(maxWidth: .infinity)
                // Cap at the slot height: the gothic name's tall line box
                // would otherwise inflate the row, displacing the flexible
                // and edge-anchored siblings (color bar gap, 次は, 号車).
                .frame(height: Self.headerHeight)
                .padding(.horizontal, namePadding(language: language))
                // Descenders (Mejiro, Nippori) would otherwise graze the bar's
                // bottom edge, so the romaji rides a touch higher than the kanji.
                .offset(y: language.isLatin ? 1 : 3)

            VStack(alignment: .center, spacing: -2) {
                if language.isLatin {
                    Text(verbatim: "Car")
                        .font(LCDFont.latin(size: 6.5, weight: .bold))
                    Text(verbatim: "\(carNumber)")
                        .font(LCDFont.latin(size: 14, weight: .bold))
                } else {
                    Text(verbatim: "\(carNumber)")
                        .font(.system(size: 14, weight: .regular))
                    Text(verbatim: language.carLabel)
                        .font(LCDFont.gothic(size: 6.5, weight: .regular))
                }
            }
            .foregroundColor(.white)
            .modifier(CarNumberSkew())
            .frame(maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, 3)
            .padding(.leading, 8)
            .padding(.trailing, 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Pin to the design height: the gothic name's tall line box would
        // otherwise inflate the header, sinking bottom-anchored items under
        // the arc body and pushing the top row off screen.
        .frame(height: Self.headerHeight)
        .background(
            LinearGradient(
                stops: [
                    .init(color: Color(hex: "#222429"), location: 0.0),
                    .init(color: Color(hex: "#141518"), location: 0.45),
                    .init(color: Color(hex: "#0B0C0E"), location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom
            )
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(hex: "#A5A9B0"))
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private func spreadName(language: TrainLCDLanguage) -> some View {
        if let station = headlineStation {
            if language.isLatin {
                HorizontallySquashed {
                    Text(language.name(station))
                        .font(LCDFont.latin(size: 46, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            } else {
                let chars = Array(language.name(station))
                // Four kanji only fit at full height once the gaps tighten and
                // the glyphs give up a few points — otherwise they squash.
                let wide = chars.count >= 4
                HorizontallySquashed {
                    HStack(spacing: wide ? 5 : 90 / CGFloat(max(chars.count, 2))) {
                        ForEach(chars.indices, id: \.self) { i in
                            Text(String(chars[i]))
                                .font(LCDFont.gothic(size: wide ? 42 : 46, weight: .heavy))
                                .foregroundColor(.white)
                        }
                    }
                }
            }
        }
    }

    /// The name slot's side inset; four-kanji names need the extra room.
    private func namePadding(language: TrainLCDLanguage) -> CGFloat {
        if language.isLatin { return 6 }
        return (headlineStation?.name.count ?? 0) >= 4 ? 8 : 22
    }

    // MARK: - Arc Body

    private func arcBody(now: Date, language: TrainLCDLanguage, markerLit: Bool) -> some View {
        let stops = arcStops(now: now)
        let mirrored = orientation == .right

        return ZStack {
            Canvas { ctx, size in
                func x(_ p: CGPoint) -> CGPoint {
                    mirrored ? CGPoint(x: size.width - p.x, y: p.y) : p
                }

                let samples = 25
                func bandPath(from t0: CGFloat, to t1: CGFloat,
                              upperScale: CGFloat = 1.0, lowerScale: CGFloat = 1.0) -> Path {
                    var upperEdge: [CGPoint] = []
                    var lowerEdge: [CGPoint] = []
                    for i in 0...samples {
                        let t = t0 + (t1 - t0) * CGFloat(i) / CGFloat(samples)
                        let p = arcPoint(t)
                        let n = arcNormal(t)
                        let half = Self.arcWidth(t) / 2
                        upperEdge.append(x(CGPoint(x: p.x - n.x * half * upperScale,
                                                   y: p.y - n.y * half * upperScale)))
                        lowerEdge.append(x(CGPoint(x: p.x + n.x * half * lowerScale,
                                                   y: p.y + n.y * half * lowerScale)))
                    }
                    var band = Path()
                    band.move(to: upperEdge[0])
                    for p in upperEdge.dropFirst() { band.addLine(to: p) }
                    for p in lowerEdge.reversed() { band.addLine(to: p) }
                    band.closeSubpath()
                    return band
                }
                func shadowPath(from t0: CGFloat, to t1: CGFloat) -> Path {
                    var shadow = Path()
                    for i in 0...samples {
                        let t = t0 + (t1 - t0) * CGFloat(i) / CGFloat(samples)
                        let p = arcPoint(t)
                        let n = arcNormal(t)
                        let offset = Self.arcWidth(t) / 2 + 1.0
                        let point = x(CGPoint(x: p.x + n.x * offset, y: p.y + n.y * offset))
                        if i == 0 { shadow.move(to: point) } else { shadow.addLine(to: point) }
                    }
                    return shadow
                }
                /// The junction stop before `index`, where the colour turns.
                func boundaryT(_ index: Int) -> CGFloat {
                    Self.stopT[min(max(index - 1, 0), Self.stopT.count - 1)]
                }

                // One run per line ridden, so the arc changes colour where the
                // train changes line — a 乗り換え or a 直通 junction.
                let runs = LCDBandSegments.runs(stops.map(\.station), fallback: lineColor)
                for run in runs.isEmpty ? [(color: lineColor, range: 0...0)] : runs {
                    // A hair of overlap, or the runs leave a seam between them.
                    let t0 = run.range.lowerBound == 0 ? 0 : boundaryT(run.range.lowerBound) - 0.004
                    let t1 = run.range.upperBound >= stops.count - 1
                        ? 1 : boundaryT(run.range.upperBound + 1)
                    // Clean uniform line color with crisp lower shadow edge.
                    ctx.fill(bandPath(from: t0, to: t1), with: .color(run.color))
                    ctx.stroke(
                        shadowPath(from: t0, to: t1), with: .color(arcShadow(run.color)),
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .butt)
                    )
                }

                for (index, stop) in stops.enumerated() {
                    let t = Self.stopT[min(index, Self.stopT.count - 1)]
                    let p = x(arcPoint(t))
                    let radius = Self.stopRadius[min(index, Self.stopRadius.count - 1)]
                    let circleRect = CGRect(
                        x: p.x - radius, y: p.y - radius,
                        width: radius * 2, height: radius * 2
                    )
                    if index == 0 {
                        ctx.fill(
                            Path(ellipseIn: circleRect),
                            with: .linearGradient(
                                Gradient(colors: [Color(hex: "#FFE066"), Self.nextGold, Color(hex: "#D49B12")]),
                                startPoint: CGPoint(x: p.x, y: p.y - radius),
                                endPoint: CGPoint(x: p.x, y: p.y + radius)
                            )
                        )
                        ctx.stroke(
                            Path(ellipseIn: circleRect),
                            with: .color(.white),
                            lineWidth: 1.6
                        )
                    } else {
                        ctx.fill(
                            Path(ellipseIn: circleRect),
                            with: .linearGradient(
                                Gradient(colors: [.white, Color(hex: "#ECEFF2")]),
                                startPoint: CGPoint(x: p.x, y: p.y - radius),
                                endPoint: CGPoint(x: p.x, y: p.y + radius)
                            )
                        )
                        ctx.stroke(
                            Path(ellipseIn: circleRect),
                            with: .color(.black.opacity(0.15)),
                            lineWidth: 0.6
                        )
                    }

                    if let minutes = stop.minutes {
                        ctx.draw(
                            ctx.resolve(
                                Text(verbatim: "\(minutes)")
                                    .font(.system(size: radius * 0.95, weight: .heavy).monospacedDigit())
                                    .foregroundColor(.black)
                            ),
                            at: p
                        )
                    }
                    let clearance = Self.arcWidth(t) / 2 + 7
                    if index == stops.count - 1 {
                        // On the arc's centerline just past the last bubble, so it
                        // follows the band instead of drifting off its lower edge.
                        let unit = language.isLatin ? "(min)" : "(\(language.minuteLabel))"
                        ctx.draw(
                            ctx.resolve(
                                Text(verbatim: unit)
                                    .font(language.isLatin ? LCDFont.latin(size: 5.5, weight: .bold)
                                                  : LCDFont.gothic(size: 5.5, weight: .bold))
                                    .foregroundColor(.black)
                            ),
                            at: x(arcPoint(t + 0.05)),
                            anchor: .center
                        )
                    }

                    let labelDX = Self.labelDX[min(index, Self.labelDX.count - 1)]
                    let labelDY = Self.labelDY[min(index, Self.labelDY.count - 1)]
                    let labelSize = Self.labelSize[min(index, Self.labelSize.count - 1)]
                    let name = ctx.resolve(
                        language.isLatin
                            ? Text(language.name(stop.station))
                                .font(LCDFont.latin(size: labelSize * 0.8, weight: .bold))
                                .foregroundColor(.black)
                            : Text(language.name(stop.station))
                                .font(LCDFont.gothic(size: labelSize, weight: .bold))
                                .foregroundColor(.black)
                    )
                    let labelPoint = CGPoint(
                        x: p.x + (mirrored ? clearance - labelDX : -clearance + labelDX),
                        y: p.y + labelDY
                    )
                    let labelAnchor: UnitPoint = mirrored ? .leading : .trailing
                    let labelRoom = mirrored
                        ? size.width - labelPoint.x - 4
                        : labelPoint.x - 4
                    let nameWidth = name.measure(in: CGSize(width: 1000, height: 1000)).width
                    let labelScale = nameWidth > labelRoom && labelRoom > 0
                        ? labelRoom / nameWidth : 1
                    if labelScale < 1 {
                        ctx.drawLayer { layer in
                            layer.translateBy(x: labelPoint.x, y: labelPoint.y)
                            layer.scaleBy(x: labelScale, y: 1)
                            layer.draw(name, at: .zero, anchor: labelAnchor)
                        }
                    } else {
                        ctx.draw(name, at: labelPoint, anchor: labelAnchor)
                    }
                }

                let markerCenter = x(arcPoint(Self.arrowT))
                let sx: CGFloat = mirrored ? -1 : 1
                let chevron: [CGPoint] = [
                    CGPoint(x: -15, y: 0),
                    CGPoint(x: 0, y: -6),
                    CGPoint(x: 15, y: 0),
                    CGPoint(x: 15, y: 12),
                    CGPoint(x: 0, y: 6),
                    CGPoint(x: -15, y: 12),
                ]
                var marker = Path()
                marker.move(to: CGPoint(x: sx * chevron[0].x, y: chevron[0].y))
                for p in chevron.dropFirst() {
                    marker.addLine(to: CGPoint(x: sx * p.x, y: p.y))
                }
                marker.closeSubpath()
                ctx.drawLayer { layer in
                    layer.translateBy(x: markerCenter.x, y: markerCenter.y)
                    layer.rotate(by: .degrees(mirrored ? -24 : 24))
                    let fillTop = markerLit ? Color(hex: "#F2262E") : Self.markerRedDim
                    let fillBottom = markerLit ? Self.markerRed : Color(hex: "#610D10")
                    layer.fill(
                        marker,
                        with: .linearGradient(
                            Gradient(colors: [fillTop, fillBottom]),
                            startPoint: CGPoint(x: 0, y: -6),
                            endPoint: CGPoint(x: 0, y: 12)
                        )
                    )
                    layer.stroke(marker, with: .color(.white), lineWidth: 1.8)
                }
            }

            transferPanel(language: language)
                .frame(
                    maxWidth: .infinity, maxHeight: .infinity,
                    alignment: mirrored ? .bottomLeading : .bottomTrailing
                )
                .padding(.bottom, 13)
                .padding(mirrored ? .leading : .trailing, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        // The arc bezier overshoots the top edge; on screen the Canvas clips
        // it, but ImageRenderer (share/PiP frames) does not — clip explicitly.
        .clipped()
        .overlay(alignment: .bottomTrailing) {
            Text(verbatim: "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。")
                .font(LCDFont.gothic(size: 5.5))
                .foregroundColor(.black.opacity(0.55))
                .padding(.trailing, 5)
                .padding(.bottom, 2)
        }
    }

    private func arcPoint(_ t: CGFloat) -> CGPoint {
        let mt = 1 - t
        let a = mt * mt * mt
        let b = 3 * mt * mt * t
        let c = 3 * mt * t * t
        let d = t * t * t
        return CGPoint(
            x: a * Self.arcNear.x + b * Self.arcControl1.x + c * Self.arcControl2.x + d * Self.arcFar.x,
            y: a * Self.arcNear.y + b * Self.arcControl1.y + c * Self.arcControl2.y + d * Self.arcFar.y
        )
    }

    private func arcShadow(_ base: Color) -> Color {
        let ui = UIColor(base)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else {
            return base
        }
        return Color(hue: h, saturation: s, brightness: b * 0.55, opacity: a)
    }

    private func arcTangent(_ t: CGFloat) -> CGPoint {
        let mt = 1 - t
        let a = 3 * mt * mt
        let b = 6 * mt * t
        let c = 3 * t * t
        let dx = a * (Self.arcControl1.x - Self.arcNear.x)
            + b * (Self.arcControl2.x - Self.arcControl1.x)
            + c * (Self.arcFar.x - Self.arcControl2.x)
        let dy = a * (Self.arcControl1.y - Self.arcNear.y)
            + b * (Self.arcControl2.y - Self.arcControl1.y)
            + c * (Self.arcFar.y - Self.arcControl2.y)
        let length = max(sqrt(dx * dx + dy * dy), 0.001)
        return CGPoint(x: dx / length, y: dy / length)
    }

    private func arcNormal(_ t: CGFloat) -> CGPoint {
        let tangent = arcTangent(t)
        return CGPoint(x: -tangent.y, y: tangent.x)
    }

    // MARK: - Transfer Panel

    @ViewBuilder
    private func transferPanel(language: TrainLCDLanguage) -> some View {
        if let station = headlineStation {
            let lines = transfers(at: station)
            if !lines.isEmpty {
                let align: HorizontalAlignment = orientation == .right ? .leading : .trailing
                VStack(alignment: align, spacing: 2.5) {
                    VStack(alignment: align, spacing: 2) {
                        Text(verbatim: transferStationTitle(station, language: language))
                            .font(language.isLatin ? LCDFont.latin(size: 8.5, weight: .bold)
                                          : LCDFont.gothic(size: 9, weight: .heavy))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(height: 10)
                        Text(verbatim: transferGuideLabel(language: language))
                            .font(language.isLatin ? LCDFont.latin(size: 7, weight: .medium)
                                          : LCDFont.gothic(size: 7.5, weight: .regular))
                            .foregroundColor(.black.opacity(0.75))
                            .frame(height: 8)
                    }
                    .padding(.bottom, 2)

                    Rectangle()
                        .fill(lineColor.opacity(0.65))
                        .frame(width: 72, height: 1)
                        .padding(.bottom, 1)

                    ForEach(lines) { line in
                        HStack(spacing: 4) {
                            LineSymbolBadge(symbol: line.lineSymbol, color: line.color, dimension: 9,
                                            styleOverride: line.badgeStyleId, lineId: line.id)
                            Text(language.lineName(line))
                                .font(language.isLatin ? LCDFont.latin(size: 6.8, weight: .bold)
                                              : LCDFont.gothic(size: 7, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                    }
                }
                .foregroundColor(.black)
                .frame(width: 96, alignment: orientation == .right ? .leading : .trailing)
            }
        }
    }

    private func transferStationTitle(_ station: Station, language: TrainLCDLanguage) -> String {
        switch language {
        case .ja: return "\(station.name)駅"
        case .en: return station.nameEn.isEmpty ? station.name : station.nameEn
        case .zh: return "\(language.name(station))站"
        case .ko: return "\(language.name(station))역"
        }
    }

    private func transferGuideLabel(language: TrainLCDLanguage) -> String {
        switch language {
        case .ja: return "乗換えのご案内"
        case .en: return "Transfer Guide"
        case .zh: return "换乘指南"
        case .ko: return "환승 안내"
        }
    }

    // MARK: - Data

    private struct ArcStop: Identifiable {
        let id: String
        let station: Station
        let minutes: Int?
    }

    /// Nearest first; while dwelling the current station leads ("ただいま"),
    /// else the nearest upcoming stop leads ("次は").
    private func arcStops(now: Date) -> [ArcStop] {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return [] }
        let entries = Dictionary(
            journey.journeyTimetable.map { ($0.stationId, $0) },
            uniquingKeysWith: { a, _ in a }
        )
        let dwellIndex = state.currentStationIndex.map { max(0, min($0, stations.count - 1)) }
        let ref = dwellIndex ?? max(0, min(state.segmentFrom, stations.count - 1))
        let nowSec = journey.railSeconds(at: now)
        let delaySec = state.delayMinutes * 60

        var result: [ArcStop] = []
        if let dwell = dwellIndex {
            result.append(ArcStop(id: stations[dwell].id, station: stations[dwell], minutes: nil))
        }
        result.append(contentsOf:
            stations[min(ref + 1, stations.count)...]
                .compactMap { station -> ArcStop? in
                    guard let entry = entries[station.id] else { return nil }
                    let arr = entry.arrivalSeconds() ?? entry.departureSeconds()
                    return ArcStop(
                        id: station.id,
                        station: station,
                        minutes: arr.map { max(0, ($0 + delaySec - nowSec + 59) / 60) }
                    )
                }
        )
        return Array(result.prefix(Self.maxStops))
    }

    private func headlineLabel(language: TrainLCDLanguage, phase: LCDPhase) -> String {
        language.headline(phase) { japanese(phase: $0) }
    }

    private func japanese(phase: LCDPhase) -> String {
        switch phase {
        case .next: return "次は"
        case .approaching: return "まもなく"
        case .dwelling: return "ただいま"
        }
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }

    /// No car data exists; derive a stable 1...10 from the journey ID.
    private var carNumber: Int {
        Int(journey.id.uuid.0 % 10) + 1
    }

    private func transfers(at station: Station) -> [TrainLine] {
        guard !journey.line.isCustom else { return [] }
        let ridden = Set(journey.line.id.split(separator: "+").map(String.init))
        return Array(
            StaticTrainData.trainLines(atStationNamed: station.name)
                .filter { !ridden.contains($0.id) }
                .prefix(6)
        )
    }

    private struct CarNumberSkew: GeometryEffect {
        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(
                a: 1, b: 0, c: -0.18, d: 1,
                tx: 0.18 * size.height / 2, ty: 0
            ))
        }
    }
}


