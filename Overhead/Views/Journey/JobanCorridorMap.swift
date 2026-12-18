import Backbone
import SwiftUI

/// E233-2000 map. The two thin tracks are a stopping-pattern key, not
/// additional trains in the journey. The local line folds at Kita-senju.
struct JobanCorridorMap: View {
    private struct Stop {
        let name: String
        let code: String
        let served: Bool
        let minutes: Int?
        let rapid: Bool
        let special: Bool
    }

    private let stops: [Stop]
    private let split: Int
    private let focus: Int
    private let moving: Bool
    private let lit: Bool
    private let left: Bool
    private let northbound: Bool
    private let local = Color(hex: "#00845D")
    private let rapid = Color(hex: "#1CB75C")
    private let special = Color(hex: "#2869AD")
    private let gray = Color(hex: "#858991")

    // A through timetable can use either company's station at the boundary.
    private static func key(_ id: String) -> String {
        id == "Station:JR-East.JobanLocal.Ayase" ? "Station:TokyoMetro.Chiyoda.Ayase" : id
    }

    init?(journey: Journey, state: TrainPositionState, orientation: TrainLCDOrientation,
          now: Date, markerLit: Bool) {
        let localID = "Railway:JR-East.JobanLocal"
        let metroID = "Railway:TokyoMetro.Chiyoda"
        let legs = journey.line.id.split(separator: "+").map(String.init)
        let date = journey.serviceDay.midday
        guard !journey.line.isCustom, legs.contains(localID), legs.contains(metroID),
              !journey.transferStationIds.contains(where: { Self.key($0) == "Station:TokyoMetro.Chiyoda.Ayase" }),
              let jr = StaticTrainData.line(withId: localID, on: date),
              let metro = StaticTrainData.line(withId: metroID, on: date),
              let fast = StaticTrainData.line(withId: "Railway:JR-East.JobanRapid", on: date),
              let ayase = metro.stations.firstIndex(where: { $0.stationCode == "C19" }),
              let fold = metro.stations.firstIndex(where: { $0.stationCode == "C18" }),
              jr.stations.first?.stationCode == "JL19", fold + 1 == ayase else { return nil }

        let corridor = Array(jr.stations.dropFirst().reversed()) + metro.stations[...ayase].reversed()
        let (path, index) = journey.jobanRoute(state)
        guard path.indices.contains(index), path.count > 1,
              let current = corridor.firstIndex(where: { $0.id == Self.key(path[index].id) }) else { return nil }
        // A through train can continue beyond C01 onto Odakyu. Keep
        // the last mapped stop visible using its incoming segment.
        if index + 1 < path.count,
           let next = corridor.firstIndex(where: { $0.id == Self.key(path[index + 1].id) }) {
            guard abs(next - current) == 1 else { return nil }
            northbound = next < current
        } else {
            guard index > 0,
                  let previous = corridor.firstIndex(where: { $0.id == Self.key(path[index - 1].id) }),
                  abs(current - previous) == 1 else { return nil }
            northbound = current < previous
        }
        split = corridor.count - fold
        focus = current
        moving = state.currentStationIndex == nil
        lit = markerLit
        left = orientation == .left

        let routeIDs = Set(path.map(\.id))
        let served = Set(journey.serviceCallIDs.filter(routeIDs.contains).map(Self.key))
        let times = Dictionary((journey.hasSchedule ? journey.service.timetable : []).filter { routeIDs.contains($0.stationId) }.map { (Self.key($0.stationId), $0) },
                               uniquingKeysWith: { first, _ in first })
        let labels = Dictionary(path.map { (Self.key($0.id), $0.name) }, uniquingKeysWith: { first, _ in first })
        let seconds = journey.railSeconds(at: now) - state.delayMinutes * 60
        let pattern = fast.stopPatterns[.specialRapid] ?? []
        // Suffixes identify the interchange even when a station label is edited.
        let rapidStops = Set(fast.stations.compactMap { $0.id.split(separator: ".").last })
        let specialStops = Set(fast.stations.indices.filter(pattern.contains).compactMap {
            fast.stations[$0].id.split(separator: ".").last
        })
        stops = corridor.map { station in
            let entry = times[station.id]
            let arrival = entry?.arrivalSeconds() ?? entry?.departureSeconds()
            let suffix = station.id.split(separator: ".").last ?? ""
            var name = labels[station.id] ?? station.name
            if name == "二重橋前" { name += "（丸の内）" }
            if name == "明治神宮前" { name += "（原宿）" }
            return Stop(name: name,
                        code: station.stationCode.hasPrefix("C") ? station.lcdHyphenatedCode : "",
                        served: served.contains(station.id), minutes: arrival.map { max(0, ($0 - seconds + 59) / 60) },
                        rapid: rapidStops.contains(suffix), special: specialStops.contains(suffix))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                key("常磐線（各駅停車）・千代田線", color: local, height: 6)
                key("常磐線（快速）", color: rapid, height: 3)
                key("常磐線（特別快速）", color: special, height: 3)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 3)
            .frame(height: 9)
            row(upper: true)
            row(upper: false)
            Text(verbatim: "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。")
                .font(LCDFont.gothic(size: 5))
                .opacity(stops.contains { $0.minutes != nil } ? 1 : 0)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 5)
                .frame(height: 8)
        }
        .foregroundStyle(.black)
        .background(LinearGradient(colors: [.white, Color(hex: "#E5EAF2")], startPoint: .top, endPoint: .bottom))
    }

    private func key(_ text: String, color: Color, height: CGFloat) -> some View {
        HStack(spacing: 2) {
            Rectangle().fill(color).frame(width: 16, height: height)
                .overlay(Circle().fill(.white).frame(width: height * 0.7))
            Text(verbatim: text).font(LCDFont.gothic(size: 5, weight: .bold))
        }
    }

    private func row(upper: Bool) -> some View {
        let branch = upper != northbound
        let indices = branch ? 0..<split : split..<stops.count
        // On the Mabashi map the local row extends farther than the
        // parallel tracks. Reflect their individual endpoints together.
        // Below the fold C17 sits one station pitch before C16, which
        // lines up with Toride. C02 lines up with Kita-senju above.
        let origin: CGFloat = branch ? 42.5 : (upper ? 26 : 23.5)
        let span: CGFloat = branch ? 269.5 : (upper ? 310.5 : 308)
        let pitch = span / CGFloat(indices.count - 1)
        let mirrored = left != northbound
        // Keep both fast tracks and their dots registered to the local rail.
        let bandY: CGFloat = branch ? (upper ? 46.75 : 45) : (upper ? 44.5 : 45.5)
        let specialY = bandY - 10.5
        let codeY = bandY + (branch && upper ? 9.25 : 9.75)
        let codeHeight: CGFloat = 6
        func x(_ i: Int) -> CGFloat {
            let position = origin + CGFloat(i - indices.lowerBound) * pitch
            return mirrored ? 360 - position : position
        }
        return ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                if branch {
                    drawBranches(&ctx, mirrored: mirrored, origin: origin, specialY: specialY)
                    if let ayase = indices.first(where: { stops[$0].code == "C-19" }) {
                        let direction: CGFloat = mirrored ? 1 : -1
                        let start = CGPoint(x: x(ayase), y: codeY + codeHeight / 2)
                        // The lower branch has less space above the footer.
                        let spurY = start.y + (upper ? 3.5 : 1.8)
                        var spur = Path()
                        spur.move(to: start)
                        spur.addQuadCurve(to: CGPoint(x: start.x + direction * 4, y: spurY),
                                          control: CGPoint(x: start.x, y: spurY))
                        spur.addLine(to: CGPoint(x: start.x + direction * 14, y: spurY))
                        ctx.stroke(spur, with: .color(gray), lineWidth: 1.8)
                        ctx.draw(Text(verbatim: "北綾瀬方面").font(LCDFont.gothic(size: 4.4, weight: .medium))
                            .foregroundColor(.black), at: CGPoint(x: start.x + direction * 26.5, y: spurY - 0.6))
                    }
                }
                let first = indices.lowerBound
                let last = indices.upperBound - 1
                // Room for the two continuation chevrons and the minute unit
                // is separate from the first and last station cells.
                let head: CGFloat = branch ? (upper ? 23 : 21) : (upper ? 25 : 22.5)
                let tail: CGFloat = upper ? (branch ? 14 : 11) : (branch ? 26 : origin)
                let low = min(x(first), x(last)) - (left ? head : tail)
                let high = max(x(first), x(last)) + (left ? tail : head)
                let rect = CGRect(x: low, y: bandY - 5.5, width: high - low, height: 11)
                let band = routeBand(in: rect, upper: upper)
                ctx.fill(band, with: .color(gray))
                let sign: CGFloat = left ? -1 : 1
                let markerX = x(focus) - (moving ? sign * (pitch / 2 + 0.5) : 0)
                func hasPassed(_ i: Int) -> Bool { northbound ? i > focus : i < focus }

                // Fill adjoining cells together to avoid hairline seams. At
                // the fold the incoming track ends under the marker, even
                // when the preceding station is on the other row.
                var servedBand = Path()
                for i in indices where stops[i].served && !hasPassed(i) {
                    let cx = x(i)
                    let from = i == focus && !left ? markerX : (i == (mirrored ? last : first) ? low : cx - pitch / 2)
                    let to = i == focus && left ? markerX : (i == (mirrored ? first : last) ? high : cx + pitch / 2)
                    servedBand.addRect(CGRect(x: from, y: rect.minY, width: to - from, height: rect.height))
                }
                var layer = ctx
                layer.clip(to: band)
                layer.fill(servedBand, with: .color(local))

                var showsMinutes = false
                for i in indices {
                    let passed = hasPassed(i)
                    let stop = stops[i]
                    let active = stop.served && !passed
                    let cx = x(i)
                    if branch {
                        for (shown, y) in [(stop.special, specialY), (stop.rapid, specialY + 3.5)] where shown {
                            ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.45, y: y - 1.45, width: 2.9, height: 2.9)), with: .color(.white))
                        }
                    }
                    if !stop.code.isEmpty {
                        // The through-service map puts each C code in a fine
                        // rounded frame, including the two above the fold.
                        let box = CGRect(x: cx - 7, y: codeY - codeHeight / 2, width: 14, height: codeHeight)
                        ctx.stroke(Path(roundedRect: box, cornerRadius: 1.5),
                                   with: .color(.black.opacity(passed ? 0.2 : 0.38)), lineWidth: 0.4)
                        ctx.draw(Text(verbatim: stop.code).font(LCDFont.badge(size: 5, weight: .bold))
                            .foregroundColor(passed ? .gray : .black), at: CGPoint(x: cx, y: codeY))
                    }
                    if active, i != focus || moving {
                        let bubble = CGRect(x: cx - 5, y: bandY - 5, width: 10, height: 10)
                        ctx.fill(Path(ellipseIn: bubble), with: .color(.white))
                        if i == focus {
                            ctx.fill(Path(ellipseIn: bubble.insetBy(dx: 0.5, dy: 0.5)), with: .color(Color(hex: "#F7BC29")))
                        }
                        if let minutes = stop.minutes {
                            showsMinutes = true
                            ctx.draw(Text(verbatim: String(minutes)).font(LCDFont.latin(size: minutes > 99 ? 4.5 : 6.75, weight: .bold))
                                .foregroundColor(.black), at: CGPoint(x: cx, y: bandY))
                        }
                    } else {
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.8, y: bandY - 1.8, width: 3.6, height: 3.6)), with: .color(.white))
                    }
                }
                let edge = left ? rect.minX : rect.maxX
                if showsMinutes {
                    ctx.draw(Text(verbatim: "(分)").font(LCDFont.gothic(size: 4.5, weight: .bold)).foregroundColor(.white),
                             at: CGPoint(x: edge - sign * (upper ? 12.5 : 10), y: bandY + 2))
                }
                if indices.contains(focus) {
                    let cx = markerX
                    // Extend only the rear at the flat end. Keep the dot on the
                    // station and leave the lower row’s continuation chevrons clear.
                    let atOrigin = upper && focus == (northbound ? last : first)
                    let front: CGFloat = moving ? 4 : 6.5
                    // On the Mabashi approach the rear lip is one panel
                    // pixel shorter than the nose at 720 px. Keep the tip
                    // fixed beside the yellow minute circle in either direction.
                    let rear = moving ? 3.5 : (atOrigin ? tail : front)
                    let w = rear + front
                    let marker = LCDPositionArrow(left: left, moving: moving, depth: (moving ? 2.5 : 3.12) / w)
                        .path(in: CGRect(x: cx - (left ? front : rear), y: rect.minY, width: w, height: rect.height))
                    ctx.fill(marker, with: .color(lit ? Color(hex: "#DA1523") : Color(hex: "#901621")))
                    ctx.stroke(marker, with: .color(.white), lineWidth: 0.9)
                    if !moving {
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - 2, y: bandY - 2, width: 4, height: 4)), with: .color(.white))
                    }
                }
            }
            ForEach(indices, id: \.self) { i in
                let stop = stops[i]
                let h: CGFloat = branch || !upper ? 30 : 32
                let columns = stop.name.lcdStationColumns
                let font: CGFloat = min(9, (pitch - 2) / CGFloat(max(1, columns.count)) - 0.5)
                Group {
                    if columns.count == 2, columns[1].hasPrefix("（") || columns[1].hasPrefix("(") {
                        // On this map the smaller locality is set to the right
                        // of the station name, flush with its bottom glyph.
                        HStack(alignment: .bottom, spacing: 0.5) {
                            VerticalStationName(name: columns[0], fontSize: 9, charBox: 9, availableHeight: h,
                                                color: .black, columnAnchor: .bottom, justifiedSingle: true, gothic: true)
                            VerticalStationName(name: columns[1], fontSize: 6, charBox: 6, availableHeight: h * 0.6,
                                                color: .black, columnAnchor: .bottom, gothic: true, splitQualifier: true, customColumns: [columns[1]])
                        }
                    } else {
                        VerticalStationName(name: stop.name, fontSize: font, charBox: font, availableHeight: h,
                                            color: .black, columnAnchor: .bottom, justifiedSingle: stop.name.count > 1, gothic: true, splitQualifier: true)
                    }
                }
                    .frame(width: pitch, height: h, alignment: .bottom)
                    .opacity(!stop.served || (northbound ? i > focus : i < focus) ? 0.45 : 1)
                    .position(x: x(i), y: (stop.name.count == 1 ? font : h) / 2 + (branch ? specialY - 34 : (upper ? 5 : 7.5)))
            }
        }
        .frame(width: 360, height: 59)
    }

    // The Mabashi diagram ends the first row with a point and starts the
    // second with a notch. Both detached chevrons inherit the rail colour.
    private func routeBand(in rect: CGRect, upper: Bool) -> Path {
        let pitch: CGFloat = 2.25
        let depth: CGFloat = 2.25
        let start = upper ? rect.minX : rect.minX + 2 * pitch
        let end = upper ? rect.maxX - 2 * pitch : rect.maxX
        let tip = upper ? depth : rect.width * 0.012
        var band = Path()
        band.addLines([CGPoint(x: start, y: rect.minY),
                       CGPoint(x: end - tip, y: rect.minY),
                       CGPoint(x: end, y: rect.midY),
                       CGPoint(x: end - tip, y: rect.maxY),
                       CGPoint(x: start, y: rect.maxY),
                       CGPoint(x: upper ? start : start + depth, y: rect.midY)])
        band.closeSubpath()
        let width: CGFloat = 1.2
        let first = upper ? rect.maxX - pitch - depth - width : rect.minX
        for x in [first, first + pitch] {
            let bounds = CGRect(x: x, y: rect.minY, width: depth + width, height: rect.height)
            band.addPath(LCDPositionArrow(left: false, moving: true, depth: depth / bounds.width).path(in: bounds))
        }
        return left ? band.mirroredHorizontally(in: rect) : band
    }

    private func drawBranches(_ ctx: inout GraphicsContext, mirrored: Bool, origin: CGFloat, specialY: CGFloat) {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: mirrored ? 360 - x : x, y: y) }
        for (color, offset) in [(special, CGFloat.zero), (rapid, 3.5)] {
            var line = Path()
            line.move(to: point(origin, specialY + offset))
            line.addLine(to: point(324 + offset, specialY + offset))
            line.addLine(to: point(340 + offset, specialY - 18 + offset))
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        }
        var tail = Path()
        tail.move(to: point(origin, specialY))
        tail.addLine(to: point(29, specialY))
        tail.addLine(to: point(8, 53))
        ctx.stroke(tail, with: .color(special), lineWidth: 3)
        let font = LCDFont.gothic(size: 5.5, weight: .bold)
        ctx.draw(Text(verbatim: "土浦方面").font(font).foregroundColor(.black), at: point(15, 57))
        ctx.draw(Text(verbatim: "日暮里\n上野方面").font(font).foregroundColor(.black), at: point(343, 9))
    }
}
