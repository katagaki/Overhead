import SwiftUI
import Backbone

/// E233-2000 renewal, set 7. The headline and local strip change languages
/// separately. On Odakyu the blue station symbol sits above a green route bar.
struct RenewedJobanLCDView: View {
    @Environment(\.lcdItinerary) private var itinerary
    @Environment(\.lcdCar) private var lcdCar
    private var car: Int { lcdCar.number }
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private var left: Bool { orientation == .left }
    private var stop: Station? { journey.scheduledCall(from: state.currentStationIndex ?? state.segmentTo) }
    private var green: Color { Color(hex: "#00602C") }
    private var red: Color { Color(hex: "#98122A") }

    var body: some View {
        LCDTimeline(every: 0.5) { clock in
            GeometryReader { geo in
                let phase = LCDPhase.of(journey: journey, state: state, now: clock.date, nextStop: stop)
                let formation = phase == .next ? nil : LCDFormation(joban: journey, state: state,
                                                                    orientation: orientation, renewed: true)
                let page = clock.informationPage(overview: false, transfers: formation != nil)
                VStack(spacing: 0) {
                    header(clock, phase: phase)
                    if page == .transfers, let formation, let guide = formation.platform {
                        platform(guide, formation: formation, language: clock.language)
                    } else {
                        strip(clock)
                    }
                }
                .foregroundStyle(.black)
                .frame(width: 360, height: 202.5)
                .background(LinearGradient(colors: [.white, Color(hex: "#D9E2F5")],
                                           startPoint: .top, endPoint: .bottom))
                .scaleEffect(geo.size.width / 360, anchor: .topLeading)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .modifier(LCDScreenClip())
            .modifier(LCDBezel())
        }
    }

    private func accent(_ station: Station) -> Color {
        if station.id.hasPrefix("Station:Odakyu.") { return Color(hex: "#006DCE") }
        return StaticTrainData.line(containingStationId: station.id)?.trainLine.color ?? lineColor
    }

    private func header(_ clock: LCDTimelineContext, phase: LCDPhase) -> some View {
        let language = clock.language
        let type = journey.displayTrainType(at: state)
        let service = language.typeName(type, local: "各停")
        // Keep the gap between the two characters only. Trailing kerning
        // shifts the short Japanese service label left of the white panel.
        let spacedService = language == .ja && service.count == 2
            ? service.map(String.init).joined(separator: "　") : service
        let destination = displayName(journey.lcdNextChange(state)?.names ?? journey.destinationNames, language: language)
        let localTint = journey.line.id.contains("JR-East.JobanLocal") ? Color(hex: "#008C87") : lineColor
        let label = language.headline(phase) { $0 == .dwelling ? "ただいま" : $0 == .next ? "次は" : "まもなく" }
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                LCDMapLabel(text: spacedService, font: language.isLatin ? LCDFont.latin(size: 13, weight: .bold)
                            : LCDFont.gothic(size: language == .ja ? 14 : 13, weight: .heavy), color: type == .semiExpress ? green : localTint)
                    .frame(width: 76, height: language == .ja ? 16 : 15)
                    .background(.white, in: RoundedRectangle(cornerRadius: 1))
                    .offset(y: language == .ja ? 1.4 : 0)
                if language.isLatin || language == .zh {
                    LCDMapLabel(text: language.isLatin ? "for" : "开往", font: LCDFont.label(language, size: 8, weight: .bold),
                                color: .white, anchor: .leading).frame(height: 11)
                }
                let rows = language.isLatin ? destination.lcdRows(after: 10) : [destination]
                VStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { i in
                        LCDMapLabel(text: rows[i], font: language.isLatin
                                    ? LCDFont.latin(size: rows.count > 1 ? 13 : 16, weight: .bold)
                                    : LCDFont.gothic(size: language == .ja ? 17 : 16, weight: .medium), color: .white)
                    }
                }
                .frame(height: 28)
                .offset(y: language == .ja ? 4 : 0)
                if language == .ja || language == .ko {
                    LCDMapLabel(text: language == .ja ? "ゆき" : "행", font: LCDFont.gothic(size: language == .ja ? 9 : 8, weight: .bold),
                                color: .white, anchor: .trailing).frame(height: 11)
                        .offset(y: language == .ja ? 1.5 : 0)
                }
            }
            .frame(width: 76).padding(.leading, 10).padding(.trailing, 6)
            Rectangle().fill(stop.map(accent) ?? lineColor).frame(width: 15, height: 56)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    LCDMapLabel(text: label, font: LCDFont.label(language, size: 12, weight: .bold), color: .white, anchor: .leading)
                    Text(verbatim: LCDClock.formatter.string(from: clock.date))
                        .font(LCDFont.latin(size: 15)).foregroundStyle(.white)
                        .offset(y: 1.25)
                }
                .frame(height: 17).padding(.trailing, 51)
                if let stop {
                    let name = displayName(stop.names, language: language)
                    HStack(spacing: 4) {
                        badge(stop, size: 30).offset(y: 1)
                        LCDMapLabel(text: language == .ja && name.count == 2 ? name.map(String.init).joined(separator: "\u{2002}\u{2006}") : name,
                                    font: language.isLatin ? LCDFont.latin(size: 37, weight: .bold) : LCDFont.gothic(size: 41, weight: .semibold),
                                    color: .white)
                            .offset(y: language == .ja ? 1.5 : 0)
                    }
                    .padding(.trailing, language == .ja ? 46 : 40)
                    .frame(height: 43)
                }
            }
            .padding(.leading, 4)
            .overlay(alignment: .topTrailing) {
                VStack(spacing: -2) {
                    Text(verbatim: String(car))
                        .font(LCDFont.latin(size: 17, weight: .light)).italic()
                        .scaleEffect(x: 0.87, y: 1)
                    Text(verbatim: language.carLabel).font(LCDFont.label(language, size: 6))
                }
                .foregroundStyle(.white).frame(width: 32)
            }
        }
        .frame(height: 64)
        .background(Color(hex: "#111416"))
    }

    @ViewBuilder private func badge(_ station: Station, size: CGFloat) -> some View {
        if station.id.hasPrefix("Station:Odakyu."), station.stationCode.hasPrefix("OH") {
            let blue = accent(station)
            let outline = RoundedRectangle(cornerRadius: size * 0.48, style: .continuous)
            // Keep the white keyline visible over black without crowding the small route codes.
            let rim = size > 10 ? size * 0.018 : 0
            VStack(spacing: 0) {
                Text(verbatim: "OH").font(LCDFont.badge(size: size * 0.27, weight: size > 10 ? .heavy : .bold)).frame(height: size * 0.24)
                Text(verbatim: String(station.stationCode.suffix(2)))
                    .font(.custom(size > 10 ? "AvenirNext-Bold" : "AvenirNext-DemiBold", fixedSize: size * 0.48)).frame(height: size * 0.42)
            }
            .foregroundStyle(blue)
            .frame(width: size, height: size)
            .background(.white, in: outline)
            .overlay(outline.inset(by: rim).strokeBorder(blue, lineWidth: size * 0.085))
        } else if !station.stationCode.isEmpty {
            let line = StaticTrainData.line(containingStationId: station.id)?.trainLine ?? journey.line
            StationNumberBadge(code: station.stationCode, color: line.color, size: .regular,
                               stationName: station.name, styleOverride: line.badgeStyleId, lineId: line.id)
                .scaleEffect(size / 28).frame(width: size, height: size)
        }
    }

    // Preserve passed stops as small dots, including when the rider boarded
    // midway through a service.
    private var window: (stations: [Station], focus: Int) {
        let journey = itinerary?.journey ?? self.journey
        let state = itinerary?.state ?? self.state
        let route = journey.lcdLinearRoute(state, expand: !journey.line.isCustom)
        guard let stop, let focus = route.stations.indices.first(where: {
            $0 >= route.focus && route.stations[$0].id == stop.id
        }) else { return ([], 0) }
        let calls = Set(journey.serviceCallIDs)
        let past = route.stations.prefix(focus).filter { calls.contains($0.id) }
        let future = route.stations.dropFirst(focus).filter { calls.contains($0.id) }
        let count = min(past.count, max(state.currentStationIndex == nil ? 2 : 0, 8 - future.count))
        let stations = Array(past.suffix(count)) + Array(future.prefix(8 - count))
        return (left ? Array(stations.reversed()) : stations, left ? stations.count - count - 1 : count)
    }

    private func strip(_ clock: LCDTimelineContext) -> some View {
        let (stations, focus) = window
        let moving = state.currentStationIndex == nil
        let end = left ? stations.first : stations.last
        let terminal = journey.isServiceTerminus(stationId: end?.id)
        let pitch: CGFloat = 39.5
        let span = pitch * CGFloat(stations.count)
        let x = (360 - span) / 2 + pitch * (CGFloat(focus) + 0.5)
        let first = left ? focus == stations.count - 1 : focus == 0
        // At 720 px the red interior spans about 68 px at the flush
        // OH11 edge and 65 px at OH14, excluding the white outline.
        let markerWidth: CGFloat = moving ? 16 : (first ? 35 : 33.5)
        // At OH11 and OH14 the white dot stays on the station axis, just
        // ahead of the red shape's center. In motion the tip clears the gold dot.
        let setback: CGFloat = moving ? 19 : 1
        let marker = x + (left ? setback : -setback)
        let mixed = clock.language == .ja && LCDLanguageRotation.selected().contains(.en)
            && LCDLanguageRotation.secondHalf(at: clock.date, reduceMotion: clock.reduceMotion)
        let language = mixed ? TrainLCDLanguage.en : clock.language
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(stations.indices, id: \.self) { i in
                    let name = displayName(stations[i].names, language: language)
                    Group {
                        if language.isLatin {
                            // The slanted glyphs extend beyond their station column.
                            // Give the canvas drawing room without changing the pitch.
                            angled(name).padding(.trailing, -22)
                        } else {
                            VerticalStationName(name: name, fontSize: 16.5, weight: .semibold, charBox: 16.5, availableHeight: 59,
                                                color: .black, justifiedSingle: true, gothic: true, splitQualifier: true)
                                .offset(y: 1.5)
                        }
                    }
                    .frame(width: pitch, height: 59, alignment: .top)
                    // On the OH14 approach, the two passed names retain
                    // about two-thirds of the contrast of the upcoming stops.
                    .opacity((left ? i > focus : i < focus) ? 0.6 : 1)
                }
            }
            .padding(.top, 7).padding(.bottom, 3)
            Canvas { context, _ in
                guard stations.indices.contains(focus) else { return }
                // Set 7 leaves a longer run beyond the final dot, even when
                // the terminus is square. The passed end hugs its last cell.
                let head = span / 2 + 10
                let tail = first
                    ? abs(marker - 180) + markerWidth / 2
                    : span / 2 + 1
                let bounds = CGRect(x: 180 - (left ? head : tail), y: 0,
                                    width: head + tail, height: 21)
                let rail = terminal ? Path(bounds) : LCDPositionArrow(left: left, moving: false, depth: 5 / bounds.width).path(in: bounds)
                if itinerary != nil {
                    var layer = context
                    layer.clip(to: rail)
                    for run in LCDBandSegments.of(stations, on: journey, fallback: green, columnWidth: pitch,
                                                  origin: (360 - span) / 2, travelsForward: !left) {
                        layer.fill(Path(CGRect(x: run.start, y: 0, width: (run.end ?? 360) - run.start, height: 21)),
                                   with: .color(run.color))
                    }
                } else {
                    context.fill(rail, with: .color(green))
                }
                let passed = CGRect(x: left ? marker : bounds.minX, y: 0,
                                    width: left ? bounds.maxX - marker : marker - bounds.minX, height: 21)
                if !first {
                    context.fill(Path(passed), with: .color(Color(hex: "#606679")))
                }
                for i in stations.indices {
                    if !moving && i == focus { continue }
                    let past = left ? i > focus : i < focus
                    let radius: CGFloat = past ? 3.6 : (i == focus && moving ? 9.15 : 8.5)
                    let center = (360 - span) / 2 + pitch * (CGFloat(i) + 0.5)
                    let dot = Path(ellipseIn: CGRect(x: center - radius, y: 10.5 - radius, width: radius * 2, height: radius * 2))
                    context.fill(dot, with: .color(i == focus && moving ? Color(hex: "#EBC429") : .white.opacity(past ? 0.65 : 1)))
                    if i == focus && moving { context.stroke(dot, with: .color(.white), lineWidth: 0.7) }
                }
                // Only the moving chevron projects above and below the route bar.
                let markerBounds = CGRect(x: marker - markerWidth / 2, y: 0, width: markerWidth, height: 21)
                let shape = LCDPositionArrow(left: left, moving: moving, depth: 5.5 / markerWidth)
                    .path(in: moving ? markerBounds.insetBy(dx: 0, dy: -0.75) : markerBounds)
                context.fill(shape, with: .color(!moving || clock.isLit(period: 0.5) ? red : Color(hex: "#691529")))
                context.stroke(shape, with: .color(.white), lineWidth: 1)
                if !moving {
                    context.fill(Path(ellipseIn: CGRect(x: x - 3.6, y: 6.9, width: 7.2, height: 7.2)), with: .color(.white))
                }
            }
            .frame(width: 360, height: 21)
            HStack(alignment: .top, spacing: 0) {
                ForEach(stations.indices, id: \.self) { i in
                    VStack(spacing: 0) {
                        badge(stations[i], size: 9.5)
                        if left ? i <= focus : i >= focus {
                            LCDConnectionStack(lines: journey.lcdTransfers(at: stations[i]), language: language,
                                               height: 32, fontSize: 5, joban: true, centerConnections: true)
                        }
                    }
                    .frame(width: pitch)
                }
            }
            .padding(.top, 1)
            Spacer(minLength: 0)
        }
        .frame(width: 360, height: 138.5, alignment: .top)
    }

    private func displayName(_ names: LocalizedText, language: TrainLCDLanguage) -> String {
        // Set 7 keeps “yuen” lowercase after the line break. A through
        // headsign from Chiyoda carries only the names, without an OH19 ID.
        if language == .en, names.ja == "向ヶ丘遊園" || names.ja == "向ケ丘遊園" {
            return "Mukogaoka-yuen"
        }
        return language.text(names)
    }

    private func angled(_ name: String) -> some View {
        let rows = name.lcdRows(after: 10)
        return Canvas { ctx, _ in
            // The first line starts just above the rail. Offset the second
            // along the slope so both lines can reach the same top edge.
            let single = rows.count == 1
            // Single lines start nearer the station center. A wrapped
            // pair starts farther left to fit the second line beside it.
            ctx.translateBy(x: single ? 15.5 : 3, y: 58)
            ctx.rotate(by: .degrees(-60))
            let labels = rows.map {
                ctx.resolve(Text(verbatim: $0).font(LCDFont.latin(size: 13, weight: .bold)).foregroundColor(.black))
            }
            let widths = labels.map { $0.measure(in: CGSize(width: 1024, height: 24)).width }
            let leading: CGFloat = 13
            let shift = leading / tan(CGFloat.pi / 3)
            // On the OH14 strip, the hyphen sits below the top of the
            // suffix. Long second lines also stop short of the rail.
            let length: CGFloat = single ? 61 : 60
            for (i, label) in labels.enumerated() {
                ctx.drawLayer { layer in
                    let start = CGFloat(i) * shift
                    // A short suffix hangs from the top (Seijogakuen-mae),
                    // but a short first line stays at the rail (Izumi-Tamagawa).
                    let end = i == 0 ? min(length, widths[i] * 0.95) : start + 61
                    // On OH14 the short trailing “mae” and “yuen” are
                    // narrower than the unconstrained lettering on line one.
                    let maxScale: CGFloat = i > 0 && rows[i].count <= 4 ? 0.81 : 0.95
                    layer.translateBy(x: end, y: CGFloat(i) * leading)
                    layer.scaleBy(x: min(maxScale, min(length, end - start) / max(1, widths[i])), y: 1)
                    layer.draw(label, at: .zero, anchor: .trailing)
                }
            }
        }
    }
}

private extension RenewedJobanLCDView {
    func platform(_ guide: PlatformGuide, formation: LCDFormation, language: TrainLCDLanguage) -> some View {
        let centers = guide.jobanCenters(width: 300, renewed: true)
        let center: CGFloat = 180
        let gates = formation.reversed ? Array(guide.gates.reversed()) : guide.gates
        return VStack(spacing: 0) {
            Group {
                if let anchors = guide.gateCenters {
                    JobanGateNames(guide: guide, anchors: anchors, reversed: formation.reversed,
                                   language: language, renewed: true)
                        .frame(width: 300)
                } else {
                    HStack(spacing: 4) {
                        ForEach(gates.indices, id: \.self) { i in
                            LCDMapLabel(text: language.isLatin ? gates[i].en : gates[i].ja,
                                        font: LCDFont.label(language, size: 7, weight: .bold))
                                .frame(height: 13).background(Color(hex: "#F8EE62"))
                        }
                    }
                    .frame(width: min(300, 104 * CGFloat(gates.count)), height: 13)
                }
            }
            .padding(.top, 15)
            GeometryReader { geo in
                Path { path in
                    for y: CGFloat in [2, 38.5] {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                }
                .stroke(Color(hex: "#E1D074"), style: StrokeStyle(lineWidth: 0.8, dash: [2.6, 2]))
                LCDDirectGates(centers: centers.gates, reversed: formation.reversed, language: language)
                    .frame(width: 300, height: 42)
                    .position(x: center, y: 21)
                ForEach(guide.access.indices, id: \.self) { i in
                    let point = guide.access[i]
                    let facility = point.facility
                    let arrow = point.lowerEnd == nil ? nil : point.escalatorDirection
                    VStack(spacing: 2) {
                        if facility == .stairsAndEscalator {
                            JRPlatformIcon(facility: .stairs, style: .renewedJoban)
                            JRPlatformIcon(facility: .escalator, arrow: arrow, style: .renewedJoban)
                        } else {
                            JRPlatformIcon(facility: facility, arrow: arrow, style: .renewedJoban)
                        }
                    }
                    .scaleEffect(x: point.slopesDownToRight(reversed: formation.reversed) ? -1 : 1, y: 1)
                    .position(x: center + (formation.reversed ? 150 - centers.access[i] : centers.access[i] - 150), y: 21)
                }
            }
            .frame(height: 42)
            .background(Color(hex: "#8290AC"))
            .overlay(Rectangle().strokeBorder(.black.opacity(0.5), lineWidth: 0.6))
            Rectangle().fill(Color(hex: "#373B48")).frame(height: 3)
            HStack(spacing: 1) {
                ForEach(1...10, id: \.self) { i in
                    let number = formation.reversed ? 11 - i : i
                    let outline = UnevenRoundedRectangle(topLeadingRadius: i == 1 ? 6 : 0.65, bottomLeadingRadius: i == 1 ? 6 : 0.65,
                                                         bottomTrailingRadius: i == 10 ? 6 : 0.65, topTrailingRadius: i == 10 ? 6 : 0.65)
                    Text(verbatim: String(number))
                        .font(LCDFont.latin(size: 12, weight: .medium).italic())
                        .scaleEffect(x: 1.1, y: 1)
                        .offset(y: -0.35)
                        .foregroundStyle(number == car ? .white : Color.black)
                        .frame(width: 29, height: 13.5)
                        .background(number == car ? Color(hex: "#B20724") : Color(hex: "#BECBE2"), in: outline)
                        .overlay(outline.strokeBorder(Color(hex: "#222739"), lineWidth: 0.55))
                        .overlay(outline.inset(by: 0.6).stroke(number == car ? Color.white : Color.clear, lineWidth: 0.5))
                }
            }
            .overlay(alignment: left ? .leading : .trailing) {
                direction.offset(x: left ? -10 : 10)
            }
            .padding(.top, 0.5)
            if let stop {
                let lines = journey.lcdTransfers(at: stop)
                if !lines.isEmpty {
                    let columns = min(lines.count, 4)
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(0..<columns, id: \.self) { column in
                            let group = lines.indices.filter { $0 % columns == column }.map { lines[$0] }
                            LCDConnectionStack(lines: group, language: language, height: 36, fontSize: 8, joban: true)
                                .frame(width: min(125, 332 / CGFloat(columns)))
                        }
                    }
                    .padding(.top, 3)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 138.5)
        .overlay(alignment: .bottomTrailing) {
            if let month = Int(guide.checked.dropFirst(5).prefix(2)), (1...12).contains(month) {
                let year = String(guide.checked.prefix(4))
                VStack(alignment: .trailing, spacing: 0) {
                    Text(verbatim: "\(year)年\(month)月現在").font(LCDFont.gothic(size: 5.5))
                    Text(verbatim: "As of \(Locale(identifier: "en_US").calendar.monthSymbols[month - 1]), \(year)")
                        .font(LCDFont.latin(size: 4.5))
                }
                .padding(.trailing, 7).padding(.bottom, 2)
            }
        }
    }

    var direction: some View {
        Path { path in
            path.addLines([CGPoint(x: 0, y: 5.5), CGPoint(x: 7, y: 0), CGPoint(x: 7, y: 11)])
            path.closeSubpath()
        }
        .fill(.black)
        .frame(width: 7, height: 11)
        .scaleEffect(x: left ? 1 : -1, y: 1)
    }
}
