import SwiftUI
import Backbone

struct WalkLCDOperator: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent

    var body: some View {
        Group {
            switch style {
            case .tokyoMetro:
                MetroWalk(content: content).walkLCDFrame(width: 360, height: 202.5)
            case .hankyu:
                HankyuWalk(content: content).walkLCDFrame(width: 360, height: 100)
            case .mrt:
                MRTWalk(content: content).walkLCDFrame(width: 723, height: 202.5)
            default:
                KeiseiWalk(content: content, wide: style == .keiseiWide)
                    .walkLCDFrame(width: style == .keiseiWide ? 480 : 360, height: 270)
            }
        }
        .environment(\.colorScheme, style == .mrt ? .dark : .light)
    }
}

private extension WalkLCDContent {
    var timeText: String { departureText ?? arrivalText ?? clockText }
    var boardTime: String { departureText ?? arrivalText ?? (isLoading ? minutesText : remainingText) }

    @ViewBuilder
    func prompt(size: CGFloat, color: Color) -> some View {
        if departure != nil {
            label(captionText, size, color: color)
        } else {
            Image(systemName: kind == .toStation ? "tram.fill" : "mappin.and.ellipse")
                .font(.system(size: size + 3, weight: .bold))
                .foregroundStyle(color)
        }
    }
    var detailText: String {
        if kind == .toStation { return departureStatus ?? trainText }
        return isLoading ? captionText : remainingText
    }

    func label(_ value: String, _ size: CGFloat, color: Color = .black,
               anchor: UnitPoint = .center, weight: Font.Weight = .bold) -> some View {
        LCDMapLabel(text: value, font: LCDFont.label(language, size: size, weight: weight),
                    color: color, anchor: anchor)
    }

    @ViewBuilder
    func destination(size: CGFloat, height: CGFloat, color: Color, anchor: UnitPoint = .center,
                     weight: Font.Weight = .bold) -> some View {
        let rows = destinationText.lcdRows(after: 14)
        if kind == .fromStation && rows.count == 2 {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    label(rows[index], height * 0.40, color: color, anchor: anchor)
                        .frame(height: height / 2)
                }
            }
        } else {
            label(destinationText, size, color: color, anchor: anchor, weight: weight)
        }
    }

    func map(_ palette: WalkRouteMap.Palette) -> WalkRouteMap? {
        path.map { WalkRouteMap(path: $0, progress: progress, palette: palette, endsAtStation: kind == .toStation) }
    }

    var symbol: String { isLoading ? "figure.walk" : symbolName }
}

private struct MetroWalk: View {
    let content: WalkLCDContent
    private var ginza: Bool {
        !content.journey.line.isCustom && content.journey.line.id == "Railway:TokyoMetro.Ginza"
    }
    private var chiyoda: Bool {
        !content.journey.line.isCustom && content.journey.line.id.split(separator: "+").contains("Railway:TokyoMetro.Chiyoda")
    }
    private var largeBadge: Bool {
        content.kind == .toStation && chiyoda && content.station.id.hasPrefix("Station:TokyoMetro.Chiyoda.")
    }
    private var stripHeight: CGFloat { ginza ? 23 : largeBadge ? 22.5 : 25 }
    private let blue = Color(hex: "#1D2088")
    private let red = Color(hex: "#D7000F")

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                content.label(content.minutesText, 13, color: ginza ? .black : .white, weight: .heavy)
                    .modifier(MetroSkewEffect(shear: content.language.isLatin && !ginza ? 0.22 : 0))
                    .padding(.horizontal, 4)
                    .frame(width: 68, height: 19)
                    .background {
                        if !ginza { Color.clear.metalBandGradient(blue).clipShape(RoundedRectangle(cornerRadius: 2)) }
                    }
                content.label(content.departure == nil ? content.captionText : content.trainText, 15,
                              anchor: .leading, weight: .heavy)
                Text(verbatim: content.clockText)
                    .font(LCDFont.latin(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(height: 18)
                    .background(.black.gradient, in: RoundedRectangle(cornerRadius: 3))
            }
            .padding(.horizontal, 6)
            .frame(height: stripHeight)
            .background(MetroLCDView.stripBackground(ginza: ginza, chiyoda: chiyoda, height: stripHeight))
            HStack(spacing: ginza ? 5 : 9) {
                content.prompt(size: ginza ? 14 : 13, color: .black)
                    .padding(.leading, 5)
                    .frame(width: 70, height: 20)
                    .offset(y: 6)
                let code = content.station.stationCode
                if content.kind == .toStation, code.count == 3,
                   (ginza && code.hasPrefix("G")) || (largeBadge && code.hasPrefix("C")) {
                    GinzaHeadlineBadge(code: code, color: content.stationColor)
                        .scaleEffect(ginza ? 1 : 45.0 / 43)
                        .offset(y: ginza ? 2.5 : 1.75)
                } else {
                    content.stationBadge(size: 34)
                }
                content.destination(size: ginza || largeBadge ? 34 : 31, height: 36, color: .black,
                                    weight: ginza || largeBadge ? .bold : .heavy)
                    .padding(.trailing, ginza ? 12 : 22)
            }
            .frame(height: 64 - stripHeight)
            .background(MetroLCDView.headlineBackground(ginza: ginza))
            .clipped()
            .overlay(alignment: .bottom) { MetroLCDView.headlineRule(ginza: ginza, lineColor: content.lineColor) }
            guidance
            HStack(spacing: 8) {
                if content.isLate { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white) }
                content.label(content.boardTime, 16,
                              color: content.isLate ? .white : blue, anchor: .leading)
                    .frame(width: 120)
                content.label(content.detailText, 15, color: content.isLate ? .white : .black, anchor: .trailing)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                if content.isLate { Color.clear.metalBandGradient(red) } else { Color(hex: "#EBEFF5") }
            }
        }
        .background(.white)
        .foregroundStyle(.black)
    }

    private var guidance: some View {
        HStack(spacing: 0) {
            WalkSymbol(name: content.symbol, size: 51, weight: .heavy)
                .foregroundStyle(red)
                .frame(width: 82)
            VStack(spacing: 0) {
                if let distance = content.distanceText {
                    content.label(distance, 37, color: blue, weight: .heavy).frame(height: 44)
                }
                content.label(content.turnText, 18).frame(height: 26)
                if content.isEstimate {
                    content.label(content.language.noWalkingRouteLabel, 13).frame(height: 22)
                }
            }
            .padding(.trailing, 8)
            if let map = content.map(.init(route: content.lineColor, walker: red)) {
                VStack(spacing: 0) {
                    map.padding(.top, 6)
                        .padding(.bottom, content.instructionText == nil ? 6 : 0)
                    if let instruction = content.instructionText {
                        content.label(instruction, 13).frame(height: 22)
                    }
                }
                .frame(width: 147)
                .padding(.trailing, 8)
            }
        }
        .frame(width: content.path == nil ? 253 : nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HankyuWalk: View {
    @Environment(\.self) private var environment
    let content: WalkLCDContent
    private let ink = Color(hex: "#23241F")
    private let red = Color(hex: "#E60012")

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                let tab = UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3)
                content.label(content.minutesText, 12, color: .white, weight: .heavy)
                    .frame(width: 69, height: 14.5)
                    .background(Color(hex: "#1C1D23"), in: tab)
                    .overlay(tab.strokeBorder(.white.opacity(0.8), lineWidth: 0.6))
                content.label(content.departure == nil ? content.captionText : content.trainText, 12, color: .white, anchor: .leading)
                    .frame(width: 110)
                Spacer(minLength: 1)
                HStack(spacing: 2) {
                    if content.isLate {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10)).foregroundStyle(.white)
                    }
                    content.label(content.timeText, 11, color: .white)
                }
                .padding(.horizontal, 2)
                .frame(width: 63, height: 14)
                .background(content.isLate ? red : .clear, in: RoundedRectangle(cornerRadius: 1.5))
                content.label(content.detailText, 11, color: content.isLate ? .white : ink)
                    .padding(.horizontal, 3)
                    .frame(height: 14)
                    .background(content.isLate ? red : Color(hex: "#D6F2FF"), in: RoundedRectangle(cornerRadius: 1.5))
            }
            .padding(.trailing, 4)
            .frame(height: 19)
            .background(HankyuLCDView.headerBackground(journey: content.journey, lineColor: content.lineColor,
                                                      environment: environment, platformGuide: false, compact: false))
            Color(hex: "#8F9296").frame(height: 1)
            HStack(spacing: 6) {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        WalkSymbol(name: content.symbol, size: 36, weight: .heavy)
                            .foregroundStyle(red)
                            .frame(width: 49)
                        VStack(spacing: 0) {
                            if let distance = content.distanceText {
                                content.label(distance, 29, color: ink).frame(height: 35)
                            }
                            content.label(content.turnText, 14, color: ink).frame(height: 20)
                        }
                    }
                    if let instruction = content.instructionText {
                        content.label(instruction, 11, color: ink).frame(height: 16)
                    }
                }
                .frame(width: 155)
                VStack(spacing: 1) {
                    content.prompt(size: 11, color: ink).frame(height: 15)
                    HStack(spacing: 4) {
                        content.destination(size: 24, height: 32, color: ink)
                        if content.kind == .toStation, HankyuLCDView.hasBadge(content.station) {
                            HankyuLCDView.hankyuBadge(content.station, size: 26, lineColor: content.lineColor)
                        } else {
                            content.stationBadge(size: 26)
                        }
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 36)
                    .background(HankyuLCDView.stationPlate)
                    if content.next != nil && content.departure != nil {
                        content.label(content.remainingText, 11, color: ink).frame(height: 15)
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
            .background(HankyuLCDView.mapBackground)
        }
    }
}

private struct MRTWalk: View {
    let content: WalkLCDContent

    var body: some View {
        HStack(spacing: 3) {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    MRTLCDView.orb(fill: MRTLCDView.nextRed, diameter: 84, isFocus: true, upcoming: false)
                        .overlay {
                            WalkSymbol(name: content.symbol, size: 46, weight: .heavy)
                        }
                    VStack(spacing: 0) {
                        if let distance = content.distanceText {
                            content.label(distance, 50, color: .white).frame(height: 58)
                        }
                        content.label(content.turnText.uppercased(), 23, color: MRTLCDView.upcomingGreen)
                            .frame(height: 31)
                    }
                }
                .padding(.horizontal, 22)
                .frame(height: 119)
                content.label(content.captionText, 15, color: .white).frame(height: 21)
                HStack(spacing: 9) {
                    content.stationBadge(size: 32)
                    if content.kind == .fromStation {
                        content.destination(size: 30, height: 46, color: MRTLCDView.headlineCoral)
                    } else {
                        Text(verbatim: content.destinationText.uppercased())
                            .font(LCDFont.label(content.language, size: 30, weight: .bold))
                            .foregroundStyle(MRTLCDView.headlineCoral)
                            .lineLimit(1).minimumScaleFactor(0.35)
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, 12)
            }
            .frame(width: 360, height: 202.5)
            .background(MRTLCDView.panelBlack)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    WalkSymbol(name: "figure.walk", size: 21)
                    content.label(content.minutesText, 21, color: MRTLCDView.trainEndsYellow, anchor: .leading)
                    if content.next != nil {
                        content.label(content.remainingText, 21, color: .white, anchor: .trailing)
                    }
                }
                .font(.system(size: 21, weight: .bold))
                .frame(height: 38)
                if let map = content.map(.init(route: MRTLCDView.upcomingGreen, walked: MRTLCDView.nextRed,
                                               casing: Color(hex: "#8492A8"), end: content.lineColor,
                                               walker: MRTLCDView.nextRed, lineWidth: 5)) {
                    map
                } else if content.isEstimate {
                    content.label(content.language.noWalkingRouteLabel, 24, color: .white)
                } else {
                    content.label(content.kind == .toStation ? content.trainText : content.destinationText, 20, color: .white)
                }
                if content.next != nil, let instruction = content.instructionText {
                    content.label(instruction, 17, color: .white).frame(height: 26)
                }
                HStack(spacing: 6) {
                    if content.isLate { Image(systemName: "exclamationmark.triangle.fill") }
                    content.label(content.timeText, 20, color: .white, anchor: .leading).frame(width: 136)
                    if content.kind == .fromStation && !content.isLoading {
                        Spacer()
                        Image(systemName: "clock")
                        Text(verbatim: content.clockText).font(LCDFont.latin(size: 19, weight: .bold))
                    } else {
                        content.label(content.detailText, 19, color: content.isLate ? .white : MRTLCDView.trainEndsYellow,
                                      anchor: .trailing)
                    }
                }
                .padding(.horizontal, 6)
                .frame(height: 36)
                .background(content.isLate ? Color(hex: "#BD0034") : .clear)
                .padding(.bottom, 5)
            }
            .padding(.horizontal, 12)
            .frame(width: 360, height: 202.5)
            .background(MRTLCDView.panelBlack)
        }
        .foregroundStyle(.white)
        .background(.black)
    }
}

private struct KeiseiWalk: View {
    let content: WalkLCDContent
    let wide: Bool
    private var blue: Color { Color(hex: wide ? "#193184" : "#15305B") }
    private var ink: Color { Color(hex: wide ? "#151F59" : "#11223F") }
    private let red = Color(hex: "#BE2C18")
    private let white = Color(hex: "#FDFDFF")

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                content.label(content.minutesText, 17, color: .white)
                    .padding(.horizontal, 3)
                    .frame(width: wide ? 80 : 64)
                    .background(Color(hex: "#171719"))
                    .overlay(Rectangle().strokeBorder(.white, lineWidth: 0.7))
                content.label(content.departure == nil ? content.captionText : content.trainText, 21, color: ink)
                    .padding(.horizontal, 5)
                    .background(white)
                VStack(spacing: 0) {
                    content.label(content.language.clockLabel, 9, color: ink)
                    content.label(content.clockText, 16, color: ink)
                        .frame(height: 19)
                }
                .frame(width: 55)
                .background(white)
            }
            .padding(2)
            .frame(height: 37)
            .background(blue)
            HStack(spacing: 5) {
                content.prompt(size: 14, color: .white)
                    .frame(width: 61, height: 22)
                    .overlay(alignment: .bottom) { red.frame(height: 1.5) }
                    .offset(y: -6)
                if content.kind == .toStation, !content.station.keiseiDisplayCode.isEmpty {
                    KeiseiLCDView.stationRing(content.station.keiseiDisplayCode, dimension: 40, ink: ink,
                                              badgeInk: ink, wide: wide)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 0.7).padding(-0.7))
                }
                content.destination(size: content.language.isLatin ? 30 : 39, height: 42, color: .white,
                                    anchor: .leading, weight: .semibold)
            }
            .padding(.horizontal, 4)
            .frame(height: 45)
            .background(blue)
            HStack(spacing: 8) {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        WalkSymbol(name: content.symbol, size: wide ? 65 : 55, weight: .heavy)
                            .foregroundStyle(red)
                            .frame(width: wide ? 95 : 77)
                        VStack(spacing: 0) {
                            if let distance = content.distanceText {
                                content.label(distance, wide ? 46 : 38, color: ink).frame(height: 54)
                            }
                            content.label(content.turnText, 20, color: ink).frame(height: 28)
                        }
                    }
                    if let instruction = content.instructionText {
                        content.label(instruction, 15, color: ink)
                            .padding(.horizontal, 5)
                            .frame(height: 27)
                            .background(Color(hex: "#EDF0F6"))
                    }
                }
                if let map = content.map(.init(route: content.lineColor, end: ink, walker: red)) {
                    map.frame(width: wide ? 190 : 127).padding(.vertical, 6)
                }
            }
            .frame(width: content.path == nil ? (wide ? 315 : 260) : nil)
            .padding(.horizontal, 8)
            .frame(height: 136.5)
            runBar
            HStack(spacing: 8) {
                if content.isLate { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white) }
                content.label(content.boardTime, 19,
                              color: content.isLate ? .white : ink, anchor: .leading)
                    .frame(width: 130)
                content.label(content.detailText, 18, color: content.isLate ? .white : ink, anchor: .trailing)
            }
            .padding(.horizontal, 13)
            .frame(height: 37)
            .background(content.isLate ? red : .clear)
            ink.frame(height: 1.5)
        }
        .background(white)
        .foregroundStyle(ink)
    }

    private var runBar: some View {
        GeometryReader { geo in
            if let fraction = content.progressFraction {
                let width = geo.size.width - 48
                Rectangle().fill(.white.opacity(0.45)).frame(width: width * fraction)
                    .offset(x: 24)
                WalkSymbol(name: "figure.walk", size: 7)
                    .foregroundStyle(.white)
                    .frame(width: 19, height: 11)
                    .background(red)
                    .overlay(Rectangle().strokeBorder(.white, lineWidth: 0.8))
                    .position(x: 24 + width * fraction, y: 6.5)
            }
        }
        .frame(height: content.progressFraction == nil ? 3 : 13)
        .background(blue)
        .frame(height: 13)
    }
}
