import SwiftUI
import Backbone

struct WalkLCDFictional: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent
    let orientation: TrainLCDOrientation

    var body: some View {
        let ja = content.showing(.ja)
        if style == .kivotos {
            MillenniumWalk(walk: ja, left: orientation == .left)
        } else {
            ExpressWalk(ja: ja, en: content.showing(.en), neon: style == .neon, left: orientation == .left)
        }
    }
}

private struct WalkStop {
    let turn: WalkPath.Turn?
    let distance: String

    var symbol: String { turn?.symbolName ?? "flag.checkered" }

    func label(_ language: TrainLCDLanguage) -> String {
        turn.map(language.turnLabel) ?? language.walkEndLabel
    }
}

private extension WalkLCDContent {
    var stops: [WalkStop] {
        guard let path else { return [] }
        let first = path.stepIndex(at: progress.along)
        return path.steps.indices.dropFirst(first).prefix(5).map { index in
            let step = path.steps[index]
            return WalkStop(turn: index == path.steps.count - 1 ? nil : step.turn,
                            distance: WalkDistance.text(step.end - progress.along))
        }
    }
}

private struct MillenniumWalk: View {
    let walk: WalkLCDContent
    let left: Bool
    private typealias Panel = MillenniumLCDView

    var body: some View {
        let later = walk.stops.dropFirst().prefix(2).filter { $0.turn != nil }
        let indices = left ? Array(later.indices.reversed()) : Array(later.indices)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(verbatim: walk.minutesText).font(.system(size: 12, weight: .heavy))
                    Text(verbatim: walk.captionText).font(.system(size: 9, weight: .bold))
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .padding(.horizontal, 23)
                .frame(width: 106, height: 34)
                .foregroundStyle(Panel.panelNavy)
                .background(SlantedPlateShape().fill(Panel.plateBlue))
                .overlay(PlateEdgeStripes().stroke(Panel.plateBlue, lineWidth: 1.5))
                walk.stationBadge(size: 20)
                LCDMapLabel(text: walk.destinationText, font: .system(size: 16, weight: .heavy),
                            color: .white, anchor: .leading)
                Text(verbatim: walk.clockText).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            }
            .padding(.horizontal, 10).frame(height: 34)
            HStack(spacing: 0) {
                if left { timing } else { current(expanded: later.isEmpty) }
                ForEach(indices, id: \.self) { index in
                    let stop = later[index]
                    VStack(spacing: 2) {
                        Image(systemName: stop.symbol).font(.system(size: 16, weight: .bold))
                        Text(verbatim: stop.label(.ja)).font(.system(size: 9, weight: .bold))
                        Text(verbatim: stop.distance).font(.system(size: 10, weight: .heavy))
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 16)
                }
                if left { current(expanded: later.isEmpty) } else { timing }
            }
            .foregroundStyle(Panel.panelNavy)
            .background {
                SlantedPlateShape(skew: 56).fill(Panel.plateBlue.opacity(0.22))
                    .overlay(PlateEdgeStripes(skew: 56, gap: 8).stroke(Panel.plateBlue.opacity(0.22), lineWidth: 2.5))
                    .frame(width: 115)
            }
            .background(.white)
            .overlay(alignment: .bottom) {
                if walk.path != nil { band(count: later.count) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .padding([.horizontal, .bottom], 8)
        }
        .background(Panel.panelNavy)
        .environment(\.colorScheme, .light)
        .walkLCDFrame(width: 360, height: 116)
    }

    private func current(expanded: Bool) -> some View {
        VStack(spacing: 0) {
            if let distance = walk.distanceText {
                HStack(spacing: 4) {
                    Image(systemName: walk.symbolName).font(.system(size: 25, weight: .black))
                    Text(verbatim: distance).font(.system(size: 23, weight: .heavy))
                }
                .lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(verbatim: walk.turnText).font(.system(size: 13, weight: .heavy))
            if walk.isEstimate {
                Text(verbatim: walk.language.noWalkingRouteLabel).font(.system(size: 10, weight: .bold))
            }
        }
        .padding(.horizontal, 4).padding(.bottom, walk.path == nil ? 0 : 16)
        .frame(minWidth: 118, maxWidth: expanded ? .infinity : 118, maxHeight: .infinity)
        .background(Panel.highlightYellow)
        .padding(left ? .trailing : .leading, walk.path == nil ? 0 : 17)
    }

    private var timing: some View {
        VStack(spacing: 2) {
            if walk.isLate { Image(systemName: "exclamationmark.triangle.fill") }
            LCDMapLabel(text: walk.departureText ?? walk.arrivalText ?? (walk.kind == .toStation ? walk.trainText : walk.captionText),
                        font: .system(size: 15, weight: .heavy), color: walk.isLate ? Panel.arrowRed : Panel.panelNavy)
                .frame(width: 90, height: 19)
            if let detail = walk.departureStatus ?? (walk.isLoading ? nil : walk.remainingText) {
                Text(verbatim: detail).font(.system(size: 11, weight: .bold))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(walk.isLate ? Panel.arrowRed : Panel.panelNavy)
        .frame(width: 98)
        .padding(.bottom, walk.path == nil ? 0 : 16)
    }

    private func band(count: Int) -> some View {
        let end = WalkSymbol(name: walk.kind == .toStation ? "tram.fill" : "flag.checkered", size: walk.kind == .toStation ? 9 : 8)
            .foregroundStyle(.white)
            .frame(width: 15, height: 15)
            .background(Panel.panelNavy, in: Circle())
            .frame(width: 98)
        let start = HStack(spacing: 0) {
            let arrow = MillenniumArrowShape(pointsLeading: left).fill(Panel.arrowRed)
                .frame(width: 11, height: 10).frame(width: 17)
            if !left { arrow }
            node.frame(minWidth: 118, maxWidth: count == 0 ? .infinity : 118)
            if left { arrow }
        }
        return HStack(spacing: 0) {
            if left { end } else { start }
            ForEach(0..<count, id: \.self) { _ in node.frame(maxWidth: .infinity) }
            if left { start } else { end }
        }
        .background(Panel.bandBlue.frame(height: 2.5))
        .frame(height: 18)
    }

    private var node: some View {
        Circle().fill(.white).strokeBorder(Panel.panelNavy, lineWidth: 1.5).frame(width: 10, height: 10)
    }
}

private struct ExpressWalk: View {
    let ja: WalkLCDContent
    let en: WalkLCDContent
    let neon: Bool
    let left: Bool

    private var accent: Color { Color(hex: neon ? "#55E7CF" : "#F3D58B") }
    private var ink: Color { Color(hex: neon ? "#071A29" : "#101831") }
    private let pink = Color(hex: "#FF6192")

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: 34)
            Rectangle().fill(accent).frame(height: 1.5)
            Group {
                if neon {
                    HStack(spacing: 0) {
                        if let path = ja.path {
                            VStack(spacing: 0) {
                                HStack(spacing: 5) {
                                    LCDPositionArrow(left: false, moving: true)
                                        .fill(pink).frame(width: 13, height: 15).rotationEffect(.degrees(90))
                                    Text(verbatim: ja.captionText).font(LCDFont.gothic(size: 11, weight: .bold))
                                    Spacer(minLength: 0)
                                    Text(verbatim: ja.remainingText).font(LCDFont.latin(size: 13, weight: .bold))
                                }
                                .foregroundStyle(accent).padding(.horizontal, 7).frame(height: 28)
                                .background(accent.opacity(0.13))
                                WalkRouteMap(path: path, progress: ja.progress,
                                             palette: .init(route: accent, walked: .gray, casing: ink,
                                                            end: accent, endSymbol: ink, walker: pink, corner: 0),
                                             endsAtStation: ja.kind == .toStation)
                            }
                            .frame(width: 150).background(.white.opacity(0.055))
                        }
                        direction
                    }
                } else {
                    VStack(spacing: 0) {
                        direction
                        if ja.stops.count > 1 { route }
                    }
                    .background(LinearGradient(colors: [ink, Color(hex: "#253359")],
                                               startPoint: .top, endPoint: .bottom))
                }
            }
            .frame(height: 144)
            footer.frame(height: 23)
        }
        .foregroundStyle(.white)
        .background(ink)
        .environment(\.colorScheme, .dark)
        .walkLCDFrame(width: 360, height: 202.5)
    }

    private var header: some View {
        HStack(spacing: 7) {
            VStack(spacing: 0) {
                Text(verbatim: ja.minutesText).font(LCDFont.gothic(size: 12, weight: .bold))
                Text(verbatim: en.minutesText).font(LCDFont.latin(size: 9, weight: .bold))
            }
            .foregroundStyle(ink).frame(width: 61, height: 27)
            .background(accent, in: RoundedRectangle(cornerRadius: 2))
            ja.stationBadge(size: 25)
            VStack(spacing: 0) {
                LCDMapLabel(text: ja.destinationText, font: LCDFont.gothic(size: 15, weight: .bold),
                            color: .white, anchor: .leading).frame(height: 18)
                LCDMapLabel(text: ja.destinationText == en.destinationText ? en.captionText : en.destinationText,
                            font: LCDFont.latin(size: 10), color: .white, anchor: .leading).frame(height: 12)
            }
            Text(verbatim: ja.clockText).font(LCDFont.latin(size: 15, weight: .bold)).monospacedDigit()
            Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 21)
            WalkSymbol(name: "figure.walk", size: 17).frame(width: 22)
        }
        .lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 8)
    }

    private var direction: some View {
        VStack(spacing: 4) {
            HStack(spacing: 9) {
                if !neon {
                    VStack(spacing: 2) {
                        Image(systemName: "moon.stars.fill").font(.system(size: 14))
                        Text(verbatim: ja.turnText).font(LCDFont.gothic(size: 13, weight: .bold))
                        Text(verbatim: en.turnText).font(LCDFont.latin(size: 10, weight: .bold))
                    }
                    .foregroundStyle(accent).frame(width: ja.isLoading ? 125 : 76)
                    Rectangle().fill(accent.opacity(0.6)).frame(width: 1, height: 48)
                }
                if let distance = ja.distanceText {
                    Image(systemName: ja.symbolName).font(.system(size: 40, weight: .bold)).foregroundStyle(accent)
                    Text(verbatim: distance).font(LCDFont.latin(size: 40, weight: .bold))
                } else {
                    Image(systemName: "map").font(.system(size: 34, weight: .bold))
                }
            }
            .frame(maxWidth: .infinity)
            if neon {
                Text(verbatim: ja.turnText).font(LCDFont.gothic(size: 22, weight: .bold))
                Text(verbatim: en.turnText).font(LCDFont.latin(size: 16, weight: .bold)).foregroundStyle(accent)
            }
            if let instruction = ja.instructionText {
                LCDMapLabel(text: instruction, font: LCDFont.gothic(size: 12, weight: .bold),
                            color: .white).frame(height: 16)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var route: some View {
        let stops = ja.stops
        let indices = left ? Array(stops.indices.reversed()) : Array(stops.indices)
        return HStack(spacing: 0) {
            ForEach(indices, id: \.self) { index in
                let stop = stops[index]
                VStack(spacing: 0) {
                    Text(verbatim: stop.distance).font(LCDFont.latin(size: 11, weight: .bold)).foregroundStyle(accent)
                    ZStack {
                        HStack(spacing: 0) {
                            Rectangle().fill(index == indices.first ? .clear : accent)
                            Rectangle().fill(index == indices.last ? .clear : accent)
                        }.frame(height: 3)
                        if index == 0 {
                            LCDPositionArrow(left: left, moving: true).fill(accent).frame(width: 16, height: 13)
                        } else {
                            Circle().fill(ink).strokeBorder(accent, lineWidth: 2).frame(width: 10, height: 10)
                        }
                    }.frame(height: 16)
                    Text(verbatim: stop.label(.ja)).font(LCDFont.gothic(size: 12, weight: .bold))
                        .foregroundStyle(index == 0 ? accent : .white)
                    Text(verbatim: stop.label(.en)).font(LCDFont.latin(size: 10))
                }
                .frame(maxWidth: 108)
            }
        }
        .padding(.horizontal, 8).frame(height: 68)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if ja.isLate { Image(systemName: "exclamationmark.triangle.fill") }
            if let time = ja.departureText ?? ja.arrivalText {
                Text(verbatim: time).foregroundStyle(ja.isLate ? .white : accent)
                Text(verbatim: en.departureText ?? en.arrivalText ?? "")
                Spacer(minLength: 0)
                if let countdown = ja.departureStatus {
                    Text(verbatim: countdown)
                    Text(verbatim: en.departureStatus ?? "")
                } else if !ja.isLoading {
                    Text(verbatim: ja.remainingText)
                }
            } else {
                Text(verbatim: ja.captionText).foregroundStyle(accent)
                Text(verbatim: en.captionText)
                Spacer(minLength: 0)
                if !ja.isLoading { Text(verbatim: ja.remainingText) }
            }
        }
        .font(LCDFont.gothic(size: 11, weight: .bold))
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 9).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ja.isLate ? Color(hex: "#BD1638") : .white.opacity(0.1))
    }
}
