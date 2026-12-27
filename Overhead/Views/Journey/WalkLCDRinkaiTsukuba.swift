import SwiftUI
import Backbone

struct WalkLCDRinkaiTsukuba: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent

    private var classic: Bool { style == .rinkaiClassic || style == .tsukubaExpressClassic }
    private var wide: Bool { style == .tsukubaExpressFullWidth }
    private var language: TrainLCDLanguage { content.language }
    private var line: Color { content.lineColor }
    private var ink: Color { Color(hex: "#2B3049") }
    private var red: Color { Color(hex: "#CB1424") }
    private var rail: Color { line.rinkaiTint(saturation: 1.3, brightness: 0.81) }

    var body: some View {
        Group {
            switch style {
            case .rinkai, .rinkaiClassic:
                strip.walkLCDFrame(width: 480, height: 92)
            case .rinkai71000:
                rinkaiBoard.walkLCDFrame(width: 360, height: 202.5)
            default:
                txBoard.walkLCDFrame(width: wide ? 512 : 360, height: classic ? 70 : 144)
            }
        }
        .environment(\.colorScheme, .light)
    }

    private func label(_ text: String, _ size: CGFloat, _ color: Color = .black,
                       anchor: UnitPoint = .center) -> some View {
        LCDMapLabel(text: text, font: LCDFont.label(language, size: size, weight: .bold),
                    color: color, anchor: anchor)
    }

    private func destination(_ size: CGFloat, color: Color, tx: Bool = false) -> some View {
        HStack(spacing: 4) {
            if tx, content.kind == .toStation, !content.station.stationCode.isEmpty {
                TsukubaExpressLCDView.stationBadge(content.station, size: size, classic: classic)
            } else if style != .rinkaiClassic {
                content.stationBadge(size: size)
            }
            if content.kind == .fromStation, content.destinationText.count > 13 {
                let name = content.destinationText
                let split = name.index(name.startIndex, offsetBy: name.count / 2)
                let rows = name.lcdRows(after: 13)
                let lines = rows.count == 2 ? rows : [String(name[..<split]), String(name[split...])]
                let rowSize: CGFloat = wide ? 13 : tx ? 10 : style == .rinkai71000 ? 15 : 12
                VStack(spacing: 0) {
                    ForEach(lines.indices, id: \.self) { index in
                        label(lines[index], rowSize, color, anchor: .leading)
                    }
                }
                .padding(.top, tx && !classic ? 3 : 0)
            } else {
                label(content.destinationText, size, color, anchor: .leading)
            }
        }
    }

    private func turn(_ size: CGFloat, color: Color, text: Color) -> some View {
        HStack(spacing: 6) {
            WalkSymbol(name: content.isLoading ? "figure.walk" : content.symbolName, size: size, weight: .black)
                .foregroundStyle(color)
                .frame(width: size * 1.25)
            if let distance = content.distanceText {
                LCDMapLabel(text: distance, font: LCDFont.latin(size: size, weight: .heavy),
                            color: text, anchor: .leading)
            } else {
                label(content.turnText, size * 0.55, text)
            }
        }
    }

    private var timing: String {
        if let departure = content.departureText {
            return [departure, content.departureStatus].compactMap { $0 }.joined(separator: "  ")
        }
        return content.arrivalText ?? (content.kind == .toStation ? content.trainText : content.captionText)
    }

    private func schedule(_ size: CGFloat) -> some View {
        HStack(spacing: 3) {
            if content.isLate {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(.white)
            }
            label(timing, size, content.isLate ? .white : ink)
        }
        .padding(.horizontal, 4)
        .background(content.isLate ? red : .clear)
    }

    private var strip: some View {
        let accent = Color(hex: "#2724C8")
        let chevron = LCDPositionArrow(left: false, moving: true, depth: 0.63)
        return HStack(spacing: 1) {
            VStack(spacing: 1) {
                HStack(spacing: 0) {
                    label(content.minutesText, 15, .white)
                        .shadow(color: .black.opacity(0.65), radius: 1, y: 1)
                        .padding(.horizontal, 4)
                        .frame(width: 77)
                        .background(LinearGradient(colors: [Color(hex: "#4BEAE4"), Color(hex: "#15BEBD"),
                                                            Color(hex: "#078793"), Color(hex: "#52DAE5")],
                                                   startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white))
                    chevron.fill(accent)
                        .overlay(chevron.stroke(.white, lineWidth: 0.65))
                        .frame(width: 11)
                    destination(18, color: .black)
                        .padding(.horizontal, 12)
                        .background(RinkaiDestination(notchInset: classic ? -1 : 0).fill(.white))
                        .padding(.leading, -4)
                }
                .frame(height: 25)
                .padding(.bottom, 2)
                Rectangle().fill(.white).frame(height: 1)
                LinearGradient(stops: RinkaiLCDView.dividerStops(classic: classic, accent: accent, fade: 0.225),
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 3)
                VStack(spacing: 0) {
                    HStack(spacing: 3) {
                        turn(content.instructionText == nil ? 36 : 28, color: .white, text: .white)
                        if !content.isLoading {
                            label(content.turnText, 18, .white, anchor: .leading).frame(width: 87)
                        }
                    }
                    if let instruction = content.instructionText {
                        label(instruction, 14, .white, anchor: .leading)
                            .padding(.leading, 41).frame(height: 17)
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(width: classic ? 255 : 261)
            stripDetails
        }
        .padding(.horizontal, classic ? 7 : 3)
        .padding(.vertical, classic ? 5 : 3)
        .background(.black)
    }

    private var stripDetails: some View {
        let fraction = content.progressFraction
        return VStack(spacing: 0) {
            label(content.kind == .toStation && content.departure != nil ? content.trainText : content.captionText, 14, ink)
                .padding(.trailing, fraction == nil ? 0 : 60)
            schedule(17)
                .frame(height: 27)
                .padding(.trailing, fraction == nil ? 0 : 39)
            HStack(spacing: 5) {
                if content.next != nil { label(content.remainingText, 16, ink) }
                label(content.clockText, 15, ink)
            }
            .padding(.trailing, fraction == nil ? 0 : 26)
        }
        .padding(.horizontal, 4)
        .background {
            if let fraction { stripProgress(fraction) }
        }
        .background(LinearGradient(colors: [.white, Color(hex: "#ECF0FC")], startPoint: .top, endPoint: .bottom))
    }

    private func stripProgress(_ fraction: CGFloat) -> some View {
        Canvas { context, size in
            let x = size.width - 14
            let h = size.height
            var path = Path()
            path.move(to: CGPoint(x: x, y: h))
            path.addQuadCurve(to: CGPoint(x: x - 43, y: 0), control: CGPoint(x: x, y: h / 2))
            let blue = Color(hex: "#2724C8")
            let fill = Gradient(colors: [classic ? blue : Color(hex: "#879FFF"), blue])
            context.stroke(path, with: .linearGradient(fill, startPoint: .zero, endPoint: CGPoint(x: 0, y: h / 2)), lineWidth: 14)
            let t = (8 + (h - 16) * fraction) / h
            let center = CGPoint(x: x - 43 * t * t, y: h * (1 - t))
            var walked = context
            walked.clip(to: Path(CGRect(x: 0, y: center.y, width: size.width, height: h)))
            walked.stroke(path, with: .color(Color(hex: "#9197AA")), lineWidth: 14)
            let marker = Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))
            context.fill(marker, with: .color(Color(hex: "#FFE43D")))
            context.stroke(marker, with: .color(ink), lineWidth: 1.5)
        }
    }

    private var rinkaiBoard: some View {
        let black = Color(hex: "#17171C")
        return VStack(spacing: 0) {
            LinearGradient(stops: [.init(color: black, location: 0), .init(color: rail, location: 0.14),
                                   .init(color: rail, location: 0.86), .init(color: black, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 7)
                .overlay(alignment: .bottom) { Color.white.opacity(0.8).frame(height: 0.7) }
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 3) {
                    label(content.minutesText, 13, .white)
                        .frame(width: 74, height: 18)
                        .background(LinearGradient(colors: [Color(hex: "#2F8A76"), Color(hex: "#48B29C")],
                                                   startPoint: .top, endPoint: .bottom))
                        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4))
                        .overlay(Rinkai71000CarPlateOutline().stroke(.white.opacity(0.8), lineWidth: 0.7))
                    label(content.captionText, 15, .white, anchor: .leading)
                }
                .frame(width: 80)
                rail.overlay(Rinkai71000BarOutline().stroke(.white.opacity(0.55), lineWidth: 0.6))
                    .frame(width: 13).padding(.top, 7)
                destination(27, color: .white).padding(.top, 6)
                label(content.clockText, 12.5, .white).frame(width: 38)
            }
            .padding(.horizontal, 6)
            .frame(height: 51)
            .background(black)
            guidance
            progressBand
            HStack(spacing: 4) {
                if content.kind == .toStation, content.departure != nil {
                    label(content.trainText, 12, ink).frame(width: 125)
                }
                schedule(16)
                if content.next != nil {
                    label(content.remainingText, 13, ink).frame(width: 54)
                }
            }
            .frame(height: 31)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
        }
        .background(line.rinkaiTint(saturation: 0.045, brightness: 0.975))
    }

    private var guidance: some View {
        let rinkai = style == .rinkai71000
        let size: CGFloat = wide ? 38 : 36
        return HStack(spacing: 6) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    turn(size, color: rinkai ? red : Color(hex: "#1B2B7A"), text: ink)
                        .frame(maxWidth: wide ? 184 : 156)
                    if !content.isLoading {
                        label(content.turnText, wide ? 21 : 16, ink, anchor: .leading)
                            .frame(width: content.isEstimate ? 120 : wide ? 101 : 73)
                    }
                }
                if let instruction = content.instructionText {
                    label(instruction, wide ? 17 : 14, ink, anchor: .leading)
                        .padding(.leading, size * 1.25 + 6)
                        .frame(height: 20)
                }
            }
            .frame(maxWidth: content.path == nil ? (wide ? 310 : 280) : .infinity, maxHeight: .infinity)
            .padding(.vertical, wide ? 0 : 4)
            if let path = content.path {
                WalkRouteMap(path: path, progress: content.progress,
                             palette: .init(route: line, end: ink, walker: red),
                             endsAtStation: content.kind == .toStation)
                    .frame(width: wide ? 166 : 111)
                    .padding(.vertical, wide ? 3 : 5)
            }
        }
        .padding(.horizontal, 10)
    }

    private var progressBand: some View {
        let rinkai = style == .rinkai71000
        let marker = classic ? Color(hex: "#F2C230") : red
        return GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                if rinkai {
                    Rinkai71000LCDView.bandGradient(line)
                } else if classic {
                    LinearGradient(colors: [line.rinkaiTint(saturation: 1.5, brightness: 0.9),
                                            line.rinkaiTint(saturation: 1.6, brightness: 0.7)],
                                   startPoint: .top, endPoint: .bottom)
                } else {
                    line
                }
                if let fraction = content.progressFraction {
                    let x = (width - 30) * fraction + 15
                    LinearGradient(colors: [Color(hex: "#A5AAB4"), Color(hex: "#7A7F8A")],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: x)
                    WalkSymbol(name: "figure.walk", size: classic ? 7 : 9)
                        .foregroundStyle(classic ? ink : .white)
                        .frame(width: geo.size.height, height: geo.size.height)
                        .background(marker, in: RoundedRectangle(cornerRadius: rinkai ? 2 : 9))
                        .overlay(RoundedRectangle(cornerRadius: rinkai ? 2 : 9).strokeBorder(.white, lineWidth: 1))
                        .offset(x: x - geo.size.height / 2)
                }
            }
            .clipShape(TXBandShape(pointsLeft: false, classic: classic))
            .clipShape(RoundedRectangle(cornerRadius: rinkai ? 4 : 0))
        }
        .frame(height: content.progressFraction == nil ? 3 : classic ? 12 : 16)
        .frame(height: classic ? 12 : 16)
        .padding(.horizontal, 8)
    }

    private var txBoard: some View {
        VStack(spacing: 0) {
            if classic {
                HStack(spacing: 6) {
                    turn(26, color: Color(hex: "#1B2B7A"), text: ink).frame(width: content.isLoading ? 167 : 120)
                    if !content.isLoading {
                        label(content.turnText, 13, ink, anchor: .leading).frame(width: 55)
                    }
                    destination(17, color: ink, tx: true)
                }
                .padding(.horizontal, 8)
            } else {
                txHeader
                guidance
            }
            progressBand
            HStack(spacing: 5) {
                if classic {
                    label(content.minutesText, 13, .white)
                        .frame(width: 69, height: 16)
                        .background(Color(hex: "#54596E"))
                } else if content.kind == .toStation, content.departure != nil {
                    label(content.trainText, wide ? 14 : 12, ink).frame(width: wide ? 190 : 128)
                }
                schedule(classic ? 13 : wide ? 16 : 14)
                if classic, content.next != nil {
                    label(content.remainingText, 13, ink).frame(width: 60)
                } else if !classic {
                    label(content.clockText, wide ? 14 : 12, ink).frame(width: 49)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: classic ? 23 : 26)
        }
        .background(LinearGradient(colors: [.white, Color(hex: "#EEEFF5")], startPoint: .top, endPoint: .bottom))
    }

    private var txHeader: some View {
        HStack(spacing: 4) {
            label(content.captionText, wide ? 13 : 10, .white)
                .frame(width: wide ? 79 : 54)
            destination(wide ? 18.5 : 20, color: .white, tx: true)
            label(content.minutesText, wide ? 15 : 13, .white)
                .frame(width: wide ? 76 : 62, height: 18)
                .background(Color(hex: "#646A74"))
                .overlay(Rectangle().strokeBorder(.black.opacity(0.35), lineWidth: 0.65))
            if content.next != nil {
                label(content.remainingText, 15, .white).frame(width: wide ? 83 : 60)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(LinearGradient(colors: [Color(hex: "#1D1D23"), Color(hex: "#47464E")],
                                   startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) {
            TsukubaExpressLCDView.headerRule(designWidth: wide ? 512 : 360, fullWidth: wide)
        }
    }
}
