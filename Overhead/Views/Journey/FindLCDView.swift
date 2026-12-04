import SwiftUI
import Backbone

// MARK: - FIND LCD View

/// Simulation of the NYC subway R160 FIND display: route bullet + next stop left, LED strip map right.
struct FindLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16
    private static let leftWidth: CGFloat = 104
    private static let maxStops = 9
    private static let headerBlue = Color(hex: "#163A6B")
    private static let ledGreen = Color(hex: "#29E832")
    private static let ledGreenCore = Color(hex: "#B8FFBA")
    private static let ledAmber = Color(hex: "#FF5A1F")
    private static let ledAmberCore = Color(hex: "#FFD2B8")
    private static let ledAmberDim = Color(hex: "#5C1E0B")
    private static let toOrange = Color(hex: "#F0A500")
    private static let stripWhite = Color(hex: "#D9D9D9")
    private static let fascia = Color(hex: "#101215")

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / Self.designWidth
            HStack(spacing: 0) {
                leftColumn
                    .frame(width: Self.leftWidth)
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#383B40"), Color(hex: "#1C1E22"), Color(hex: "#32353A")],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(width: 2.5)
                strip
                    .frame(maxWidth: .infinity)
            }
            .frame(width: Self.designWidth, height: Self.designHeight)
            .background(Self.fascia)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    // MARK: - Left Column

    private var leftColumn: some View {
        let dwelling = state.currentStationIndex != nil
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: dwelling ? "This Stop:" : "Next Stop:")
                .font(.custom("HelveticaNeue-Bold", size: 9.5))
                .foregroundColor(.white)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#1F4D8C"), Self.headerBlue],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.18)).frame(height: 0.6)
                }

            VStack(alignment: .leading, spacing: 7) {
                bullet
                Text(headlineStation?.nameEn ?? "")
                    .font(.custom("HelveticaNeue-Bold", size: 14))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 8)
            .padding(.top, 9)

            Spacer(minLength: 0)

            Text(verbatim: "to \(journey.destinationNameEn.uppercased())")
                .font(.custom("HelveticaNeue-Bold", size: 8.5))
                .foregroundColor(Self.toOrange)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
        .background(Color(hex: "#08090B"))
    }

    private var bullet: some View {
        LineSymbolBadge(symbol: journey.line.lineSymbol, color: lineColor, dimension: 26,
                        styleOverride: journey.line.badgeStyleId, lineId: journey.line.id)
    }

    // MARK: - Strip Map

    private var strip: some View {
        let stops = upcomingStops
        let dwelling = state.currentStationIndex != nil
        let transferMap = stops.map { transfers(at: $0) }
        return LCDTimeline(every: 0.5) { context in
            Canvas { ctx, size in
                let blinkOn = dwelling || context.isLit(period: 0.5)
                let lineY = size.height - 62
                let mirrored = orientation == .left
                let leadInset: CGFloat = mirrored ? 30 : 14
                let trailInset: CGFloat = mirrored ? 14 : 30

                // Subtle matte strip-map backplate border.
                let plateRect = CGRect(x: 4, y: 5, width: size.width - 8, height: size.height - 10)
                ctx.fill(Path(roundedRect: plateRect, cornerRadius: 3), with: .color(Color(hex: "#0B0C0E")))
                ctx.stroke(Path(roundedRect: plateRect, cornerRadius: 3),
                           with: .color(Color.white.opacity(0.08)), lineWidth: 0.6)

                var line = Path()
                line.move(to: CGPoint(x: 10, y: lineY))
                line.addLine(to: CGPoint(x: size.width - 10, y: lineY))
                ctx.stroke(line, with: .color(Self.stripWhite), lineWidth: 2.5)

                let step = stops.count > 1
                    ? (size.width - leadInset - trailInset) / CGFloat(stops.count - 1)
                    : 0
                for (index, stop) in stops.enumerated() {
                    let slot = mirrored ? stops.count - 1 - index : index
                    let x = leadInset + CGFloat(slot) * step

                    // Recessed dark LED socket ring.
                    let socketRect = CGRect(x: x - 5, y: lineY - 5, width: 10, height: 10)
                    ctx.fill(Path(ellipseIn: socketRect), with: .color(Color(hex: "#050607")))
                    ctx.stroke(Path(ellipseIn: socketRect), with: .color(Color.white.opacity(0.2)), lineWidth: 0.5)

                    let isNext = index == 0
                    let lit = !isNext || blinkOn
                    let dotRect = CGRect(x: x - 3.6, y: lineY - 3.6, width: 7.2, height: 7.2)
                    let activeColor = isNext ? Self.ledAmber : Self.ledGreen
                    let coreColor = isNext ? Self.ledAmberCore : Self.ledGreenCore
                    let dimColor = Self.ledAmberDim

                    if lit {
                        // Outer LED bloom halo.
                        ctx.fill(
                            Path(ellipseIn: dotRect.insetBy(dx: -3.2, dy: -3.2)),
                            with: .color(activeColor.opacity(0.22))
                        )
                        ctx.fill(
                            Path(ellipseIn: dotRect.insetBy(dx: -1.4, dy: -1.4)),
                            with: .color(activeColor.opacity(0.32))
                        )
                        // Saturated LED body + bright core.
                        ctx.fill(Path(ellipseIn: dotRect), with: .color(activeColor))
                        ctx.fill(
                            Path(ellipseIn: dotRect.insetBy(dx: 1.8, dy: 1.8)),
                            with: .color(coreColor.opacity(0.85))
                        )
                    } else {
                        ctx.fill(Path(ellipseIn: dotRect), with: .color(dimColor))
                    }

                    // Small transfer route bullets under the line, like real R160 FIND.
                    let xfers = transferMap[index]
                    for (tIdx, tLine) in xfers.enumerated() {
                        let ty = lineY + 11 + CGFloat(tIdx) * 8.5
                        let bRect = CGRect(x: x - 3.5, y: ty - 3.5, width: 7, height: 7)
                        ctx.fill(Path(ellipseIn: bRect), with: .color(tLine.color))
                        if !tLine.lineSymbol.isEmpty {
                            let sym = ctx.resolve(
                                Text(verbatim: String(tLine.lineSymbol.prefix(2)))
                                    .font(.custom("Hind-Bold", fixedSize: 4.8))
                                    .foregroundColor(.white)
                            )
                            ctx.draw(sym, at: CGPoint(x: x, y: ty), anchor: .center)
                        }
                    }

                    let name = ctx.resolve(
                        Text(stop.nameEn)
                            .font(.custom(isNext ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium", size: 7.5))
                            .foregroundColor(isNext ? .white : Color(hex: "#E2E4E8"))
                    )
                    ctx.drawLayer { layer in
                        layer.translateBy(x: mirrored ? x - 1 : x + 1, y: lineY - 9)
                        layer.rotate(by: .degrees(mirrored ? 42 : -42))
                        layer.draw(name, at: .zero, anchor: mirrored ? .bottomTrailing : .bottomLeading)
                    }
                }

                // Illuminated direction chevron on the strip line.
                let dirX = mirrored ? 13.0 : size.width - 13.0
                let dirArrow = ctx.resolve(
                    Text(verbatim: mirrored ? "◀" : "▶")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundColor(Self.ledGreen)
                )
                ctx.draw(dirArrow, at: CGPoint(x: dirX, y: lineY), anchor: .center)

                let arrowText = mirrored
                    ? "◄ \(journey.destinationNameEn.uppercased())"
                    : "\(journey.destinationNameEn.uppercased()) ►"
                ctx.draw(
                    Text(verbatim: arrowText)
                        .font(.custom("HelveticaNeue-Bold", size: 8))
                        .foregroundColor(Self.stripWhite),
                    at: CGPoint(
                        x: mirrored ? 10 : size.width - 10,
                        y: size.height - 16
                    ),
                    anchor: mirrored ? .leading : .trailing
                )
            }
        }
    }

    private func transfers(at station: Station) -> [TrainLine] {
        guard !journey.line.isCustom else { return [] }
        let ridden = Set(journey.line.id.split(separator: "+").map(String.init))
        return Array(
            StaticTrainData.trainLines(atStationNamed: station.name)
                .filter { !ridden.contains($0.id) }
                .prefix(2)
        )
    }

    // MARK: - Data

    /// The next stops in travel order, starting with the immediate next.
    private var upcomingStops: [Station] {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return [] }
        let entries = Dictionary(
            journey.journeyTimetable.map { ($0.stationId, $0) },
            uniquingKeysWith: { a, _ in a }
        )
        let ref = max(0, min(state.currentStationIndex ?? state.segmentFrom, stations.count - 1))
        return Array(
            stations[min(ref + 1, stations.count)...]
                .filter { entries[$0.id] != nil }
                .prefix(Self.maxStops)
        )
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return stations[max(0, min(index, stations.count - 1))]
    }
}
