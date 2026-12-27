import SwiftUI
import Backbone

struct WalkLCDJR: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent

    private var language: TrainLCDLanguage { content.language }
    private var loop: Bool { style == .yamanote || style == .yamanoteClassic }
    private var numbered: Bool { style == .keihinTohokuNumbered }
    private var keihin: Bool { numbered || style == .keihinTohoku }
    private var renewed: Bool { style == .jobanRenewed }
    private var accent: Color {
        let line = content.journey.line
        if loop && !line.isCustom && line.id == "Railway:JR-East.Yamanote" { return Color(hex: "#80BF36") }
        if !loop && !keihin && !line.isCustom && line.id.contains("JR-East.JobanLocal") { return Color(hex: "#008C87") }
        return content.lineColor
    }

    private var ink: Color { keihin ? .black : Color(hex: "#111416") }

    var body: some View {
        VStack(spacing: 0) {
            if keihin {
                keihinHeader
            } else {
                darkHeader
            }
            HStack(spacing: 0) {
                direction.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let path = content.path {
                    WalkRouteMap(path: path, progress: content.progress, palette: .init(route: accent, corner: 0),
                                 endsAtStation: content.kind == .toStation)
                        .frame(width: 138)
                        .background(Color(hex: keihin ? "#EAF2F7" : renewed ? "#D9E2F5" : "#E9EDF2"))
                }
            }
            footer.frame(height: 30)
        }
        .foregroundStyle(ink)
        .background(LinearGradient(colors: [.white, renewed ? Color(hex: "#D9E2F5") : .white],
                                   startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .light)
        .walkLCDFrame(width: 360, height: 202.5)
    }

    private var darkHeader: some View {
        HStack(spacing: 0) {
            if loop {
                walkingInfo
                    .frame(width: 75)
                    .padding(.leading, 6).padding(.trailing, 5)
                Rectangle().fill(accent).frame(width: 15).padding(.bottom, 3)
            } else if renewed {
                walkingInfo
                    .frame(width: 76)
                    .padding(.leading, 10).padding(.trailing, 6)
                Rectangle().fill(content.stationColor).frame(width: 15, height: 56)
            } else {
                walkingInfo
                    .padding(.leading, 4).padding(.trailing, 12)
                    .frame(width: 99, height: 67)
                    .background(PlateShape().fill(accent))
            }
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    LCDMapLabel(text: content.captionText, font: LCDFont.label(language, size: 12, weight: .bold),
                                color: .white, anchor: .leading)
                    let clock = content.clockText
                    if style == .joban {
                        Text(verbatim: language.clockLabel).font(LCDFont.label(language, size: 9))
                        Text(verbatim: clock).font(LCDFont.latin(size: 12))
                            .foregroundStyle(.black).padding(.horizontal, 2)
                            .background(.white, in: RoundedRectangle(cornerRadius: 1))
                    } else {
                        Text(verbatim: loop && clock.count == 4 ? "0" + clock : clock)
                            .font(LCDFont.latin(size: 15).monospacedDigit())
                    }
                    WalkSymbol(name: "figure.walk", size: style == .joban ? 12 : 14)
                        .frame(width: 18, height: 18)
                        .foregroundStyle(style == .joban ? accent : .white)
                        .background(style == .joban ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 1))
                        .padding(.horizontal, loop ? 6 : 2)
                        .offset(y: 2)
                }
                .frame(height: loop ? 16 : 18)
                HStack(spacing: 6) {
                    if loop && content.kind == .toStation && !content.station.stationCode.isEmpty {
                        VStack(spacing: 0) {
                            if content.journey.line.id == "Railway:JR-East.Yamanote",
                               let hub = LoopLCDView.hubCodes[content.station.stationCode] {
                                Text(verbatim: hub).font(LCDFont.latin(size: 8, weight: .bold)).frame(height: 9)
                            }
                            StationNumberBadge(code: content.station.stationCode, color: accent,
                                               styleOverride: content.journey.line.badgeStyleId)
                                .frame(width: 28, height: 28)
                        }
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color(hex: "#25272B")).padding(-1.5))
                    } else {
                        content.stationBadge(size: renewed ? 30 : 26)
                    }
                    destination
                }
                .padding(.trailing, loop ? 36 : renewed ? 40 : 22)
                .frame(height: loop ? 40 : renewed ? 43 : 46)
            }
            .padding(.leading, renewed ? 4 : 6)
        }
        .foregroundStyle(.white)
        .frame(height: loop ? 58 : renewed ? 64 : 67)
        .background(Color(hex: loop ? "#08090B" : renewed ? "#111416" : "#111113"))
    }

    private var duration: String {
        let minutes = content.minutesText
        guard !loop, minutes.hasPrefix(language.walkLabel) else { return minutes }
        return minutes.dropFirst(language.walkLabel.count).trimmingCharacters(in: .whitespaces)
    }

    private var walkingInfo: some View {
        VStack(spacing: loop ? 1 : 3) {
            if !loop {
                LCDMapLabel(text: language.walkLabel, font: LCDFont.label(language, size: renewed ? 14 : 18, weight: .heavy),
                            color: accent, tracking: language == .ja ? 5 : 0)
                    .frame(height: renewed ? 16 : 21)
                    .background(.white, in: RoundedRectangle(cornerRadius: 1))
            }
            if !content.isLoading || loop {
                LCDMapLabel(text: duration, font: LCDFont.label(language, size: loop ? 19 : 20, weight: .bold),
                            color: .white, anchor: loop ? (language.isLatin ? .leading : .trailing) : .center)
                    .frame(height: 22)
            }
            if content.next != nil && content.kind == .toStation {
                LCDMapLabel(text: content.remainingText, font: LCDFont.latin(size: 13, weight: .bold),
                            color: .white, anchor: language.isLatin ? .leading : .trailing)
                    .frame(height: 14)
            }
        }
    }

    private var destination: some View {
        let name = content.destinationText
        let rows = content.kind == .fromStation ? name.lcdRows(after: 14) : [name]
        let size: CGFloat = rows.count > 1 ? 17 : keihin ? (numbered ? 32 : 37) : language.isLatin ? 36 : 38
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                let text = rows[index]
                LCDMapLabel(text: language == .ja && text.count == 2 ? text.map(String.init).joined(separator: "　") : text,
                            font: LCDFont.label(language, size: size, weight: numbered && language.isLatin ? .medium : .bold),
                            color: keihin ? KeihinTohokuLineLCDView.stationGreen : .white)
            }
        }
    }

    private var keihinHeader: some View {
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                ZStack {
                    ForEach(0..<8, id: \.self) { i in
                        let angle = CGFloat(i) * .pi / 4
                        Text(verbatim: language.walkLabel).foregroundStyle(.white)
                            .offset(x: cos(angle) * 1.1, y: sin(angle) * 1.1)
                    }
                    Text(verbatim: language.walkLabel).foregroundStyle(accent)
                }
                .font(LCDFont.label(language, size: 23, weight: .heavy))
                .italic(language.isLatin)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !content.isLoading {
                    LCDMapLabel(text: duration, font: LCDFont.label(language, size: 15, weight: .bold),
                                anchor: .trailing)
                        .frame(height: 21)
                }
            }
            .padding(.horizontal, 6)
            .frame(width: numbered ? 82 : 81)
            VStack(spacing: 1) {
                LCDMapLabel(text: content.captionText, font: LCDFont.label(language, size: numbered ? 13 : 12, weight: .bold),
                            anchor: .leading)
                    .padding(.leading, 2)
                HStack(spacing: 4) {
                    if numbered && content.kind == .toStation {
                        if let number = content.station.keihinNumber {
                            KeihinNumberBadge(number: number)
                        } else {
                            content.stationBadge(size: 26)
                        }
                    }
                    destination
                }
                .padding(.horizontal, 5)
                .frame(height: 44)
                .background(.white)
                .overlay(Rectangle().strokeBorder(LinearGradient(colors: [Color(hex: "#D8DADD"), Color(hex: "#6E7176")],
                                                                startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
            }
            .frame(width: numbered ? 218 : 198)
            .padding(.bottom, 2.5)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                WalkSymbol(name: "figure.walk", size: 14)
                    .frame(width: 23, height: 22)
                    .background(.white, in: RoundedRectangle(cornerRadius: 2))
                Spacer(minLength: 0)
                Text(verbatim: language.clockLabel).font(LCDFont.label(language, size: 8))
                Text(verbatim: content.clockText).font(LCDFont.latin(size: numbered ? 13 : 12))
                    .padding(.horizontal, 2).background(.white, in: RoundedRectangle(cornerRadius: 2))
            }
            .padding(4)
        }
        .frame(height: numbered ? 64 : 60.75)
        .background(LinearGradient(stops: [.init(color: Color(hex: "#FCFCFD"), location: 0),
                                           .init(color: KeihinTohokuLineLCDView.barGray, location: 0.55),
                                           .init(color: Color(hex: "#F4F5F7"), location: 1)],
                                   startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Color(hex: "#7A7E85").frame(height: 0.8) }
    }

    // MARK: - Direction

    @ViewBuilder
    private var direction: some View {
        if let distance = content.distanceText {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    WalkSymbol(name: content.symbolName, size: 38)
                        .foregroundStyle(.white)
                        .frame(width: 62, height: 62)
                        .background(Color(hex: "#0B5CAD"), in: RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 0) {
                        LCDMapLabel(text: distance, font: LCDFont.latin(size: 32, weight: .bold).monospacedDigit(),
                                    color: ink, anchor: .leading)
                            .frame(height: 38)
                        LCDMapLabel(text: content.turnText, font: LCDFont.label(language, size: 17, weight: .bold),
                                    color: ink, anchor: .leading)
                            .frame(height: 22)
                    }
                }
                if let instruction = content.instructionText {
                    Text(verbatim: instruction)
                        .font(LCDFont.gothic(size: 13, weight: .medium))
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(ink.opacity(0.75))
                        .frame(height: 29, alignment: .leading)
                }
            }
            .padding(.horizontal, 12)
            .frame(width: content.isEstimate ? 246 : nil)
            .frame(maxWidth: .infinity, alignment: content.isEstimate ? .center : .leading)
        } else {
            Text(verbatim: content.turnText)
                .font(LCDFont.label(language, size: 15, weight: .medium))
                .foregroundStyle(ink.opacity(0.7))
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            switch content.kind {
            case .toStation:
                if content.isLate {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    if let status = content.departureStatus {
                        Text(verbatim: status)
                            .font(LCDFont.label(language, size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .fixedSize()
                        Color.white.opacity(0.55).frame(width: 1, height: 15)
                    }
                }
                if let departure = content.departureText {
                    Text(verbatim: departure)
                        .font(LCDFont.label(language, size: 14, weight: .bold))
                        .foregroundStyle(content.isLate ? .white : ink)
                        .fixedSize()
                }
                LCDMapLabel(text: content.trainText, font: LCDFont.label(language, size: 13, weight: .medium),
                            color: content.isLate ? .white : ink, anchor: content.isLate ? .trailing : .leading)
                if !content.isLate, let departsIn = content.departureStatus {
                    Text(verbatim: departsIn)
                        .font(LCDFont.label(language, size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color(hex: "#00793D"), in: RoundedRectangle(cornerRadius: 3))
                        .fixedSize()
                }
            case .fromStation:
                if let arrival = content.arrivalText {
                    Text(verbatim: arrival)
                        .font(LCDFont.label(language, size: 14, weight: .bold))
                        .fixedSize()
                    Spacer(minLength: 0)
                    Text(verbatim: content.remainingText)
                        .font(LCDFont.latin(size: 14, weight: .medium))
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: content.isLate ? "#B5091C" : keihin ? "#EAF1F4" : renewed ? "#C0CEE9" : loop ? "#E9EDF2" : "#DFE1E6"))
    }
}
