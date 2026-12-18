import Backbone
import SwiftUI

/// Wide-area map in Keisei's 2025 company guide, p. 35. Airport stations
/// stay on the left of this geographic diagram in either door orientation.
struct KeiseiAirportMap: View {
    @Environment(\.lcdCar) private var car
    let language: TrainLCDLanguage
    let calls: Set<String>

    private let blue = Color(hex: "#18336D")
    private let orange = Color(hex: "#DF542A")
    private let cyan = Color(hex: "#0088AE")
    // The onboard legend uses its own palette for the through-service lines.
    private let asakusa = Color(hex: "#C92C39")
    private let keikyu = Color(hex: "#007F99")
    private let muted = Color(hex: "#929EA9")

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: 79)
            blue.frame(height: 3)
            ZStack {
                Text(verbatim: "Wide area route map").font(LCDFont.latin(size: 9, weight: .bold))
                Text(verbatim: "Major stations only").font(LCDFont.latin(size: 8))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 5)
            }.frame(height: 13)
            Canvas { context, _ in
                drawMap(in: &context)
            }
            legend.frame(height: 15).padding(.bottom, 21)
        }
        .foregroundStyle(.black)
        .background(Color.white)
    }

    private var header: some View {
        let subtitle = switch language {
        case .ko: "KS-41, KS-42 나리타공항 행"
        case .zh: "KS-41, KS-42 开往成田机场"
        default: "KS-41, KS-42 for Narita Airport"
        }
        return ZStack {
            LCDMapLabel(text: "アクセス特急", font: LCDFont.gothic(size: 21, weight: .bold), color: .white)
                .frame(width: 88, height: 23).background(orange).position(x: 54, y: 18)
            LCDMapLabel(text: "成田スカイアクセス線経由", font: LCDFont.gothic(size: 15, weight: .bold))
                .frame(width: 130, height: 20).position(x: 75, y: 45)
            VStack(spacing: 0) {
                LCDMapLabel(text: "Access Express", font: LCDFont.latin(size: 9, weight: .bold), anchor: .leading)
                LCDMapLabel(text: "via Narita SKY ACCESS Line", font: LCDFont.latin(size: 9, weight: .bold), anchor: .leading)
            }.frame(width: 130, height: 21).position(x: 75, y: 66)
            HStack(spacing: 3) {
                ForEach(["41", "42"], id: \.self) { number in
                    VStack(spacing: -3) {
                        Text(verbatim: "KS").font(LCDFont.badge(size: 12, weight: .bold))
                        Text(verbatim: number).font(LCDFont.badge(size: 15, weight: .bold))
                    }
                    .frame(width: 35, height: 35).foregroundStyle(blue)
                    .overlay(Circle().strokeBorder(blue, lineWidth: 2))
                }
            }.position(x: 186, y: 37)
            Text(verbatim: "なりたくうこう").font(LCDFont.gothic(size: 13, weight: .bold))
                .tracking(4).position(x: 297, y: 9)
            LCDMapLabel(text: "成田空港", font: LCDFont.gothic(size: 34, weight: .bold))
                .frame(width: 140, height: 41).position(x: 297, y: 37)
            Text(verbatim: "ゆき").font(LCDFont.gothic(size: 16, weight: .bold)).position(x: 421, y: 46)
            LCDMapLabel(text: subtitle, font: LCDFont.latin(size: 15, weight: .bold), anchor: .leading)
                .frame(width: 286, height: 19).position(x: 290, y: 67)
            VStack(spacing: 0) {
                Text(verbatim: "Car No.").font(LCDFont.latin(size: 9))
                Text(verbatim: "\(car.number)").font(LCDFont.latin(size: 24, weight: .bold))
                Text(verbatim: "号車").font(LCDFont.gothic(size: 10))
            }.position(x: 458, y: 31)
        }
        .background(LinearGradient(colors: [.white, Color(hex: "#E8ECF1")], startPoint: .top, endPoint: .bottom))
    }

    private func drawMap(in context: inout GraphicsContext) {
        func track(_ color: Color, width: CGFloat = 6, _ points: CGPoint...) {
            var path = Path()
            path.move(to: points[0])
            for i in 1..<(points.count - 1) {
                path.addArc(tangent1End: points[i], tangent2End: points[i + 1], radius: 6)
            }
            path.addLine(to: points[points.count - 1])
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        func stop(_ x: CGFloat, _ y: CGFloat, _ name: String, _ code: String? = nil, width: CGFloat = 58, angle: Double = -60, inset: CGFloat = 0) {
            let served = code.map(calls.contains) ?? false
            let ink = served ? blue : muted
            let ring = Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
            context.fill(ring, with: .color(.white))
            context.stroke(ring, with: .color(ink), lineWidth: 1.7)
            // The tilted labels share a leading edge. Fit both lines at
            // the same scale so terminal numbers keep the name's proportions.
            let lines = name.components(separatedBy: "\n")
            let stacked = lines.count > 1
            let font = LCDFont.latin(size: stacked ? 8 : 9, weight: .bold)
            let labels = lines.map { context.resolve(Text(verbatim: $0).font(font).foregroundColor(ink)) }
            let bounds = CGSize(width: 500, height: 20)
            let longest = labels.map { $0.measure(in: bounds).width }.max() ?? width
            var label = context
            let gap: CGFloat = stacked ? 8 : 6
            label.translateBy(x: x + inset, y: angle == 0 ? y : y - gap)
            label.rotate(by: .degrees(angle))
            label.scaleBy(x: min(1, width / longest), y: 1)
            for (index, text) in labels.enumerated() {
                let offset = CGFloat(index) - CGFloat(labels.count - 1) / 2
                label.draw(text, at: CGPoint(x: 0, y: offset * 8), anchor: .leading)
            }
        }
        // The last advertised stop on each arm determines its extent.
        // Express trains may run through the intervening junctions without stopping.
        func reaches(_ codes: String...) -> Bool { !calls.isDisjoint(with: codes) }
        let haneda = reaches("KK17", "KK16")
        let south = reaches("KK37", "KK49", "KK50", "KK53", "KK61", "KK67", "KK72")
        let kamata = haneda || south || calls.contains("KK11")
        let shinagawa = kamata || calls.contains("KK01")
        let magome = calls.contains("A01")
        let sengakuji = shinagawa || magome || calls.contains("A07")
        let shimbashi = sengakuji || calls.contains("A10")
        let nihombashi = shimbashi || calls.contains("A13")
        let asakusaStation = nihombashi || calls.contains("A18")
        let oshiage = asakusaStation || calls.contains("KS45")
        let nippori = reaches("KS01", "KS02")
        let aoto = nippori || oshiage || calls.contains("KS09")

        // Unserved Keisei branches sit behind the highlighted airport corridor.
        track(muted, .init(x: 65, y: 82), .init(x: 183, y: 82))
        track(muted, .init(x: 91, y: 82), .init(x: 91, y: 37), .init(x: 61, y: 37))
        // The Matsudo branch crosses the airport route at Shin-Kamagaya.
        track(muted, .init(x: 144, y: 82), .init(x: 144, y: 133), .init(x: 157, y: 133))
        track(muted, .init(x: 144, y: 82), .init(x: 144, y: 37), .init(x: 118, y: 37))
        track(muted, .init(x: 195, y: 82), .init(x: 195, y: 133), .init(x: 204, y: 133))
        // Sky Access and Hokuso share the section from Imba Nihon-idai
        // to Takasago. The overview carries both colors around the bend.
        track(orange, .init(x: 14, y: 82), .init(x: 65, y: 82), .init(x: 65, y: 119), .init(x: 183, y: 119), .init(x: 183, y: 82), .init(x: 195, y: 82))
        // Both airport stations share the Main Line and Sky Access.
        // The orange lower edge turns into the full-width branch after KS41.
        track(blue, width: 4, .init(x: 14, y: 81), .init(x: 61, y: 81))
        track(cyan, width: 3, .init(x: 96, y: 120.5), .init(x: 184.5, y: 120.5), .init(x: 184.5, y: 83.5), .init(x: 195, y: 83.5))
        track(nippori ? blue : muted, .init(x: 226, y: 82), .init(x: 226, y: 133), .init(x: 238, y: 133))
        track(calls.contains("KS01") ? blue : muted, .init(x: 238, y: 133), .init(x: 254, y: 133))
        track(magome ? asakusa : muted, .init(x: 359, y: 82), .init(x: 359, y: 133), .init(x: 375, y: 133))
        track(haneda ? keikyu : muted, .init(x: 412, y: 82), .init(x: 412, y: 37), .init(x: 386, y: 37))
        track(calls.contains("KK17") ? keikyu : muted, .init(x: 386, y: 37), .init(x: 359, y: 37))
        track(calls.contains("KK53") ? keikyu : muted, .init(x: 451, y: 82), .init(x: 451, y: 37), .init(x: 458, y: 37))
        func segment(_ from: CGFloat, _ to: CGFloat, _ color: Color, _ active: Bool) {
            track(active ? color : muted, .init(x: from, y: 82), .init(x: to, y: 82))
        }
        segment(451, 459, keikyu, reaches("KK61", "KK67", "KK72"))
        segment(434, 451, keikyu, reaches("KK49", "KK50", "KK53", "KK61", "KK67", "KK72"))
        segment(412, 434, keikyu, south)
        segment(386, 412, keikyu, kamata)
        segment(359, 386, keikyu, shinagawa)
        segment(331, 359, asakusa, sengakuji)
        segment(303, 331, asakusa, shimbashi)
        segment(275, 303, asakusa, nihombashi)
        segment(248, 275, asakusa, asakusaStation)
        segment(226, 248, blue, oshiage)
        segment(195, 226, blue, aoto)
        stop(14, 82, "Narita Airport\nTerminal 1", "KS42", width: 48)
        stop(39, 82, "Narita Airport\nTerminal 2·3", "KS41", width: 31)
        stop(61, 37, "Shibayama-Chiyoda", width: 33)
        stop(77, 37, "Higashi-Narita", width: 33)
        stop(91, 82, "Keisei-Narita", width: 39, inset: 8)
        stop(118, 37, "Chiharadai", width: 33)
        stop(144, 82, "Keisei-Tsudanuma", width: 48, inset: 8)
        stop(117, 82, "Keisei-Sakura", width: 33)
        stop(74, 119, "Narita-Yukawa", "KS43", width: 29)
        stop(96, 119, "Imba\nNihon-idai", "HS14", width: 26)
        stop(117, 119, "Chiba New\nTown Chuo", "HS12", width: 26)
        stop(144, 119, "Shin-Kamagaya", "HS08", width: 28, inset: 8)
        stop(164, 119, "Higashi-Matsudo", "HS05", width: 24)
        stop(157, 133, "Matsudo", width: 28, angle: 0, inset: 6)
        stop(204, 133, "Keisei-\nKanamachi", width: 22, inset: 1)
        stop(195, 82, "Keisei-Takasago", "KS10")
        stop(226, 82, "Aoto", "KS09")
        stop(238, 133, "Nippori", "KS02", width: 42)
        stop(254, 133, "Keisei-Ueno", "KS01", width: 44)
        stop(248, 82, "Oshiage", "KS45")
        stop(275, 82, "Asakusa", "A18")
        stop(303, 82, "Nihombashi", "A13")
        stop(331, 82, "Shimbashi", "A10", width: 36)
        stop(359, 82, "Sengakuji", "A07", width: 35)
        stop(375, 133, "Nishi-magome", "A01", width: 44)
        stop(386, 82, "Shinagawa", "KK01", width: 35)
        stop(412, 82, "Keikyu Kamata", "KK11", width: 34, inset: 7)
        stop(359, 37, "Haneda Airport\nTerminal 1·2", "KK17", width: 28)
        stop(386, 37, "Haneda Airport\nTerminal 3", "KK16", width: 28)
        stop(434, 82, "Yokohama", "KK37", width: 21)
        stop(459, 82, "Misakiguchi", "KK72", width: 29)
        stop(458, 37, "Zushi-Hayama", "KK53", width: 31)
    }

    private var legend: some View {
        HStack(spacing: 4) {
            key(Color(hex: "#167F66"), "Shibayama Railway")
            key(orange, "Narita SKY ACCESS Line")
            key(cyan, "Hokuso Line")
            key(Color(hex: "#E95098"), "Matsudo Line")
            key(blue, "Keisei Line")
            key(asakusa, "Asakusa Line")
            key(keikyu, "Keikyu Line")
        }.padding(.horizontal, 5)
    }

    private func key(_ color: Color, _ name: String) -> some View {
        HStack(spacing: 2) {
            color.frame(width: 14, height: 4)
            LCDMapLabel(text: name, font: LCDFont.latin(size: 8, weight: .bold))
        }.frame(width: CGFloat(name.count) * 3.35 + 16)
    }
}
