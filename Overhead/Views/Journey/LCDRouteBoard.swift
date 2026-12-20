import SwiftUI
import Backbone

/// Both rows read in the direction of travel. Keihin starts on the lower row.
struct LCDRouteBoard: View {
    enum Layout { case keihin, metro, joban }
    let layout: Layout
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    let language: TrainLCDLanguage
    let now: Date
    let markerLit: Bool
    var closeUp = false
    var numbered = false

    private struct Column: Identifiable {
        let id: Int
        let station: Station
        let served: Bool
        let beyondTerminus: Bool
        let passed: Bool
        let selected: Bool
        let minutes: Int?
    }

    // Leave room outside the Chiyoda station columns for the return line.
    private static let metroSpan: CGFloat = 310
    private static let metroMargin: CGFloat = 14
    private var metro: Bool { layout == .metro }
    private var reversed: Bool { orientation == .left }
    private var keihin: Bool { layout == .keihin && journey.line.id == "Railway:JR-East.KeihinTohoku" }

    // JK47's departure map consolidates parallel services on the way to Urawa.
    private var departingOmiya: Bool {
        numbered && keihin && state.currentStationIndex == 0 && journey.service.originatesAtStart
            && journey.service.timetable.first?.stationId == "Station:JR-East.KeihinTohoku.Omiya"
            && journey.boardingStationId == journey.service.timetable.first?.stationId
    }

    // On the original E233 display the English local map trades the footer
    // for a taller station-name area. The numbered display keeps its code row.
    private var tallNames: Bool { keihin && closeUp && !numbered && language.isLatin }

    private var columns: [Column] {
        var (stations, focus) = metro ? journey.lcdLinearRoute(state, operatorPrefix: "Railway:TokyoMetro.")
            : layout == .joban ? journey.jobanRoute(state)
            : (journey.journeyStations, state.currentStationIndex ?? state.segmentTo)
        // Keep the same fold for short workings and for passengers riding
        // only part of a train's route. The service determines which dots light.
        if keihin, stations.indices.contains(focus), stations.count >= 2,
           let line = StaticTrainData.line(withId: journey.line.id, on: journey.serviceDay.midday),
           let first = line.stations.firstIndex(where: { $0.id == stations[0].id }),
           let next = line.stations.firstIndex(where: { $0.id == stations[1].id }) {
            let full = line.trainLine.stations
            let ordered = next < first ? Array(full.reversed()) : full
            if let index = ordered.firstIndex(where: { $0.id == stations[focus].id }) {
                // Keep any journey-specific spelling and script overrides.
                let supplied = Dictionary(journey.line.stations.map { ($0.id, $0) },
                                          uniquingKeysWith: { first, _ in first })
                stations = ordered.map { supplied[$0.id] ?? $0 }
                focus = index
            }
        }
        let served = Set(journey.serviceCallIDs)
        let entries = journey.lcdStationTimes
        let seconds = journey.railSeconds(at: now) - state.delayMinutes * 60
        // Keep the current stop on screen even for a long through service.
        let capacity = closeUp ? 8 : (metro ? 40 : 48)
        // Determine the terminus before splitting into rows. A rapid can
        // pass the last station on a row and still continue on the next.
        let serviceEnd = keihin ? (stations.lastIndex { served.contains($0.id) }.map { $0 + 1 } ?? stations.count) : stations.count
        let end = closeUp ? serviceEnd : stations.count
        let start = max(0, min(focus - (closeUp ? 0 : capacity / 4), end - capacity))
        return stations.indices.prefix(end).dropFirst(start).prefix(capacity).map { index in
            let station = stations[index]
            let entry = entries[station.id]
            let arrival = entry?.arrivalSeconds() ?? entry?.departureSeconds()
            let past = index < focus
            return Column(id: index, station: station, served: served.contains(station.id), beyondTerminus: index >= serviceEnd,
                          passed: past, selected: index == focus, minutes: past || (index == focus && state.currentStationIndex != nil)
                            ? nil : arrival.map { max(0, ($0 - seconds + 59) / 60) })
        }
    }

    // Keep a through-service junction at the fold when both lines fit.
    private func rowBreak(_ stops: [Column]) -> Int {
        guard stops.count > 7 else { return stops.count }
        let middle = (stops.count + 1) / 2
        if keihin, let split = stops.firstIndex(where: { $0.station.id == "Station:JR-East.KeihinTohoku.Yurakucho" }) {
            return stops.first?.station.id == "Station:JR-East.KeihinTohoku.Ofuna" ? split : split + 1
        }
        guard metro, journey.line.id.contains("+") else { return middle }
        let changes = stops.indices.dropFirst().filter { index in
            guard index <= 20, stops.count - index <= 20 else { return false }
            let previous = stops[index - 1].station.stationCode.prefix(while: \.isLetter)
            let next = stops[index].station.stationCode.prefix(while: \.isLetter)
            return !previous.isEmpty && !next.isEmpty && previous != next
        }
        return changes.min { abs($0 - middle) < abs($1 - middle) } ?? middle
    }

    var body: some View {
        let stops = columns
        let showsMinutes = stops.contains { $0.minutes != nil }
        let singleRow = metro && !journey.line.isCustom
            && journey.line.id == "Railway:TokyoMetro.Ginza" && stops.count <= 19
        let split = closeUp || singleRow ? stops.count : rowBreak(stops)
        let first = Array(stops.prefix(split))
        let second = Array(stops.dropFirst(split))
        let count = max(first.count, second.count)
        let lowerFirst = layout == .keihin && (!keihin || stops.first?.station.id != "Station:JR-East.KeihinTohoku.Omiya")
        VStack(spacing: 0) {
            if layout == .joban {
                let legs = journey.line.id.split(separator: "+").compactMap { StaticTrainData.line(withId: String($0))?.trainLine }
                HStack(spacing: 6) {
                    ForEach(legs.prefix(4)) { line in
                        HStack(spacing: 2) {
                            Capsule().fill(JourneyViewModel.lcdColor(line)).frame(width: 16, height: 4)
                                .overlay(Circle().fill(.white).frame(width: 2))
                            Text(verbatim: line.name)
                                .font(LCDFont.gothic(size: 5, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.4)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 8)
                .frame(height: 8)
            }
            if !second.isEmpty {
                row(lowerFirst ? second : first, count: keihin ? (lowerFirst ? second.count : first.count) : count, continuation: lowerFirst, showsMinutes: showsMinutes)
            }
            if singleRow {
                ginzaOverview(stops)
            } else {
                row(!lowerFirst && !second.isEmpty ? second : first, count: count, continuation: !lowerFirst && !second.isEmpty, showsMinutes: showsMinutes)
            }
            if !tallNames {
                let keihinNote = keihin && closeUp && language == .ja
                Text(verbatim: closeUp && language.isLatin ? "Transfer and waiting times are not included. Times may differ by train." : metro ? "運転状況により、多少時間は異なります。" :
                        "のりかえ、待合せ時間は含まれません。電車により多少時間が異なります。")
                    .font(LCDFont.gothic(size: keihinNote ? 5.35 : 6, weight: keihinNote ? .bold : .regular))
                    .opacity(showsMinutes ? 1 : 0)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .frame(height: 10)
                    .padding(.trailing, singleRow ? 1 : 6)
                    .padding(.bottom, singleRow ? 2 : 0)
            }
        }
        .overlay {
            if metro && !second.isEmpty {
                Canvas { ctx, size in
                    let height = (size.height - 10) / 2
                    let top = (height - 63) / 2 + 14.5
                    // Both rows read in the same direction. The second row
                    // ends at the opposite margin to the first row's origin.
                    if reversed {
                        ctx.translateBy(x: size.width, y: 0)
                        ctx.scaleBy(x: -1, y: 1)
                    }
                    let pitch = Self.metroSpan / CGFloat(count)
                    let exit = Self.metroMargin + pitch * CGFloat(first.count)
                    let entry = size.width - Self.metroMargin - pitch * CGFloat(second.count)
                    let right = exit + 8
                    let left = entry - 8
                    let bottom = height + top
                    var returnLine = Path()
                    returnLine.move(to: CGPoint(x: exit, y: top))
                    returnLine.addLine(to: CGPoint(x: right - 4, y: top))
                    returnLine.addQuadCurve(to: CGPoint(x: right, y: top + 4), control: CGPoint(x: right, y: top))
                    returnLine.addLine(to: CGPoint(x: right, y: height - 4))
                    returnLine.addQuadCurve(to: CGPoint(x: right - 4, y: height), control: CGPoint(x: right, y: height))
                    returnLine.addLine(to: CGPoint(x: left + 4, y: height))
                    returnLine.addQuadCurve(to: CGPoint(x: left, y: height + 4), control: CGPoint(x: left, y: height))
                    returnLine.addLine(to: CGPoint(x: left, y: bottom - 4))
                    returnLine.addQuadCurve(to: CGPoint(x: left + 4, y: bottom), control: CGPoint(x: left, y: bottom))
                    let entering = second.first?.selected == true && state.currentStationIndex == nil
                    returnLine.addLine(to: CGPoint(x: entering ? entry - 4 : entry, y: bottom))
                    ctx.stroke(returnLine, with: .color(first.last?.passed == true ? .gray : lineColor),
                               style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                }
            }
        }
        // The taller numbered header takes space from the blank top margin
        // above the station names. The minute strip and footer stay put.
        .padding(.top, keihin && numbered && closeUp ? -3.25 : 0)
        .background(LinearGradient(colors: [.white, Color(hex: "#EAF0F3")],
                                   startPoint: .top, endPoint: .bottom))
    }

    // Original Series 1000 passenger monitor. Even the longest names fit
    // below one continuous bar. Two-character names span three character cells.
    private func ginzaOverview(_ stops: [Column]) -> some View {
        let ordered = reversed ? Array(stops.reversed()) : stops
        // The 19 cells span 333 points with the smaller margin at the terminus.
        let width: CGFloat = 333
        let pitch = width / CGFloat(max(1, stops.count))
        let moving = state.currentStationIndex == nil
        // The 1000 series has a shared highlight and hard center seam
        // across the passed section, active bar and moving chevron.
        func gloss(_ rect: CGRect) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [
                .init(color: .white.opacity(0.28), location: 0),
                .init(color: .white.opacity(0.12), location: 0.499),
                .init(color: .black.opacity(0.18), location: 0.5),
                .init(color: .black.opacity(0.02), location: 1)
            ]), startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY))
        }
        return VStack(spacing: 0) {
            Canvas { context, size in
                let bar = CGRect(x: 0, y: 12, width: size.width - pitch / 2 - 4, height: 9)
                let tip = LCDPositionArrow(left: false, moving: false, depth: 5 / bar.width).path(in: bar)
                context.drawLayer { layer in
                    if reversed {
                        layer.translateBy(x: size.width, y: 0)
                        layer.scaleBy(x: -1, y: 1)
                    }
                    layer.clip(to: tip)
                    layer.fill(tip, with: .color(lineColor))
                    let passed = stops.prefix { $0.passed }.count
                    layer.fill(Path(CGRect(x: 0, y: bar.minY, width: CGFloat(passed) * pitch, height: bar.height)),
                               with: .color(Color(hex: "#A6ADB6")))
                    layer.fill(tip, with: gloss(bar))
                }
                for (index, column) in ordered.enumerated() {
                    let x = (CGFloat(index) + 0.5) * pitch
                    let terminal = column.id == stops.last?.id
                    let radius: CGFloat = terminal ? 4 : 3.5
                    let dot = Path(ellipseIn: CGRect(x: x - radius, y: 16.5 - radius, width: 2 * radius, height: 2 * radius))
                    context.fill(dot, with: .color(.white.opacity(column.passed ? 0.5 : 1)))
                    if terminal { context.stroke(dot, with: .color(lineColor), lineWidth: 1) }
                }
                // Paint last so the next white dot cannot cover the arrow tip.
                if let index = ordered.firstIndex(where: { $0.selected }) {
                    let x = (CGFloat(index) + 0.5) * pitch
                    // Leave a gap before the next dot on the 19-stop map.
                    let shift = pitch / 2 + 1.8
                    let center = moving ? x + (reversed ? shift : -shift) : x
                    // The arrow projects above and below the rail but clears the code row.
                    let bounds = CGRect(x: center - 6, y: 10.75, width: 12, height: 11.5)
                    let marker = LCDPositionArrow(left: reversed, moving: moving, depth: moving ? 0.43 : 0.3).path(in: bounds)
                    context.fill(marker, with: .color(markerLit ? Color(hex: "#D7000F") : Color(hex: "#0059BB")))
                    context.fill(marker, with: gloss(bounds))
                    context.stroke(marker, with: .color(.white), lineWidth: 0.65)
                }
            }
            .frame(height: 20.5)
            .overlay(alignment: reversed ? .topLeading : .topTrailing) {
                if stops.contains(where: { $0.minutes != nil }) {
                    Text(verbatim: "分").font(LCDFont.gothic(size: 5.5, weight: .bold))
                        .offset(x: reversed ? -5 : 5, y: 3)
                }
            }
            HStack(spacing: 0) {
                ForEach(ordered) { column in
                    LCDMapLabel(text: column.station.lcdHyphenatedCode, font: LCDFont.badge(size: 6, weight: .bold))
                        .frame(width: pitch - 1, height: 8)
                        .frame(width: pitch)
                        .opacity(column.passed ? 0.45 : 1)
                        .overlay(alignment: .top) {
                            if let minutes = column.minutes {
                                // G18 shows 13-pixel numerals in an 18-pixel tile at 720 wide.
                                LCDMapLabel(text: String(minutes), font: .custom("HelveticaNeue-Medium", fixedSize: 8.75))
                                    .offset(y: 0.25)
                                    .frame(width: 11, height: 8.5)
                                    .background(Color(hex: "#E5ECF4"))
                                    .offset(y: -20.5)
                            }
                        }
                }
            }
            lineColor.frame(height: 0.6)
            HStack(alignment: .top, spacing: 0) {
                ForEach(ordered) { column in
                    let name = language.isLatin ? column.station.name : language.name(column.station)
                    VerticalStationName(name: name, fontSize: 10.5, weight: .medium, charBox: 10.25,
                                        availableHeight: name.count == 2 ? 31 : 51,
                                        color: column.passed ? .gray : .black, justifiedSingle: name.count == 2, gothic: true)
                        .frame(width: pitch, alignment: .top)
                }
            }
            .padding(.top, 2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .frame(width: width)
        .offset(x: reversed ? -1.2 : 1.2)
        .padding(.top, 11.5)
    }

    private func row(_ stops: [Column], count: Int, continuation: Bool, showsMinutes: Bool) -> some View {
        let codes = numbered && keihin && closeUp
        let arrowsAtLeft = reversed != continuation
        let ordered = reversed ? Array(stops.reversed()) : stops
        // JK-18 through JK-11 span 552 pixels on the numbered 720-wide panel.
        // Both original Sakuragichō maps span 118 pixels per stop at 1080 wide.
        // The angled English labels need extra height above the strip.
        let original = keihin && closeUp && !codes
        let localSpan: CGFloat = codes ? 316 : original ? 314 : 308
        let pitch = (closeUp ? localSpan : metro ? Self.metroSpan : 332) / CGFloat(max(count, 1))
        let width = pitch * CGFloat(stops.count)
        let panelWidth = width + (closeUp ? 360 - localSpan : 28)
        let height: CGFloat = closeUp ? (codes ? 16.5 : original ? 17.5 : 18) : (metro ? 9 : 13)
        let y: CGFloat = closeUp ? (codes ? 63 : tallNames ? 69 : original ? 58 : 60) : (metro ? 10 : layout == .joban ? 38 : 44)
        let passed = stops.prefix(while: { $0.passed }).count
        let overviewPointerWidth: CGFloat = 6
        let rim: CGFloat = 1.2
        // Ōmiya's three-digit counts have a wider tile. Keep one point
        // between the black rim and the near edge of the selected tile.
        let selectedMinutes = stops.first(where: { $0.selected })?.minutes ?? 0
        let overviewShift: CGFloat = (selectedMinutes > 99 ? 4.5 : 4) + overviewPointerWidth / 2 + rim + 1
        let rearMargin: CGFloat = tallNames ? 17.5 : original ? 18.5 : 19
        let inset: CGFloat = codes ? (reversed ? 24 : 20)
            : keihin && closeUp ? (reversed ? 360 - localSpan - rearMargin : rearMargin) : closeUp && reversed ? 38 : 14
        let movingShift = layout == .keihin && !closeUp ? overviewShift : pitch / 2 - (codes ? 1 : 0)
        var boundary = passed == 0 ? 0 : CGFloat(passed) * pitch + 14
        if keihin && closeUp && passed > 0 {
            // The close-up rail has a different rear margin from the overview.
            // Keep the gray/blue seam under the pointer as the last stops pass.
            let rearInset = reversed ? panelWidth - width - inset : inset
            boundary = rearInset + (CGFloat(passed) + 0.5) * pitch
            if state.currentStationIndex == nil { boundary -= movingShift }
        }
        if keihin && !closeUp && passed > 0 && passed < stops.count && state.currentStationIndex == nil {
            // The gray-to-blue transition runs through the moving pointer,
            // even when the two rows have different column pitches.
            boundary += pitch / 2 - overviewShift
        }
        let afterTerminus = stops.reversed().prefix { $0.beyondTerminus }.count
        let inactive = afterTerminus == 0 ? 0 : CGFloat(afterTerminus) * pitch + 14
        return ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                let band = CGRect(x: 0, y: y, width: panelWidth, height: height)
                let fullPanel = ctx
                if closeUp {
                    var outline = band
                    if keihin {
                        // The numbered bar runs to the rear edge behind the unit.
                        outline = codes ? CGRect(x: reversed ? 5 : 0, y: y, width: band.width - 5, height: height)
                                        : band.insetBy(dx: 6, dy: 0)
                    }
                    // The unnumbered bar tapers just beyond the minute unit.
                    ctx.clip(to: LCDPositionArrow(left: reversed, moving: false, depth: codes ? 0.025 : 0.04).path(in: outline))
                } else if metro {
                    // The return line joins the square ends. Only the final
                    // station has a point, just past its white stop dot.
                    let start: CGFloat = continuation ? Self.metroMargin : 7
                    let end: CGFloat = continuation ? 4 : Self.metroMargin
                    let rail = CGRect(x: reversed ? end : start, y: y,
                                      width: panelWidth - start - end, height: height)
                    ctx.clip(to: continuation
                        ? LCDPositionArrow(left: reversed, moving: false, depth: 5 / rail.width).path(in: rail)
                        : Path(rail))
                } else if keihin {
                    // The two rows meet at a pointed end and a matching notch.
                    // Keep the square ends inset from the bezel as well.
                    let left = band.minX + 3.5
                    let right = band.maxX - 3.5
                    let edge = arrowsAtLeft ? left : right
                    let tip = edge + (arrowsAtLeft ? 4 : -4)
                    let back = arrowsAtLeft ? right : left
                    var outline = Path()
                    outline.addLines([
                        CGPoint(x: back, y: band.minY),
                        CGPoint(x: continuation ? edge : tip, y: band.minY),
                        CGPoint(x: continuation ? tip : edge, y: band.midY),
                        CGPoint(x: continuation ? edge : tip, y: band.maxY),
                        CGPoint(x: back, y: band.maxY)
                    ])
                    outline.closeSubpath()
                    ctx.clip(to: outline)
                }
                ctx.fill(Path(band), with: .color(Color(hex: "#A6ADB6")))
                for run in LCDBandSegments.of(ordered.map(\.station), on: journey, fallback: lineColor,
                                               columnWidth: pitch, origin: inset, travelsForward: !reversed) {
                    let low = max(run.start, reversed ? inactive : boundary)
                    let high = min(run.end ?? band.width, reversed ? band.width - boundary : band.width - inactive)
                    guard high > low, passed < stops.count else { continue }
                    ctx.fill(Path(CGRect(x: low, y: y, width: high - low, height: height)), with: .color(run.color))
                }
                // Minutes sit above the Metro bar and the next-stop chevron
                // can straddle its leading edge at the through-service fold.
                if metro { ctx = fullPanel }
                let badgeSide: CGFloat = closeUp ? (codes ? 13 : tallNames ? 14.5 : keihin ? 15 : 14) : keihin ? 8 : 9
                var markerBounds = CGRect.null
                for (i, col) in ordered.enumerated() {
                    let x = inset + pitch * (CGFloat(i) + 0.5)
                    if metro {
                        if col.served {
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 3.3, y: y + 1.2, width: 6.6, height: 6.6)),
                                     with: .color(.white.opacity(col.passed ? 0.45 : 0.9)))
                        } else {
                            chevron(&ctx, x: x, y: y + height / 2, color: .white.opacity(0.65), size: 3)
                        }
                    }
                    let center = CGPoint(x: x, y: metro ? 5 : y + height / 2)
                    let boxWidth: CGFloat = codes ? 20 : keihin && !closeUp && (col.minutes ?? 0) > 99 ? 9 : badgeSide
                    // A rapid shows a pale chevron in place of the minute tile
                    // at each skipped stop on the active part of the overview.
                    if keihin && !closeUp && !col.served && !col.passed && !col.beyondTerminus {
                        chevron(&ctx, x: x, y: center.y, color: .white.opacity(0.75), size: 3.1, depth: 0.54)
                    }
                    if !metro, col.served, !col.passed, !col.selected || state.currentStationIndex == nil {
                        let rect = CGRect(x: x - boxWidth / 2, y: center.y - badgeSide / 2, width: boxWidth, height: badgeSide)
                        if layout == .joban {
                            ctx.fill(Path(ellipseIn: rect), with: .color(col.selected ? .yellow : .white))
                        } else {
                            ctx.fill(Path(rect), with: .color(.white))
                        }
                    }
                    if let minutes = col.minutes, keihin && (!closeUp || minutes > 99) {
                        // Keep the same cap height as the shorter counts. Only
                        // compress the width when the digits exceed their box.
                        let digitSize: CGFloat = codes ? 14.5 : closeUp ? 7.7 * 1.55 : 6.8
                        let text = ctx.resolve(Text(verbatim: String(minutes))
                            .font(LCDFont.latin(size: digitSize, weight: .bold)).foregroundColor(.black))
                        let width = text.measure(in: CGSize(width: 128, height: 24)).width
                        var digits = ctx
                        digits.translateBy(x: center.x, y: center.y)
                        digits.scaleBy(x: min(1, (boxWidth - 1) / max(1, width)), y: 1)
                        digits.draw(text, at: .zero)
                    } else if let minutes = col.minutes {
                        let digitSize: CGFloat = codes ? 14.5
                            : (minutes > 99 ? 4.5 : keihin && closeUp ? 7.7 : 6.8) * (closeUp ? 1.55 : 1)
                        ctx.draw(Text(verbatim: String(minutes))
                            .font(LCDFont.latin(size: digitSize, weight: .bold))
                            .foregroundColor(.black), at: center)
                    }
                    if layout == .joban, col.station.stationCode.prefix(while: \.isLetter) == "C" {
                        ctx.draw(Text(verbatim: col.station.lcdHyphenatedCode)
                            .font(LCDFont.badge(size: 5, weight: .bold))
                            .foregroundColor(col.passed ? .gray : .black),
                            at: CGPoint(x: x, y: band.maxY + 3.5))
                    }
                    if layout == .joban && col.passed {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 2, y: band.midY - 2, width: 4, height: 4)), with: .color(.white))
                    }
                    if col.selected {
                        let moving = state.currentStationIndex == nil
                        let jr = layout == .keihin
                        // Blink between opaque greens so the band never shows through.
                        let tint: Color = jr ? Color(hex: markerLit ? "#008645" : "#006737") : (markerLit ? .red : layout == .joban ? Color(hex: "#8E161B") : .indigo)
                        let w: CGFloat
                        if keihin && !closeUp {
                            // Ōmiya overview uses a narrow pointer even while stopped.
                            w = overviewPointerWidth
                        } else if moving {
                            w = min(pitch - (keihin ? 6 : 9), height * 0.72)
                        } else if original {
                            // The Sakuragichō pointer spans 37 pixels on a 720-wide panel.
                            w = min(pitch - 2, 18.5)
                        } else {
                            // JK11 spans about 60 pixels including both black edges
                            // on the 1080-wide panel.
                            w = min(pitch - 2, codes ? 17.4 : height)
                        }
                        // The JK11 black lip extends 0.4 points farther down
                        // than the upper rim. Center the complete silhouette.
                        let insetY: CGFloat = original ? 1.9 : codes ? 1.45 : jr ? rim : 0.5
                        // The overview rows have different pitches. Keep one point
                        // of blue between the black tip and the next minute box.
                        // On the numbered strip the moving marker sits between
                        // the minute unit at the rear edge and the first box.
                        var mx = moving ? x + (reversed ? movingShift : -movingShift) : x
                        if codes && !moving {
                            // The stopped tip leads the center of the JK code slightly.
                            mx += reversed ? -0.8 : 0.8
                        }
                        if codes && moving && showsMinutes && i == (reversed ? ordered.count - 1 : 0) {
                            // Balance the gap between the rear lip and (min)
                            // against the gap from the tip to the minute box.
                            mx += reversed ? -0.65 : 0.65
                        }
                        if keihin && !closeUp && continuation && moving {
                            // Clear the inner point of the notch on the first approach.
                            let clearance = 7.5 + w / 2 + rim + 0.25
                            mx = min(max(mx, clearance), band.width - clearance)
                        }
                        // Match the wider flat back on the Jōban corridor map.
                        // Keep the dot and nose fixed, and leave room for the
                        // minute unit at the origin and the chevrons at the fold.
                        let origin = layout == .joban && !moving && !continuation && col.id == 0
                        let extra = origin ? max(0, min(14, pitch / 2) - w / 2) : 0
                        let rect = CGRect(x: mx - w / 2 - (reversed ? 0 : extra),
                                          y: y + insetY - (codes ? 0.2 : 0),
                                          width: w + extra, height: height - 2 * insetY)
                        if layout == .joban { markerBounds = rect }
                        let depth: CGFloat = keihin && !closeUp ? 0.74 : moving ? 0.44 : 0.26 * w / rect.width
                        let arrow = LCDPositionArrow(left: reversed, moving: moving && !jr, depth: depth).path(in: rect)
                        if original {
                            // The pre-numbering panel casts a dark edge below
                            // and behind the arrow. Mirror only the horizontal offset.
                            var shadow = ctx
                            shadow.addFilter(.shadow(color: .black.opacity(0.8), radius: 0.9,
                                                     x: reversed ? 1.9 : -1.9, y: 1.65, options: .shadowOnly))
                            shadow.fill(arrow, with: .color(.black))
                            // A fine black edge remains visible beyond the white
                            // stroke at the tip, away from the offset shadow.
                            ctx.stroke(arrow, with: .color(.black.opacity(0.65)),
                                       style: StrokeStyle(lineWidth: 1.65, lineJoin: .round))
                        } else if jr {
                            // The numbered strip and overview have a solid rim around the tip.
                            markerBounds = rect.insetBy(dx: -rim, dy: -rim)
                            let outline = StrokeStyle(lineWidth: 2 * rim, lineJoin: .round)
                            if codes {
                                // JK11 has a hard black lip below and behind the
                                // white keyline, mirrored with the travel direction.
                                let overhang: CGFloat = moving ? 0.55 : 0.3
                                let lip = arrow.offsetBy(dx: reversed ? overhang : -overhang, dy: 0.4)
                                ctx.stroke(lip, with: .color(.black), style: outline)
                            }
                            ctx.stroke(arrow, with: .color(.black), style: outline)
                        }
                        if codes || (keihin && !closeUp) {
                            // JK11 and the two-row Yokohama map split at the tip.
                            // Paint over a solid base so fractional pixels at the
                            // seam cannot expose the black outline beneath it.
                            ctx.drawLayer { layer in
                                layer.clip(to: arrow)
                                layer.fill(Path(rect), with: .color(tint))
                                let upper = rect.divided(atDistance: rect.height / 2, from: .minYEdge).slice
                                layer.fill(Path(upper), with: .color(Color(hex: markerLit ? "#559D42" : "#417A33")))
                            }
                        } else {
                            ctx.fill(arrow, with: .color(tint))
                        }
                        let whiteEdge: CGFloat = codes ? 0.7 : original ? 1 : 0.8
                        ctx.stroke(arrow, with: .color(.white), lineWidth: whiteEdge)
                        if !moving && layout == .joban {
                            ctx.fill(Path(ellipseIn: CGRect(x: mx - 2, y: band.midY - 2, width: 4, height: 4)), with: .color(.white))
                        }
                    }
                }
                if !metro && !closeUp {
                    // Two slits leave three blue points, including the cut end.
                    let margins: [CGFloat] = keihin ? [9.5, 13.5] : [3.5, 8, 12.5]
                    for margin in margins {
                        let x = arrowsAtLeft ? margin : band.width - margin
                        // At the fold the train can occupy the continuation marks.
                        let halfSpan = height / 2 * 0.35
                        if x + halfSpan + 1 >= markerBounds.minX && x - halfSpan - 1 <= markerBounds.maxX { continue }
                        var gap = ctx
                        if keihin { gap.blendMode = .destinationOut }
                        chevron(&gap, x: x, y: band.midY,
                                color: .white, size: height / 2, left: reversed)
                    }
                }
                // Metro prints 分 just beyond the final count on each row,
                // even when the return row runs in the same direction.
                let unitX: CGFloat
                if keihin && closeUp {
                    // Leave room for the moving pointer behind the first station.
                    let margin: CGFloat = state.currentStationIndex == nil ? 7 : 18
                    let originalMargin: CGFloat = tallNames ? 29 : 31
                    unitX = codes ? (reversed ? band.width - margin : margin)
                        : (reversed ? originalMargin : band.width - originalMargin)
                } else {
                    let margin: CGFloat = keihin ? 9.5 : 7
                    unitX = metro ? (reversed ? 7 : band.width - 7)
                        : closeUp ? (reversed ? 24 : band.width - 24) : (arrowsAtLeft ? band.width - margin : margin)
                }
                guard showsMinutes, layout == .keihin || ordered.contains(where: { $0.minutes != nil }) else { return }
                if !closeUp && unitX + 7 >= markerBounds.minX && unitX - 7 <= markerBounds.maxX { return }
                // The overview unit sits below the pointer's centerline.
                let unitOffset: CGFloat = closeUp ? (codes ? 0 : 3) : keihin ? 2 : 0
                let numberedUnit = codes && state.currentStationIndex != nil
                ctx.draw(Text(verbatim: metro ? "分" : (closeUp && language.isLatin ? "(min)" : "（分）"))
                    .font(LCDFont.label(language, size: numberedUnit ? 7.5 : codes ? 5 : closeUp ? 6 : 4.5, weight: .bold))
                    .foregroundColor(metro ? .black : .white),
                    at: CGPoint(x: unitX, y: metro ? 5 : band.midY + unitOffset))
            }
            HStack(spacing: 0) {
                ForEach(ordered) { col in
                    VStack(spacing: 1) {
                        if metro {
                            Text(verbatim: col.station.lcdHyphenatedCode)
                                .font(LCDFont.badge(size: 5.5, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.5)
                                .frame(width: pitch - 1, height: 7)
                        }
                        let name = metro && col.station.id == "Station:TokyoMetro.Chiyoda.MeijiJingumae" && col.station.name == "明治神宮前" && (language == .ja || language.isLatin)
                            ? "明治神宮前（原宿）"
                            : language.isLatin && !closeUp ? col.station.name : keihin
                            ? col.station.keihinDisplayName(language) : language.name(col.station)
                        let columns = CGFloat(max(1, name.lcdStationColumns.count))
                        let font = min(closeUp ? 14 : (metro ? 8 : 9), (pitch - 2 - (columns - 1)) / columns)
                        let labelHeight: CGFloat = closeUp ? (codes ? 48 : tallNames ? 65 : 55) : (metro ? 35 : layout == .joban ? 34 : 40)
                        if closeUp && language.isLatin {
                            angledName(name, pitch: pitch, height: labelHeight,
                                       trailingSpace: layout == .keihin && col.id == ordered.last?.id ? panelWidth - width - inset : nil)
                        } else {
                            // On both Keihin maps 横浜 and 桜木町 share a three-cell
                            // block above the band. Only longer names reach higher.
                            let shortName = keihin && closeUp && language == .ja && columns == 1 && name.count <= 3
                            VerticalStationName(name: name, fontSize: font, charBox: font,
                                                availableHeight: shortName ? 3 * font : labelHeight, color: .black,
                                                columnAnchor: metro ? .top : .bottom, justifiedSingle: closeUp && (!keihin || columns == 1),
                                                gothic: true, splitQualifier: true, justifySplit: !keihin)
                                .frame(height: labelHeight, alignment: metro ? .top : .bottom)
                                // 蕨 occupies the middle cell of the three-character block.
                                .offset(y: codes && shortName && name.count == 1 ? -font : 0)
                        }
                        if codes, col.station.keihinNumber != nil {
                            Text(verbatim: col.station.lcdHyphenatedCode)
                                .font(LCDFont.badge(size: 7.8, weight: .bold))
                                .frame(height: 8)
                        }
                    }
                    .foregroundColor(.black)
                    .opacity(col.passed || !col.served ? 0.35 : 1)
                    .frame(width: pitch)
                }
            }
            .offset(x: inset, y: metro ? 19 : layout == .joban ? 1 : codes ? 6 : tallNames ? 4.5 : original ? 1 : 2)
            if closeUp {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(ordered) { col in
                        let lines = col.served && !col.passed ? journey.lcdTransfers(at: col.station) : []
                        Group {
                            if keihin && col.served && !col.passed {
                                KeihinConnections(lines: lines, language: language, station: col.station, numbered: numbered, departingOmiya: departingOmiya)
                            } else {
                                LCDConnectionStack(lines: lines, language: language, height: 49, fontSize: 6)
                            }
                        }
                        .frame(width: pitch)
                    }
                }
                .offset(x: inset, y: y + height + (codes ? 1 : original ? 1.25 : 2))
            }
        }
        .frame(width: panelWidth, height: closeUp ? (tallNames ? 139 : 129) : layout == .joban ? 58 : 63)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: (metro && continuation ? !reversed : reversed) ? .trailing : .leading)
    }

    private func angledName(_ name: String, pitch: CGFloat, height: CGFloat, trailingSpace: CGFloat?) -> some View {
        let rows = name.lcdRows(after: 11)
        return Canvas { context, size in
            let stacked = layout == .keihin && rows.count == 2
            // On the original E233, Higashi- and Kanagawa straddle the
            // station center. The second row ends just above the strip.
            let inset: CGFloat = tallNames ? (stacked ? 3.6 : 2.2) : (rows.count == 2 ? 5 : 1)
            let rise: CGFloat = tallNames ? (stacked ? 9.6 : 3.4) : (stacked ? 10 : 5)
            context.translateBy(x: size.width / 2 - inset, y: size.height - rise)
            context.rotate(by: .degrees(-60))
            for (i, row) in rows.enumerated() {
                let label = context.resolve(Text(verbatim: row)
                    .font(LCDFont.latin(size: tallNames ? 13 : 11.8, weight: .bold)).foregroundColor(.black))
                let width = label.measure(in: CGSize(width: 2048, height: 20)).width
                context.drawLayer { layer in
                    let baseline = CGFloat(i) * (tallNames ? 11.6 : 11)
                    let angle = CGFloat.pi / 3
                    // Rotation lowers the second row, giving its longer name
                    // more headroom before it reaches the header divider.
                    let headroom = height - rise - 1 + baseline * cos(angle)
                    var limit = tallNames ? headroom / sin(angle) : height - (stacked ? 6 : 1)
                    if let trailingSpace {
                        // The second line rotates toward the bezel. Reserve room
                        // for its descenders and keep the first line at full width.
                        let space = pitch / 2 + inset + trailingSpace - 3
                        limit = min(limit, (space - (baseline + 6) * sin(angle)) / cos(angle))
                    }
                    layer.scaleBy(x: min(1, limit / max(1, width)), y: 1)
                    layer.draw(label, at: CGPoint(x: 0, y: baseline), anchor: .leading)
                }
            }
        }
        // Angled names extend into the unused space above the next column.
        // Keep the station pitch while giving the canvas room to draw them.
        .frame(width: pitch + height * 2, height: height)
        .frame(width: pitch, height: height)
    }

    private func chevron(_ ctx: inout GraphicsContext, x: CGFloat, y: CGFloat,
                         color: Color, size: CGFloat, left: Bool? = nil, depth: CGFloat = 0.35) {
        let sign: CGFloat = (left ?? reversed) ? -1 : 1
        var path = Path()
        path.move(to: CGPoint(x: x - sign * size * depth, y: y - size))
        path.addLine(to: CGPoint(x: x + sign * size * depth, y: y))
        path.addLine(to: CGPoint(x: x - sign * size * depth, y: y + size))
        ctx.stroke(path, with: .color(color), lineWidth: 1.2)
    }
}

extension Station {
    var lcdHyphenatedCode: String {
        let letters = stationCode.prefix(while: \.isLetter)
        let digits = stationCode.dropFirst(letters.count)
        guard !letters.isEmpty, digits.first?.isNumber == true else { return stationCode }
        return "\(letters)-\(digits)"
    }
}
