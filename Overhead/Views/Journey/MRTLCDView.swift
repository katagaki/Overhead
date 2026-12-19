import SwiftUI
import Backbone

// MARK: - MRT LCD View (Singapore STARiS 2.0 — C151B / C151C)

/// Paired STARiS 2.0 displays, with the local view on the left and the line diagram on the right.
struct MRTLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 360
    private static let designHeight: CGFloat = designWidth * 9 / 16

    private static let panelBlack = Color(hex: "#0B0C10")
    private static let upcomingGreen = Color(hex: "#97EF78")
    private static let nextRed = Color(hex: "#DF174F")
    private static let headlineCoral = Color(hex: "#E84552")
    private static let trainEndsYellow = Color(hex: "#E7EE75")

    // Transfer codes can precede the ridden line in a custom station's
    // slash-separated badge. Select the common trunk before laying out the map.
    private var trunk: String? {
        guard !journey.line.stations.isEmpty else { return nil }
        return ["NS", "EW"].first { prefix in
            journey.line.stations.allSatisfy { station in
                station.stationCode.split(separator: "/").contains {
                    $0.trimmingCharacters(in: .whitespaces).hasPrefix(prefix)
                }
            }
        }
    }

    // STARiS keeps the diagram in station-number order even when the
    // train runs toward smaller numbers. Only reverse a consistently
    // descending line. The local strip still follows the timetable.
    private func diagramStations(trunk: String?) -> [Station] {
        let stations = journey.line.stations
        guard let trunk, stations.count > 1 else { return stations }
        var previous = Int.max
        for station in stations {
            let codes = station.stationCode.split(separator: "/").lazy.map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard let code = codes.first(where: { $0.hasPrefix(trunk) }),
                  let number = Int(code.dropFirst(trunk.count)),
                  number > 0, number < previous else { return stations }
            previous = number
        }
        return Array(stations.reversed())
    }

    var body: some View {
        LCDTimeline(every: 0.5) { context in
            GeometryReader { geo in
                let scale = geo.size.width / (Self.designWidth * 2 + 3)
                let language = context.language
                let phase = LCDPhase.of(journey: journey, state: state, now: context.date, nextStop: headlineStation)
                let blinkWhite = !context.reduceMotion && context.isLit(period: 0.5)

                HStack(spacing: 3) {
                    Group {
                        if phase == .dwelling {
                            dwellingCard(language: language)
                        } else {
                            inTransitView(language: language, phase: phase, blinkWhite: blinkWhite)
                        }
                    }
                    .frame(width: Self.designWidth, height: Self.designHeight)
                    Group {
                        if phase == .dwelling, journey.service.throughDestination == nil, journey.lcdNextChange(state) == nil,
                           let map = MRTNetworkMap(line: diagramStations(trunk: trunk), service: serviceStations,
                                                   language: language, title: trainEndsLabel(language: language),
                                                   plates: arrivalCodes(at:)) {
                            map
                        } else {
                            routePanel(language: language)
                        }
                    }
                    .frame(width: Self.designWidth, height: Self.designHeight)
                }
                .background(.black)
                .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio((Self.designWidth * 2 + 3) / Self.designHeight, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    // MARK: - In-Transit View (STARiS 2.0)

    private func inTransitView(language: TrainLCDLanguage, phase: LCDPhase,
                               blinkWhite: Bool) -> some View {
        VStack(spacing: 0) {
            orbTrack(language: language, blinkWhite: blinkWhite)
                .frame(height: Self.designHeight * 0.56)
            nextStation(language: language, phase: phase)
                .frame(maxHeight: .infinity)
        }
        .background(Self.panelBlack)
    }

    private func orbTrack(language: TrainLCDLanguage, blinkWhite: Bool) -> some View {
        let stops = orbStops
        let focusSlot = stops.firstIndex { $0.role == .focus } ?? 0
        let travelsRight = orientation == .right
        let pipeHeight: CGFloat = 18

        return GeometryReader { geo in
            let count = max(stops.count, 1)
            // The five markers occupy the inner 334 points. The pipe itself
            // continues to both edges, including on short services.
            let inset: CGFloat = 13
            let slotStep = (geo.size.width - 2 * inset) / CGFloat(count)
            let center: (Int) -> CGFloat = { index in
                inset + (CGFloat(index) + 0.5) * slotStep
            }
            // The red rail ends at the previous station. The connector
            // grows from there toward the blinking dot, then resets.
            let previous = focusSlot + (travelsRight ? -1 : 1)
            let hasPrevious = stops.indices.contains(previous) && stops[previous].role == .passed
            let split = hasPrevious ? center(previous) : (travelsRight ? 0 : geo.size.width)
            let pipeY = geo.size.height * 0.535

            let remainingPipe = LinearGradient(
                stops: [
                    .init(color: Color(hex: "#B8C6DD"), location: 0),
                    .init(color: Color(hex: "#D5DFF2"), location: 0.18),
                    .init(color: Color(hex: "#98A7C4"), location: 0.2),
                    .init(color: Color(hex: "#F3FCFF"), location: 0.26),
                    .init(color: Color(hex: "#DDF7FF"), location: 0.76),
                    .init(color: Color(hex: "#94A6C3"), location: 0.8),
                    .init(color: Color(hex: "#D1DBEB"), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            let passedPipe = LinearGradient(
                stops: [
                    .init(color: Color(hex: "#B8C6DD"), location: 0),
                    .init(color: Color(hex: "#D5DFF2"), location: 0.18),
                    .init(color: Color(hex: "#901832"), location: 0.21),
                    .init(color: Self.nextRed, location: 0.79),
                    .init(color: Color(hex: "#94A6C3"), location: 0.82),
                    .init(color: Color(hex: "#D1DBEB"), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )

            ZStack {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(travelsRight ? passedPipe : remainingPipe)
                        .frame(width: split, height: pipeHeight)
                    Rectangle()
                        .fill(travelsRight ? remainingPipe : passedPipe)
                        .frame(width: geo.size.width - split, height: pipeHeight)
                }
                .position(x: geo.size.width / 2, y: pipeY)
                .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 2)

                if hasPrevious {
                    slidingConnector(width: slotStep, height: pipeHeight, travelsRight: travelsRight)
                        .position(x: (split + center(focusSlot)) / 2, y: pipeY)
                }

                ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                    let cx = center(index)
                    orbCircle(stop: stop, blinkWhite: blinkWhite)
                        .position(x: cx, y: pipeY)
                    orbLabel(stop: stop, language: language, colWidth: slotStep)
                        .position(x: cx, y: pipeY + (stop.role == .focus ? 33 : 28))
                }
            }
        }
    }

    private static let passedDiameter: CGFloat = 31
    private static let focusDiameter: CGFloat = 42

    private func slidingConnector(width: CGFloat, height: CGFloat, travelsRight: Bool) -> some View {
        LCDTimeline(animationInterval: 1.0 / 30) { context in
            let fillDuration = 2.0
            let holdDuration = 1.0
            let elapsed = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: fillDuration + holdDuration)
            let progress = context.reduceMotion ? 1 : min(1, elapsed / fillDuration)
            // Time the visible gap only. Travel behind either dot would lengthen the hold.
            let start = Self.passedDiameter / 2
            let thickness = height * 0.38
            let tip = thickness * 0.8
            let end = width - Self.focusDiameter / 2 + tip
            let length = start + max(0, end - start) * progress
            let mid = height / 2
            let top = mid - thickness / 2
            let bottom = mid + thickness / 2
            Path { path in
                path.move(to: CGPoint(x: 0, y: top))
                path.addLine(to: CGPoint(x: length - tip, y: top))
                path.addLine(to: CGPoint(x: length, y: mid))
                path.addLine(to: CGPoint(x: length - tip, y: bottom))
                path.addLine(to: CGPoint(x: 0, y: bottom))
                path.closeSubpath()
            }
            .fill(LinearGradient(stops: [
                .init(color: Color(hex: "#A33D5B"), location: 0),
                .init(color: Color(hex: "#F5B5C6"), location: 0.24),
                .init(color: Color(hex: "#EC6A8C"), location: 0.42),
                .init(color: Self.nextRed, location: 0.70),
                .init(color: Color(hex: "#971D42"), location: 1)
            ], startPoint: UnitPoint(x: 0.5, y: top / height),
               endPoint: UnitPoint(x: 0.5, y: bottom / height)))
            .scaleEffect(x: travelsRight ? 1 : -1, y: 1)
            .frame(width: width, height: height)
        }
    }

    private func orbCircle(stop: OrbStop, blinkWhite: Bool) -> some View {
        let isFocus = stop.role == .focus
        let diameter = isFocus ? Self.focusDiameter : Self.passedDiameter

        let fill: Color = switch stop.role {
        case .passed: Self.nextRed
        case .focus: blinkWhite ? .white : Self.nextRed
        case .upcoming: Self.upcomingGreen
        }
        return Circle()
            .fill(fill)
            .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(stop.role == .upcoming ? 0.58 : 0.39), .clear],
                                                  startPoint: .top, endPoint: .bottom)))
            .overlay(Circle().strokeBorder(Color(hex: "#BCD6FA"), lineWidth: isFocus ? 1.3 : 0.9))
            .frame(width: diameter, height: diameter)
            .shadow(color: fill.opacity(isFocus ? 0.4 : 0.16), radius: isFocus ? 3 : 1)
            .background {
                Circle()
                    .fill(fill.opacity(0.38))
                    .mask(LinearGradient(stops: [.init(color: .white, location: 0),
                                                 .init(color: .clear, location: 0.46)],
                                         startPoint: .top, endPoint: .bottom))
                    .offset(y: diameter)
            }
    }

    private func orbLabel(stop: OrbStop, language: TrainLCDLanguage, colWidth: CGFloat) -> some View {
        let isFocus = stop.role == .focus
        let label = language.name(stop.station).uppercased()
        let latin = label.contains { $0.isASCII && $0.isLetter }

        let rows = label.lcdRows(after: isFocus ? 12 : 15)
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                LCDMapLabel(text: rows[i],
                            font: latin ? LCDFont.latin(size: isFocus ? 11 : 6, weight: .medium)
                                  : LCDFont.gothic(size: isFocus ? 11 : 6.5, weight: .regular),
                            color: isFocus ? .white : .white.opacity(0.82))
                    .frame(width: max(0, colWidth - 6), height: rows.count == 1 ? 11 : 9.5)
            }
        }
        // Single lines sit on the reflection. Keep the extra clearance
        // for wrapped names so the top line stays below the circle.
        .offset(y: rows.count == 1 ? (isFocus ? -3 : -2) : 0)
        .shadow(color: .black.opacity(0.85), radius: 1, x: 0, y: 1)
    }

    // Both screens describe the train's service, including stops outside the rider's trip.
    private var serviceStations: [Station] {
        let stations = Dictionary(journey.line.stations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let served = journey.service.timetable.compactMap { stations[$0.stationId] }
        return served.isEmpty ? journey.journeyStations : served
    }

    private var orbStops: [OrbStop] {
        let stations = serviceStations
        guard let headline = headlineStation, let focus = stations.firstIndex(where: { $0.id == headline.id }) else { return [] }
        // Toward Yishun at Orchard the display shows Somerset behind the
        // train and Newton, Novena and Toa Payoh ahead. Mirror only after slicing.
        let start = max(0, min(focus - 1, stations.count - 5))
        let stops = (start..<min(start + 5, stations.count)).map { index in
            OrbStop(id: String(index), station: stations[index],
                    role: index < focus ? .passed : index == focus ? .focus : .upcoming)
        }
        return orientation == .left ? stops.reversed() : stops
    }

    private func nextStation(language: TrainLCDLanguage, phase: LCDPhase) -> some View {
        let station = headlineStation
        let hasPlate = station?.stationCode.isEmpty == false
        return VStack(spacing: language.isLatin ? -4.5 : 0) {
            Text(verbatim: phaseLabel(phase, language: language))
                .font(language.isLatin ? LCDFont.latin(size: 11.5, weight: .medium) : LCDFont.gothic(size: 11, weight: .bold))
                .foregroundStyle(.white)
                // The prompt is centered above the name, clear of the code tile.
                .padding(.leading, hasPlate ? 40 : 0)
            if let station {
                HStack(spacing: 8) {
                    if hasPlate { stationPlate(station, height: 13.5) }
                    Text(verbatim: language.name(station).uppercased())
                        .font(language.isLatin ? LCDFont.latin(size: 20.5, weight: .medium) : LCDFont.gothic(size: 19, weight: .bold))
                        .tracking(language.isLatin ? 0.15 : 0)
                        // Orchard uses wide capitals with a shorter cap height than the badge.
                        .scaleEffect(x: 1, y: language.isLatin ? 0.89 : 1)
                        .foregroundStyle(Self.headlineCoral)
                        .lineLimit(1).minimumScaleFactor(0.25)
                }
                // On the Orchard panel the code and name sit just right of
                // center. Reserve the offset inside the margins for long names.
                .padding(.leading, hasPlate ? 22 : 0)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, language.isLatin ? 30 : 27)
    }

    private func routePanel(language: TrainLCDLanguage) -> some View {
        let stops = serviceStations
        let change = journey.lcdNextChange(state)
        let trunk = self.trunk
        let all = diagramStations(trunk: trunk)
        let served = Set(stops.map(\.id))
        // On a short working the unused part of the line stays visible in grey.
        let capacity = trunk == "EW" ? 33 : 28
        let path = all.count <= capacity && served.isSubset(of: Set(all.map(\.id))) ? all : stops
        let headlineID = headlineStation?.id
        let index = path.firstIndex(where: { $0.id == headlineID }) ?? 0
        let start = max(0, min(index - 12, path.count - capacity))
        let window = Array(path.dropFirst(start).prefix(capacity))
        // A skipped call dims its badge, but the train still runs along
        // the track between the first and last served stations.
        let firstServed = window.firstIndex { served.contains($0.id) } ?? window.endIndex
        let lastServed = window.lastIndex { served.contains($0.id) } ?? -1
        let bottom = window.count < 6 ? 0 : min(capacity == 33 ? 10 : 7, window.count / 3)
        let side = min(3, window.count / 6)
        let top = window.count - bottom - side
        let codes = window.map { station in
            var plates = arrivalCodes(at: station)
            if let trunk, let i = plates.firstIndex(where: { $0.code.hasPrefix(trunk) }), i != 0 {
                plates.insert(plates.remove(at: i), at: 0)
            }
            return plates
        }
        let color = codes.first?.first?.color ?? lineColor
        let destination = change ?? journey.destinationStation
        let hasPlate = destination?.stationCode.isEmpty == false &&
            (change != nil || journey.service.throughDestination == nil)
        return ZStack(alignment: .leading) {
            Canvas { ctx, size in
                let w = size.width
                // The last horizontal badge sits a full bend radius inside
                // the side track. Keep that gutter when the top row is dense.
                let bend = w - 17
                let tangent = bend - 27
                let pitch = min(38, (tangent - 14) / CGFloat(max(1, top - 1)))
                let endX = bottom == 0 ? (w + pitch * CGFloat(top - 1)) / 2 : tangent
                let upper: CGFloat = 59
                let lower: CGFloat = 141
                // Leave room for stacked interchange codes on either bend.
                // Three badges reach 23 points into the gap between tracks.
                let sideEnd = lower - (side > 0 && codes[top + side].count == 3 ? 33 : 31)
                let sideStart = upper + (side > 0 && codes[top - 1].count == 3 ? 33 : 25)
                let sideStep = min(14, (sideEnd - sideStart) / CGFloat(max(1, side - 1)))
                func point(_ i: Int) -> CGPoint {
                    if i < top { return CGPoint(x: endX - pitch * CGFloat(top - 1 - i), y: upper) }
                    if i < top + side {
                        return CGPoint(x: bend, y: sideEnd - CGFloat(top + side - 1 - i) * sideStep)
                    }
                    return CGPoint(x: endX - pitch * CGFloat(i - top - side), y: lower)
                }
                // Stroke each continuous run once. Separate antialiased caps
                // leave dark seams at the stations, especially on the bend.
                var activeTrack = Path()
                var activeColor = color
                var inactiveTrack = Path()
                for i in window.indices.dropFirst() {
                    let center = point(i)
                    let active = firstServed < i && i <= lastServed
                    func extend(_ track: inout Path) {
                        if i == 1 || i == firstServed + 1 || i == lastServed + 1 {
                            track.move(to: point(i - 1))
                        }
                        if i == top {
                            track.addQuadCurve(to: CGPoint(x: bend, y: upper + 20), control: CGPoint(x: bend, y: upper))
                        }
                        if i == top + side && side > 0 {
                            track.addQuadCurve(to: center, control: CGPoint(x: bend, y: lower))
                        } else {
                            track.addLine(to: center)
                        }
                    }
                    if active {
                        if !journey.transferStationIds.isEmpty {
                            let incoming = LCDBandSegments.color(window[i], on: journey, fallback: color)
                            if incoming != activeColor {
                                ctx.stroke(activeTrack, with: .color(activeColor), lineWidth: 4.5)
                                activeTrack = Path()
                                activeTrack.move(to: point(i - 1))
                                activeColor = incoming
                            }
                        }
                        extend(&activeTrack)
                    } else { extend(&inactiveTrack) }
                }
                ctx.stroke(inactiveTrack, with: .color(color.opacity(0.18)), lineWidth: 4.5)
                ctx.stroke(activeTrack, with: .color(activeColor), lineWidth: 4.5)
                for (i, station) in window.enumerated() {
                    let center = point(i)
                    let onSide = i >= top && i < top + side
                    let above = i < top
                    ctx.drawLayer { layer in
                        layer.opacity = served.contains(station.id) ? 1 : 0.2
                        if !codes[i].isEmpty {
                            let stem = onSide
                                ? CGRect(x: center.x - 6, y: center.y - 0.7, width: 6, height: 1.4)
                                : CGRect(x: center.x - 0.7, y: center.y - (above ? 0 : 6), width: 1.4, height: 6)
                            layer.fill(Path(stem), with: .color(color))
                        }
                        if codes[i].count > 1 {
                            // Interchanges widen the track around the white center.
                            let rim = CGRect(x: center.x - 3.75, y: center.y - 3.75, width: 7.5, height: 7.5)
                            layer.fill(Path(ellipseIn: rim), with: .color(color))
                            layer.fill(Path(ellipseIn: rim.insetBy(dx: 1.4, dy: 1.4)), with: .color(.white))
                        }
                        let codeWidth = min(16, pitch - 1.5)
                        for (j, plate) in codes[i].enumerated() {
                            let x = onSide ? center.x - 5 - codeWidth * (CGFloat(j) + 0.5) : center.x
                            let y = onSide ? center.y : center.y + (above ? 1 : -1) * (8 + 7.5 * CGFloat(j))
                            let rect = CGRect(x: x - codeWidth / 2, y: y - 3.3, width: codeWidth, height: 6.6)
                            let shape = Path(roundedRect: rect, cornerRadius: 2)
                            layer.fill(shape, with: .color(plate.color))
                            layer.stroke(shape, with: .color(.white), lineWidth: 0.45)
                            let label = layer.resolve(Text(verbatim: plate.code).font(LCDFont.badge(size: 4.95, weight: .bold)).foregroundColor(.white))
                            let width = label.measure(in: CGSize(width: 400, height: 8)).width
                            layer.drawLayer { badge in
                                badge.translateBy(x: x, y: y)
                                badge.scaleBy(x: min(1, (codeWidth - 1) / max(1, width)), y: 1)
                                badge.draw(label, at: .zero, anchor: .center)
                            }
                        }
                        let label = layer.resolve(Text(verbatim: language.name(station))
                            .font(language.isLatin ? LCDFont.latin(size: 7.6, weight: .bold)
                                                   : LCDFont.gothic(size: 7.2, weight: .bold)).foregroundColor(.white))
                        let width = label.measure(in: CGSize(width: 2000, height: 12)).width
                        let dx = onSide ? -7 - CGFloat(codes[i].count) * codeWidth : 0
                        layer.translateBy(x: center.x + dx, y: center.y + (onSide ? 0 : above ? -6 : 6))
                        let limit: CGFloat
                        if onSide {
                            limit = max(1, center.x + dx - 214)
                        } else {
                            // The longest name, Marina South Pier, leaves a
                            // wider margin below the fold than the short labels
                            // near the outer corners. Keep the cap height fixed.
                            let tilt = Angle.degrees(42)
                            layer.rotate(by: -tilt)
                            let horizontal = above ? w - center.x : center.x
                            let vertical = above ? upper - 6 : size.height - lower - 6
                            let edgeInset: CGFloat = above ? 11 : 15
                            limit = min((horizontal - 6) / cos(tilt.radians),
                                        (vertical - edgeInset) / sin(tilt.radians))
                        }
                        layer.scaleBy(x: min(1, limit / max(width, 1)), y: 1)
                        layer.draw(label, at: .zero, anchor: above ? .leading : .trailing)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: change == nil ? trainEndsLabel(language: language) : changeLabel(language))
                    .font(language.isLatin ? LCDFont.latin(size: 10, weight: .bold) : LCDFont.gothic(size: 10, weight: .bold))
                    .foregroundStyle(Self.trainEndsYellow)
                    .scaleEffect(x: language.isLatin ? 0.9 : 1, y: 1, anchor: .leading)
                    .offset(y: language.isLatin ? 2.5 : 0)
                    .padding(.leading, hasPlate ? 30 : 0)
                HStack(spacing: 6) {
                    if hasPlate, let destination {
                        stationPlate(destination, height: 12.5, rounded: true)
                    }
                    Text(verbatim: change.map(language.name) ?? language.destinationName(journey))
                        .font(language.isLatin ? LCDFont.latin(size: 17, weight: .bold) : LCDFont.gothic(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.22)
                        .scaleEffect(x: language.isLatin ? 0.95 : 1, y: 1, anchor: .leading)
                }
            }
            .padding(.leading, 52)
            .frame(width: 210, alignment: .leading)
            .offset(y: -1)
        }
        .background(Self.panelBlack)
    }

    // MARK: - Dwelling Arrival Card (Matching NS20 Novena Silver-Mist Screen)

    private func dwellingCard(language: TrainLCDLanguage) -> some View {
        let station = headlineStation
        let raw = station.map { language.name($0) } ?? ""
        let display = raw.uppercased()

        let latin = display.contains { $0.isASCII && $0.isLetter }
        return VStack(spacing: 10) {
            if let station, !station.stationCode.isEmpty {
                HStack(spacing: 0) {
                    ForEach(arrivalCodes(at: station), id: \.code) { plate in
                        codePlate(plate.code, height: 33, aspect: 2.35,
                                  color: plate.code.hasPrefix("EW") ? Color(hex: "#56B947") : plate.color)
                    }
                }
            }
            Text(verbatim: display)
                .font(latin ? LCDFont.latin(size: 29.5, weight: .light) : LCDFont.gothic(size: 29))
                .tracking(latin ? 2.1 : 0)
                .foregroundStyle(Color(hex: "#272933"))
                .lineLimit(1)
                .minimumScaleFactor(0.22)
                .padding(.horizontal, 16)
        }
        .offset(y: -22.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RadialGradient(colors: [Color(hex: "#FAFAFC"), Color(hex: "#E9EDF7"), Color(hex: "#D2DFEF")],
                           center: .center, startRadius: 12, endRadius: 210)
                .overlay {
                    RadialGradient(colors: [Color(hex: "#EED7EC").opacity(0.45), .clear],
                                   center: UnitPoint(x: 0.69, y: 0.79), startRadius: 0, endRadius: 80)
                }
        )
    }

    struct ArrivalCode {
        let code: String
        let color: Color
    }

    private func arrivalCodes(at station: Station) -> [ArrivalCode] {
        // A custom route can carry both interchange codes in a single field.
        var plates = station.stationCode.split(separator: "/").map { part in
            let code = part.trimmingCharacters(in: .whitespaces)
            return ArrivalCode(code: code, color: plateColor(code, station: station))
        }
        if !journey.line.isCustom, !station.stationCode.contains("/") {
            let ids = Set(StaticTrainData.stationLinks().sameStation(as: station.id))
            for line in transfers(at: station) {
                guard let other = line.stations.first(where: { ids.contains($0.id) }) else { continue }
                plates.append(ArrivalCode(code: other.stationCode, color: line.color))
            }
        }
        var seen = Set<String>()
        return Array(plates.filter { !$0.code.isEmpty && seen.insert($0.code).inserted }.prefix(3))
    }

    private func plateColor(_ code: String, station: Station) -> Color {
        switch code.prefix(while: \.isLetter) {
        case "BP", "SE", "SW", "PE", "PW": return Color(hex: "#778278")
        case "NS": return Color(hex: "#D72738")
        case "EW", "CG": return Color(hex: "#009B48")
        case "CC", "CE": return Color(hex: "#F5A623")
        case "NE": return Color(hex: "#9D28A8")
        case "DT": return Color(hex: "#0768B5")
        case "TE": return Color(hex: "#966745")
        default: return stationColor(station)
        }
    }

    private func stationPlate(_ station: Station, height: CGFloat, rounded: Bool = false) -> some View {
        let plates = arrivalCodes(at: station)
        let primary = trunk.flatMap { prefix in plates.first { $0.code.hasPrefix(prefix) } }
        let code = primary?.code ?? plates.first?.code ?? ""
        let shape = RoundedRectangle(cornerRadius: rounded ? 3.5 : 0)
        return codePlate(code, height: height, aspect: rounded ? 1.95 : 2.55, color: plateColor(code, station: station))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white, lineWidth: rounded ? 0.85 : 0))
    }

    private func codePlate(_ code: String, height: CGFloat, aspect: CGFloat = 2.3, color: Color) -> some View {
        LCDMapLabel(text: code, font: LCDFont.badge(size: height * 0.76, weight: .bold), color: .white)
            .padding(.horizontal, height * 0.12)
            .frame(width: height * aspect, height: height)
            .background(color)
    }

    // MARK: - Data

    private enum OrbRole { case passed, focus, upcoming }

    private struct OrbStop: Identifiable {
        let id: String
        let station: Station
        let role: OrbRole
    }

    private func transfers(at station: Station) -> [TrainLine] {
        guard !journey.line.isCustom else { return [] }
        let ridden = Set(journey.line.id.split(separator: "+").map(String.init))
        return Array(
            StaticTrainData.trainLines(atStationId: station.id)
                .filter { !ridden.contains($0.id) }
                .prefix(3)
        )
    }

    private func phaseLabel(_ phase: LCDPhase, language: TrainLCDLanguage) -> String {
        switch language {
        case .en:
            switch phase {
            case .next: return "NEXT STATION"
            case .approaching: return "ARRIVING AT"
            case .dwelling: return "NOW AT"
            }
        case .zh:
            switch phase {
            case .next: return "下一站"
            case .approaching: return "即将到达"
            case .dwelling: return "本站"
            }
        case .ko:
            switch phase {
            case .next: return "다음역"
            case .approaching: return "곧 도착"
            case .dwelling: return "이번역"
            }
        case .ja:
            switch phase {
            case .next: return "次は"
            case .approaching: return "まもなく"
            case .dwelling: return "ただいま"
            }
        }
    }

    private func changeLabel(_ language: TrainLCDLanguage) -> String {
        switch language {
        case .en: return "Change at"
        case .ja: return "お乗り換え"
        case .zh: return "换乘站"
        case .ko: return "환승역"
        }
    }

    private func trainEndsLabel(language: TrainLCDLanguage) -> String {
        switch language {
        case .en: return "Train ends at"
        case .zh: return "终点站"
        case .ko: return "종착역"
        case .ja: return "終点"
        }
    }

    private var headlineStation: Station? {
        let stations = journey.journeyStations
        guard !stations.isEmpty else { return nil }
        let index = state.currentStationIndex ?? state.segmentTo
        return journey.scheduledCall(from: index) ?? stations[max(0, min(index, stations.count - 1))]
    }

    private func stationColor(_ station: Station) -> Color {
        StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }
}
