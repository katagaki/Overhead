import SwiftUI
import Backbone

// Series 1000 with a single passenger display. Both languages share the lower panel.
struct GinzaSafetyNotice: View {
    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: "急停車にご注意！")
                .font(LCDFont.gothic(size: 19, weight: .bold))
                .foregroundStyle(Color(hex: "#C51719"))
                .frame(height: 38)
                .offset(x: 5.5, y: 0.5)
            // The notice has a fixed two-line Japanese break and one English line.
            VStack(alignment: .leading, spacing: 0) {
                let font = LCDFont.gothic(size: 14, weight: .medium)
                LCDMapLabel(text: "電車は事故防止のため急停車することがありますので、",
                            font: font, anchor: .leading)
                    .frame(height: 17)
                // The shorter line has tighter spacing on the single monitor.
                LCDMapLabel(text: "吊革や手すりにおつかまりください。", font: font, anchor: .leading)
                    .frame(width: 214, height: 17)
                LCDMapLabel(text: "Sudden stops are sometimes necessary. Please hold on.",
                            font: LCDFont.latin(size: 12.7), color: Color(hex: "#273978"), anchor: .leading)
                    .frame(height: 19)
            }
            .padding(.leading, 14)
            .padding(.trailing, 2)
            .padding(.top, 15)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [.white, Color(hex: "#E9ECF2"), .white], startPoint: .top, endPoint: .bottom))
    }
}

/// Single-screen elevations at Ginza, Mitsukoshimae and Tameike-sanno.
/// Other stations show only the car and access information in the line data.
struct GinzaPlatformDiagram: View {
    private let guide: PlatformGuide
    private let reversed: Bool
    private let track: String?
    private let lines: [TrainLine]
    private let station: Station
    private let car: Int
    private let movingLeft: Bool
    private var hasElevation: Bool { station.id == "Station:TokyoMetro.Ginza.TameikeSanno" }

    init?(journey: Journey, state: TrainPositionState, orientation: TrainLCDOrientation, car: Int) {
        self.car = car
        movingLeft = orientation == .left
        let path = journey.journeyStations
        guard path.indices.contains(state.segmentFrom), path.indices.contains(state.segmentTo),
              journey.line.id == "Railway:TokyoMetro.Ginza", !journey.line.isCustom,
              let line = StaticTrainData.line(withId: journey.line.id, on: journey.serviceDay.midday)
        else { return nil }
        let stop = path[state.segmentTo]
        guard let ascending = line.ascends(from: path[state.segmentFrom].id, to: stop.id) else { return nil }
        let departure = journey.journeyTimetable.first { $0.stationId == stop.id }?.departureTime
        let calendar = journey.serviceDay.scheduleCalendar
        guard let guide = line.platformGuide(atStationId: stop.id, ascending: ascending, cars: 6,
                                             departure: departure, calendar: calendar) else { return nil }
        self.guide = guide
        station = stop
        // Car 6 leads toward Asakusa.
        reversed = ascending == (orientation == .left)
        track = line.platform(atStationId: stop.id, ascending: ascending, departure: departure, calendar: calendar)
        lines = journey.lcdTransfers(at: stop)
    }

    var body: some View {
        VStack(spacing: 0) {
            if isGinzaStation {
                ginzaStation
            } else if station.id == "Station:TokyoMetro.Ginza.Mitsukoshimae", guide.gates.count == 3 {
                mitsukoshimae
            } else if hasElevation {
                tameikeSanno
            } else {
                platformAccess
            }
            HStack {
                if let track, Int(track) != nil {
                    Text(verbatim: "この電車は、" + station.name + "駅" + track + "番線に到着します。")
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
                Spacer()
                Text(verbatim: String(guide.checked.prefix(7)).replacingOccurrences(of: "-", with: " 年 ") + " 月現在")
            }
            .font(LCDFont.gothic(size: 6.5))
            .padding(.horizontal, 6)
            .frame(height: 11)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#F5F6FA"))
    }

    private var isGinzaStation: Bool {
        station.id == "Station:TokyoMetro.Ginza.Ginza" && guide.gates.count == 2
    }

    private var pointer: Color { Color(hex: isGinzaStation ? "#BD271B" : "#E20E16") }

    private var travelArrow: some View {
        // G09 has level cuts at the tips of the wings and a square shaft.
        let arrow = Path { path in
            path.move(to: CGPoint(x: -1.5, y: 6))
            path.addLine(to: CGPoint(x: 5.5, y: -1))
            path.addLine(to: CGPoint(x: 9, y: -1))
            path.addLine(to: CGPoint(x: 3.25, y: 4.75))
            path.addLine(to: CGPoint(x: 15, y: 4.75))
            path.addLine(to: CGPoint(x: 15, y: 7.25))
            path.addLine(to: CGPoint(x: 3.25, y: 7.25))
            path.addLine(to: CGPoint(x: 9, y: 13))
            path.addLine(to: CGPoint(x: 5.5, y: 13))
            path.closeSubpath()
        }
        // Separate the lower wing from the black platform line at Ginza.
        return arrow.stroke(.white, lineWidth: 1.5)
            .overlay(arrow.fill(.black))
            .frame(width: 15, height: 12)
            .scaleEffect(x: movingLeft ? 1 : -1)
    }

    // Leave room beside the G12 lift. Keep the tip at the original car baseline.
    private var carPointer: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(verbatim: "現在地").font(LCDFont.gothic(size: 10, weight: .bold))
                Text(verbatim: "You are here").font(LCDFont.latin(size: 5.35))
                    .scaleEffect(x: 1, y: 1.18)
            }
            .foregroundStyle(.white)
            .offset(y: 0.25)
            .frame(width: 34, height: 18)
            .background(pointer)
            Path { p in
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: 4, y: 6.5))
                p.addLine(to: CGPoint(x: 8, y: 0))
            }.fill(pointer).frame(width: 8, height: 6.5)
        }
        .padding(.top, 0.5)
    }

    private func cars(height: CGFloat = 15, highlight: Bool = false) -> some View {
        HStack(spacing: 1) {
            ForEach(1...6, id: \.self) { i in
                let number = reversed ? 7 - i : i
                Text(verbatim: String(number))
                    .foregroundStyle(highlight && number == car ? .white : .black)
                    .font(LCDFont.latin(size: hasElevation ? 10.5 : 13, weight: .bold))
                    .frame(width: 49, height: height)
                    .background(highlight && number == car ? pointer : Color.white)
                    .overlay(Rectangle().strokeBorder(.black, lineWidth: hasElevation ? 0.45 : 0.7))
            }
        }
    }

    // MLIT barrier-free vehicle guide, example 4-1-33. The car number
    // follows the simulated train header. Mirror the track, never its text.
    private var ginzaStation: some View {
        let ramps = Set(guide.access.filter { $0.facility == .escalator }.map { Int($0.position) + 1 })
        return ZStack(alignment: .topLeading) {
            Color.white
            Color(hex: "#DDDDDD").frame(height: 42)
            ForEach(guide.gates.indices, id: \.self) { index in
                let center: CGFloat = index == 0 ? 108 : 282
                gateLabel(guide.gates[index], exitWidth: index == 0 ? 100 : 42, compact: true)
                    .frame(width: index == 0 ? 192 : 130)
                    .position(x: reversed ? 360 - center : center, y: 32.5)
            }
            Canvas { ctx, _ in
                if reversed {
                    ctx.translateBy(x: 360, y: 0)
                    ctx.scaleBy(x: -1, y: 1)
                }
                // Track level and the two descending passages at the
                // Marunouchi / Hibiya end of the platform.
                var route = Path()
                route.move(to: CGPoint(x: 0, y: 105))
                route.addLine(to: CGPoint(x: 20, y: 105))
                // The lower escalator bridges the two levels. A diagonal
                // track line here would show through beside its upper bend.
                route.move(to: CGPoint(x: 35, y: 91))
                route.addLine(to: CGPoint(x: 360, y: 91))
                ctx.stroke(route, with: .color(.black), lineWidth: 1)
                ctx.fill(Path(CGRect(x: 67.5, y: 91, width: 225, height: 3.5)), with: .color(Color(hex: "#F7931D")))
                // Join the stair landings to the gate bars above the train.
                var landing = Path()
                landing.move(to: CGPoint(x: 70, y: 77))
                // The upper walkway continues over the stair at car 4
                // to the escalator above car 5 (MLIT example 4-1-33).
                let ramp = guide.access.first { $0.facility == .escalator }
                let rampTop = ramp.map { 67.5 + CGFloat($0.onboardCenter) * 37.5 - 7 } ?? 186
                landing.addLine(to: CGPoint(x: max(186, rampTop), y: 77))
                landing.move(to: CGPoint(x: 293, y: 77))
                landing.addLine(to: CGPoint(x: 303, y: 77))
                ctx.stroke(landing, with: .color(.black), lineWidth: 0.9)
                for offset: CGFloat in [0, 31] {
                    let y: CGFloat = offset == 0 ? 105 : 91
                    var passage = Path()
                    passage.move(to: CGPoint(x: 20 + offset, y: y - 2))
                    passage.addLine(to: CGPoint(x: 24 + offset, y: y - 2))
                    passage.addLine(to: CGPoint(x: 35 + offset, y: y - 16))
                    passage.addLine(to: CGPoint(x: 39 + offset, y: y - 16))
                    ctx.stroke(passage, with: .color(.black), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    ctx.stroke(passage, with: .color(Color(hex: "#DDDDDD")), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                // Clear the red pointer box on either side of the 3/4 boundary.
                for x: CGFloat in [car == 4 ? 177 : 183, 298] {
                    ctx.fill(Path(CGRect(x: x, y: 41, width: 0.6, height: 31)), with: .color(.black))
                    for n in -1...1 {
                        ctx.fill(Path(CGRect(x: x + CGFloat(n * 3), y: 72, width: 1.3, height: 5)), with: .color(.black))
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach(1...6, id: \.self) { slot in
                    let number = reversed ? 7 - slot : slot
                    let body = UnevenRoundedRectangle(
                        topLeadingRadius: slot == 1 ? 6 : 0,
                        topTrailingRadius: slot == 6 ? 6 : 0
                    )
                    // Keep the numeral clear of the stair or rail crossing this car.
                    let stair = guide.access.first { $0.facility == .stairs && Int($0.position) + 1 == number }
                    let shift: CGFloat = ramps.contains(number) ? -9 :
                        stair.map { point in
                            if number == 3 { return 0 }
                            let clearance: CGFloat = number == 4 ? 1 : 3
                            return point.onboardCenter < Double(number) - 0.5 ? clearance : -clearance
                        } ?? 0
                    Text(verbatim: String(number))
                        .font(LCDFont.latin(size: 10, weight: .bold))
                        .foregroundStyle(number == car ? .white : .black)
                        .offset(x: reversed ? -shift : shift)
                        .frame(width: 36.5, height: 12)
                        .background(number == car ? pointer : Color.white, in: body)
                        .overlay(body.strokeBorder(.black, lineWidth: 0.45))
                        // G09 shows a narrow gap between cars. Keep the pitch
                        // fixed so the pointer and access points stay aligned.
                        .frame(width: 37.5)
                }
            }
            .position(x: 180, y: 85)
            .zIndex(1)
            // The single-screen diagram shows the stair profile and handrail
            // across the cars. Keep the lift underneath at its door position.
            ForEach(guide.access.indices, id: \.self) { index in
                let item = guide.access[index]
                let x = 67.5 + CGFloat(item.onboardCenter) * 37.5
                let fraction = item.position.truncatingRemainder(dividingBy: 1)
                if item.facility == .stairs && abs(fraction - 0.5) >= 0.3 {
                    // The top tread on car 4 ends just short of the pointer.
                    // Reserve its half-width and a gap before mirroring the diagram.
                    let center = 67.5 + (CGFloat(Int(item.position)) + 0.5) * 37.5
                    let stairX = Int(item.position) == 3 ? max(x, center + 7 + 3) : x
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 14))
                        for i in 1...4 {
                            let x = CGFloat(i) * 3.5
                            let y = 14 - x
                            path.addLine(to: CGPoint(x: x - 3.5, y: y))
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        path.addLine(to: CGPoint(x: 0, y: 14))
                    }
                    .fill(.black)
                    .stroke(.black, lineWidth: 1.1)
                    .frame(width: 14, height: 14)
                    .scaleEffect(x: reversed == (fraction > 0.5) ? -1 : 1)
                    .position(x: reversed ? 360 - stairX : stairX, y: 84)
                    // Only the landing is visible behind car 3. The other
                    // two stair flights cross in front of the carriage sides.
                    .zIndex(Int(item.position) + 1 == 3 ? 0 : 2)
                } else if item.facility == .escalator {
                    Canvas { context, _ in
                        var ramp = Path()
                        ramp.move(to: CGPoint(x: 3, y: 16))
                        ramp.addLine(to: CGPoint(x: 7, y: 16))
                        ramp.addLine(to: CGPoint(x: 20, y: 3))
                        ramp.addLine(to: CGPoint(x: 25, y: 3))
                        context.stroke(ramp, with: .color(.black), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        context.stroke(ramp, with: .color(Color(hex: "#DDDDDD")), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    }
                    .frame(width: 28, height: 19)
                    .scaleEffect(x: reversed ? 1 : -1)
                    .position(x: reversed ? 360 - x : x, y: 81.5)
                    .zIndex(2)
                } else {
                    LCDPassengerPictogram(facility: item.facility)
                        .position(x: reversed ? 360 - x : x, y: 103)
                }
            }
            travelArrow
                .position(x: movingLeft ? 51 : 309, y: movingLeft == reversed ? 86 : 100)
            carPointer
                .position(x: 67.5 + (CGFloat(reversed ? 7 - car : car) - 0.5) * 37.5, y: ramps.contains(car) ? 60 : 65.5)
            // Stack the two interchange labels at the end of the track.
            // On the left, the longer English label faces the descending rail.
            let labelX: CGFloat = reversed ? 328 : 30.5
            connection("Marunouchi", station: "Ginza")
                .scaleEffect(0.85)
                .position(x: labelX, y: 72)
            connection("Hibiya", station: "Ginza")
                .scaleEffect(0.85).position(x: labelX, y: 116.75)
        }
        .frame(width: 360, height: 126)
    }

    // Series 1000 at G12, April 2012. Both panels use the same section
    // through the station, measured from the Mitsukoshi (car 1) end.
    private var mitsukoshimae: some View {
        let pitch: CGFloat = 36
        let start: CGFloat = 66
        let lift = guide.access.first { $0.facility == .elevator }
        // The lift crosses the sixth car at a different door on each track.
        let liftShift: CGFloat = (lift?.position ?? 0) < 5.3 ? 4 : -10
        let center = start + (CGFloat(car) - 0.5) * pitch + (car == 6 ? liftShift : 0)
        return ZStack(alignment: .topLeading) {
            Color.white
            Color(hex: "#DDDDDD").frame(height: 42)
            connection("Hanzomon", station: "Mitsukoshimae")
                .position(x: reversed ? 324 : 36, y: 11)
            if let line = lines.first(where: { $0.id == "Railway:JR-East.YokosukaSobu" }),
               let stop = line.stations.first(where: { $0.id.hasSuffix(".ShinNihombashi") }) {
                HStack(spacing: 2) {
                    StationNumberBadge(code: stop.stationCode, color: line.color, styleOverride: line.badgeStyleId)
                        .scaleEffect(17.0 / 28)
                        .frame(width: 17, height: 17)
                    VStack(spacing: 0) {
                        LCDMapLabel(text: stop.name, font: LCDFont.gothic(size: 10, weight: .bold)).frame(height: 11)
                        LCDMapLabel(text: stop.nameEn, font: LCDFont.latin(size: 7)).frame(height: 8)
                    }
                    .frame(width: 52)
                }
                .position(x: reversed ? 39 : 321, y: 11)
            }
            ForEach(guide.gates.indices, id: \.self) { i in
                let x: CGFloat = [60, 180, 300][i]
                gateLabel(guide.gates[i], exitWidth: i == 0 ? 62 : 29)
                    .frame(width: i == 1 ? 92 : 116)
                    .position(x: reversed ? 360 - x : x, y: 32)
            }
            HStack(spacing: 0) {
                ForEach(1...6, id: \.self) { slot in
                    let number = reversed ? 7 - slot : slot
                    let shift: CGFloat = number == 6 ? liftShift : number == 3 ? 6 : 0
                    Text(verbatim: String(number))
                        .font(LCDFont.latin(size: 10, weight: .bold))
                        .foregroundStyle(number == car ? .white : .black)
                        .offset(x: reversed ? -shift : shift)
                        .frame(width: pitch, height: 12)
                        .background(number == car ? pointer : .white)
                        .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.7))
                }
            }
            .position(x: reversed ? 186 : 174, y: 87)
            mitsukoshiAccess(start: start, pitch: pitch)
                .scaleEffect(x: reversed ? -1 : 1)
            if let lift {
                let x = start + CGFloat(lift.position) * pitch
                LCDPassengerPictogram(facility: .elevator)
                    .scaleEffect(0.65)
                    .position(x: reversed ? 360 - x : x, y: 87)
            }
            travelArrow.position(x: movingLeft ? 45 : 315, y: 87)
            carPointer.position(x: reversed ? 360 - center : center, y: car == 3 || car == 4 || car == 6 ? 56 : 67)
        }
        .frame(width: 360, height: 126)
    }

    private func mitsukoshiAccess(start: CGFloat, pitch: CGFloat) -> some View {
        Canvas { context, _ in
            let gates: [CGFloat] = [29, car == 4 ? 168 : 180, 330]
            let end = start + pitch * 6
            context.fill(Path(CGRect(x: start, y: 93, width: end - start, height: 3)),
                         with: .color(Color(hex: "#F7931D")))
            for gate in gates {
                var link = Path()
                link.move(to: CGPoint(x: gate, y: 41))
                link.addLine(to: CGPoint(x: gate, y: 70))
                context.stroke(link, with: .color(.black), lineWidth: 0.5)
                for tick in -1...1 {
                    context.fill(Path(CGRect(x: gate + CGFloat(tick) * 3 - 0.6, y: 66, width: 1.2, height: 5)),
                                 with: .color(.black))
                }
            }
            for point in guide.access {
                let x = start + CGFloat(point.position) * pitch
                if point.facility == .elevator {
                    let shaft = Path(CGRect(x: x - 5, y: 63, width: 10, height: 31))
                    context.fill(shaft, with: .color(.white))
                    context.stroke(shaft, with: .color(.black), lineWidth: 0.8)
                    continue
                }
                let gate = gates[point.position < 1 ? 0 : point.position > 5 ? 2 : 1]
                let bottom = point.position < 1 ? start - 4 : point.position > 5 ? end + 4 : x
                let top = bottom + (gate < bottom ? -14 : 14)
                var path = Path()
                path.move(to: CGPoint(x: gate + (gate < bottom ? -4 : 4), y: 71))
                path.addLine(to: CGPoint(x: top, y: 71))
                if point.facility == .stairs {
                    // The central flight is a solid silhouette. Keep the upper
                    // landing separate so closing the steps does not fill it.
                    var flight = Path()
                    flight.move(to: CGPoint(x: top, y: 71))
                    for step in 1...7 {
                        let x = top + (bottom - top) * CGFloat(step) / 7
                        let y = 71 + CGFloat(step) * 22 / 7
                        flight.addLine(to: CGPoint(x: x, y: y - 22.0 / 7))
                        flight.addLine(to: CGPoint(x: x, y: y))
                    }
                    flight.closeSubpath()
                    context.fill(flight, with: .color(.black))
                    context.stroke(flight, with: .color(.black), style: StrokeStyle(lineWidth: 1, lineJoin: .bevel))
                } else {
                    path.addLine(to: CGPoint(x: bottom, y: 94))
                }
                if point.position < 1 || point.position > 5 {
                    path.addLine(to: CGPoint(x: point.position < 1 ? start : end, y: 94))
                }
                context.stroke(path, with: .color(.black), lineWidth: 1)
                if point.facility == .stairsAndEscalator {
                    var rail = Path()
                    rail.addLines([CGPoint(x: top + (top < bottom ? -6 : 6), y: 69),
                                   CGPoint(x: top, y: 69), CGPoint(x: bottom, y: 92)])
                    context.stroke(rail, with: .color(.black), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    context.stroke(rail, with: .color(Color(hex: "#DDDDDD")), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    // The G06 single monitor aligns the gate ticks near the inner end
    // of the yellow crossing-gate sign. Measure from the car 1 end.
    private let crossingGateX: CGFloat = 165

    // Keep the G06 captions as narrow as the line names in the elevation.
    // Inset the lower connection to clear the exposed flight by car 1.
    private let connectionWidth: CGFloat = 37
    private let nambokuInset: CGFloat = 39
    private let connectionMargin: CGFloat = 3

    private var tameikeSanno: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(guide.gates.indices, id: \.self) { i in
                    let index = reversed ? guide.gates.count - 1 - i : i
                    // The crossing gate spans the concourse connector.
                    let crossing = guide.gates.count == 3 && index == 2
                    gateLabel(guide.gates[index], exitWidth: crossing ? 30 : 20)
                        .frame(width: crossing ? 128 : nil)
                }
            }
            .padding(reversed ? .leading : .trailing, 74)
            .padding(.horizontal, 3)
            .padding(.top, 22)
            .background(Color(hex: "#DDDDDD"))
            LCDMapLabel(text: "南北線ホーム経由  Thru Namboku Line Tracks", font: LCDFont.gothic(size: 7.5))
                .frame(width: 140, height: 11)
                .frame(width: 150)
                .background(Color(hex: "#C9E9F8"))
                .overlay(Rectangle().strokeBorder(Color(hex: "#7794A4"), lineWidth: 0.4))
                .frame(maxWidth: .infinity, alignment: reversed ? .trailing : .leading)
                .padding(.horizontal, 3)
                .padding(.top, 1)
                .offset(y: 2)
            ZStack {
                // End the train behind the lift shaft at the outer door of car 6.
                // Clipping keeps the other five cars aligned with their doors.
                let lift = guide.access.first { $0.facility == .elevator && $0.position >= 5.5 }
                let trim = lift.map { CGFloat(6 - $0.position) * 50 } ?? 0
                cars(height: 11)
                    .mask { Rectangle().padding(reversed ? .leading : .trailing, trim) }
                    .offset(y: -0.5)
                // The lift and escalator landings sit in front of the train.
                elevation
                    .scaleEffect(x: reversed ? -1 : 1)
                // Keep the gate ticks and lower concourse aligned in either direction.
                VStack(spacing: 1) {
                    Rectangle().frame(width: 0.45, height: 76)
                    HStack(spacing: 1) {
                        ForEach(0..<3, id: \.self) { _ in Rectangle().frame(width: 1, height: 4) }
                    }
                }
                .position(x: reversed ? 360 - crossingGateX : crossingGateX, y: 27.5)
                VStack(alignment: reversed ? .trailing : .leading, spacing: 0) {
                    connection("Chiyoda", station: "KokkaiGijidomae")
                        .padding(.top, 4)
                    Spacer(minLength: 0)
                    connection("Namboku", station: "TameikeSanno")
                        .padding(reversed ? .trailing : .leading, nambokuInset)
                }
                .frame(maxWidth: .infinity, alignment: reversed ? .trailing : .leading)
                .padding(.horizontal, connectionMargin)
                .padding(.bottom, 6)
            }
            .frame(height: 74)
        }
    }

    // Keep the marker at the measured door position.
    private var platformAccess: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(guide.gates.indices, id: \.self) { index in
                    let slot = reversed ? guide.gates.count - index - 1 : index
                    let gate = guide.gates[slot]
                    VStack(spacing: 1) {
                        LCDMapLabel(text: gate.ja, font: LCDFont.gothic(size: 10, weight: .bold))
                            .frame(height: 11)
                        LCDMapLabel(text: gate.en, font: LCDFont.latin(size: 8))
                            .frame(height: 9)
                        if let exits = gate.exits {
                            LCDMapLabel(text: "出口 Exit  " + exits, font: LCDFont.gothic(size: 8, weight: .bold))
                                .frame(height: 10)
                        }
                    }
                    .padding(.horizontal, 3)
                    .frame(maxWidth: .infinity)
                    .frame(height: 35)
                    .background(Color(hex: "#F4C637"))
                    .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.5))
                }
            }
            .padding(.horizontal, 7)
            .padding(.top, 6)
            ZStack(alignment: .topLeading) {
                ForEach(guide.gates.indices, id: \.self) { index in
                    if let position = guide.gates[index].position {
                        let start = (CGFloat(index) + 0.5) * 346 / CGFloat(guide.gates.count) + 7
                        let end = 30 + CGFloat(position) * 50
                        Path { path in
                            path.move(to: CGPoint(x: start, y: 0))
                            path.addLine(to: CGPoint(x: end, y: 8))
                        }
                        .stroke(.black, lineWidth: 0.8)
                        Rectangle().fill(Color(hex: "#F4C637"))
                            .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.7))
                            .frame(width: 6, height: 5)
                            .position(x: end, y: 8)
                    }
                }
            }
            .frame(width: 360, height: 11)
            .scaleEffect(x: reversed ? -1 : 1)
            // Mirror the car position, keeping the bilingual label upright.
            carPointer
                .offset(x: (CGFloat(reversed ? 7 - car : car) - 3.5) * 50)
            cars(highlight: true)
                .frame(width: 360)
                .overlay(alignment: movingLeft ? .leading : .trailing) {
                    travelArrow.padding(.horizontal, 8)
                }
            Color(hex: "#F7931D").frame(width: 338, height: 3)
            ZStack(alignment: .topLeading) {
                let positions = Set(guide.access.map(\.position)).sorted()
                ForEach(positions, id: \.self) { position in
                    let points = guide.access.filter { $0.position == position }
                    let slope = points.first { $0.lowerEnd != nil }
                    let facilities = points.flatMap { item in
                        item.facility == .stairsAndEscalator ? [.stairs, .escalator] : [item.facility]
                    }
                    // A lift beside paired stairs and escalator needs three icons.
                    // Centre the strip under its door if neighbouring doors are clear.
                    let strip = facilities.count == 3 && !positions.contains {
                        $0 != position && abs($0 - position) * 50 < 45
                    }
                    // Compare at the drawing's half-point precision. At Nihombashi,
                    // doors 2.85 and 3.15 have exactly one point between 14-point icons.
                    let stagger = positions.contains {
                        $0 < position && ((position - $0) * 100).rounded() < 30
                    }
                    let layout = strip ? AnyLayout(HStackLayout(spacing: 1)) : AnyLayout(VStackLayout(spacing: 1))
                    layout {
                        ForEach(facilities.indices, id: \.self) { index in
                            LCDPassengerPictogram(facility: facilities[index])
                                .scaleEffect(x: facilities[index] != .elevator && slope?.slopesDownToRight(reversed: reversed) == true ? -0.88 : 0.88, y: 0.88)
                                .background(.white)
                                .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.6))
                        }
                    }
                    .scaleEffect(strip ? 1 : min(1, (stagger ? 14 : 29) / CGFloat(max(1, facilities.count * 15 - 1))), anchor: .top)
                    .overlay(alignment: .top) {
                        if strip {
                            Rectangle().frame(width: 0.8, height: 6).offset(y: -6)
                        }
                    }
                    .offset(x: (strip ? 8 : 23) + CGFloat(reversed ? 6 - position : position) * 50,
                            y: strip ? 6 : stagger ? 17 : 2)
                }
            }
            .frame(width: 360, height: 31, alignment: .topLeading)
        }
    }

    private func gateLabel(_ gate: PlatformGuide.Gate, exitWidth: CGFloat = 23, compact: Bool = false) -> some View {
        // G06 and G09 align both scripts at the left edge of each sign.
        let aligned = compact || hasElevation
        let anchor: UnitPoint = aligned ? .leading : .center
        let nameSize: CGFloat = compact ? 9 : hasElevation ? 8.5 : 7
        return HStack(spacing: 2) {
            VStack(spacing: 0) {
                LCDMapLabel(text: gate.ja, font: LCDFont.gothic(size: nameSize, weight: .bold), anchor: anchor)
                    .frame(height: 9)
                LCDMapLabel(text: gate.en, font: LCDFont.latin(size: aligned ? 6.1 : 5), anchor: anchor)
                    .frame(height: 7)
            }
            if let exits = gate.exits {
                // A11〜A13 becomes A11〜13. Preserve a change of letter.
                let label = compact ? exits.replacingOccurrences(of: "([A-Z])([0-9]+)〜\\1(?=[0-9])",
                                                               with: "$1$2〜", options: .regularExpression) : exits
                if compact {
                    // On G09 the Japanese caption is wider than the English line.
                    // Narrow separators keep the three exit ranges legible.
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "出口").font(LCDFont.gothic(size: 7.5, weight: .bold))
                            .frame(height: 9)
                        Text(verbatim: "Exit").font(LCDFont.latin(size: 6, weight: .bold))
                            .frame(height: 7)
                    }
                    let ranges = label.replacingOccurrences(of: "〜", with: "~")
                        .replacingOccurrences(of: "・", with: "·")
                    LCDMapLabel(text: ranges, font: LCDFont.latin(size: 12.75, weight: .bold))
                        .frame(width: exitWidth)
                        .offset(y: 0.75)
                } else {
                    Text(verbatim: "出口\nExit")
                        .font(LCDFont.gothic(size: aligned ? 6.5 : 5, weight: aligned ? .bold : .regular))
                    let numberFont = aligned ? LCDFont.latin(size: 13, weight: .bold) : LCDFont.gothic(size: 9, weight: .bold)
                    LCDMapLabel(text: aligned ? label.replacingOccurrences(of: "〜", with: "~") : label, font: numberFont)
                        .frame(width: exitWidth)
                }
            }
        }
        .padding(.horizontal, 2)
        .frame(height: compact ? 17 : 18)
        .background(Color(hex: compact ? "#FFDC4F" : "#F4C637"))
        .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.5))
    }

    @ViewBuilder
    private func connection(_ name: String, station: String) -> some View {
        if let line = lines.first(where: { $0.id == "Railway:TokyoMetro." + name }),
           let stop = line.stations.first(where: { $0.id == "Station:TokyoMetro." + name + "." + station }) {
            HStack(spacing: 2) {
                // The single-screen diagram uses a finer ring and larger
                // digits than the station badge in the header.
                let side: CGFloat = hasElevation ? 17 : 20
                Circle()
                    .fill(.white)
                    .strokeBorder(line.color, lineWidth: side * 0.075)
                    .frame(width: side, height: side)
                    .overlay {
                        VStack(spacing: 0) {
                            Text(verbatim: String(stop.stationCode.prefix(1)))
                                .font(LCDFont.latin(size: side * 0.34, weight: .bold))
                                .frame(height: side * 0.31)
                            Text(verbatim: String(stop.stationCode.dropFirst()))
                                .font(LCDFont.latin(size: side * 0.42, weight: .bold))
                                .frame(height: side * 0.38)
                        }
                    }
                VStack(spacing: 0) {
                    LCDMapLabel(text: line.name, font: LCDFont.gothic(size: hasElevation ? 10 : 11, weight: .bold), anchor: .leading).frame(height: hasElevation ? 10 : 12)
                    LCDMapLabel(text: line.nameEn, font: LCDFont.latin(size: hasElevation ? 6.5 : 8), anchor: .leading).frame(height: hasElevation ? 7 : 9)
                }
                .frame(width: hasElevation ? connectionWidth : 42)
            }
        }
    }

    private var elevation: some View {
        Canvas { context, size in
            let margin = (size.width - 300) / 2
            func rule(_ from: CGFloat, _ to: CGFloat, _ y: CGFloat, _ color: Color, thickness: CGFloat = 3) {
                context.fill(Path(CGRect(x: from, y: y, width: to - from, height: thickness)), with: .color(color))
            }
            // The orange platform ends at the exposed stair and lift shaft.
            // Resolve both in car order before the elevation is mirrored.
            let stair = guide.access.first { $0.facility == .stairs && $0.position < 1 }
            let lift = guide.access.first { $0.facility == .elevator }
            let start = stair.map { margin + CGFloat($0.position) * 50 + 3 } ?? 10
            let end = lift.map { margin + CGFloat($0.position) * 50 } ?? size.width - 10
            // Follow the diagonal underside of the first flight.
            let rise: CGFloat = 3.5
            let run: CGFloat = 2.5
            let bottom = stair == nil ? start : start - 4 * run / rise
            var platform = Path()
            platform.addLines([CGPoint(x: start, y: 42), CGPoint(x: end, y: 42),
                               CGPoint(x: end, y: 46), CGPoint(x: bottom, y: 46)])
            context.fill(platform, with: .color(Color(hex: "#F7931D")))
            rule(start, end, 42, .black, thickness: 0.7)
            // The Namboku platform and the lift concourse are separate.
            // Continue under the full connection label, including its badge.
            let nambokuEnd = connectionMargin + nambokuInset + 17 + 2 + connectionWidth
            rule(6, nambokuEnd, 68, Color(hex: "#00AC9B"))
            rule(6, nambokuEnd, 69, .black, thickness: 0.85)
            let escalatorRun: CGFloat = 20
            let landingLength: CGFloat = 4
            let escalator = guide.access.first { $0.facility == .escalator }
            let landingX = escalator.map { margin + CGFloat($0.position) * 50 + escalatorRun + landingLength }
            let concourseStart = min(crossingGateX - 6, (landingX ?? crossingGateX) - 5)
            rule(concourseStart, end, 69, .black, thickness: 0.85)
            for item in guide.access {
                let x = margin + CGFloat(item.position) * 50
                if item.facility == .elevator {
                    let box = Path(CGRect(x: x - 5, y: 31, width: 10, height: 39))
                    context.fill(box, with: .color(.white))
                    context.stroke(box, with: .color(.black), lineWidth: 1)
                    // Draw the lift in monochrome even when the system
                    // would substitute an emoji for a vertical arrow.
                    var lift = Path()
                    lift.addRect(CGRect(x: x - 3.5, y: 60, width: 7, height: 8))
                    for sign: CGFloat in [-1, 1] {
                        let center = x + sign * 1.8
                        let tip = CGPoint(x: center, y: 56 + sign * 2.5)
                        lift.move(to: CGPoint(x: center, y: 56 - sign * 2.5))
                        lift.addLine(to: tip)
                        for side: CGFloat in [-1, 1] {
                            lift.move(to: tip)
                            lift.addLine(to: CGPoint(x: center + side * 1.4, y: tip.y - sign * 2))
                        }
                    }
                    for offset: CGFloat in [-2, 0, 2] {
                        let center = x + offset
                        context.fill(Path(ellipseIn: CGRect(x: center - 0.68, y: 61.4, width: 1.36, height: 1.36)),
                                     with: .color(.black))
                        rule(center - 0.65, center + 0.65, 63.3, .black, thickness: 3.5)
                    }
                    context.stroke(lift, with: .color(.black), lineWidth: 0.75)
                } else {
                    let sign: CGFloat = item.facility == .escalator ? 1 : -1
                    var path = Path()
                    if item.facility == .escalator || item.position >= 1 {
                        path.move(to: CGPoint(x: x - sign * 5, y: 40))
                        path.addLine(to: CGPoint(x: x, y: 40))
                    }
                    if item.facility == .escalator {
                        path.addLine(to: CGPoint(x: x + sign * escalatorRun, y: 68))
                    } else {
                        // The Akasaka end has a landing between two flights.
                        // Draw in car order before mirroring the whole elevation.
                        func flight(from start: CGPoint, count: Int, rise: CGFloat, run: CGFloat, exposed: Bool = false) {
                            let edge = start.x + 3
                            var steps = Path()
                            steps.move(to: CGPoint(x: edge, y: start.y))
                            for step in 1...count {
                                let y = start.y + CGFloat(step) * rise
                                let end = edge - CGFloat(step) * run
                                steps.addLine(to: exposed ? CGPoint(x: end, y: y - rise) : CGPoint(x: end + run, y: y))
                                steps.addLine(to: CGPoint(x: end, y: y))
                            }
                            steps.closeSubpath()
                            context.fill(steps, with: .color(.black))
                            context.stroke(steps, with: .color(.black), lineWidth: 1)
                        }
                        if item.position < 1 {
                            // The upper flight is an exposed sawtooth. Only
                            // the lower flight has a grey handrail.
                            flight(from: CGPoint(x: x, y: 42), count: 4, rise: rise, run: run, exposed: true)
                            rule(x - 17, x - 7, 55.5, .black, thickness: 1)
                            let landing = CGPoint(x: x - 18, y: 53)
                            path.move(to: CGPoint(x: x - 13, y: 53))
                            path.addLine(to: landing)
                            flight(from: landing, count: 5, rise: 3, run: 2)
                            path.addLine(to: CGPoint(x: x - 28, y: 68))
                        } else {
                            flight(from: CGPoint(x: x, y: 40), count: 8, rise: 3.5, run: 2.5)
                            path.addLine(to: CGPoint(x: x - 20, y: 68))
                        }
                    }
                    if let end = path.currentPoint {
                        path.addLine(to: CGPoint(x: end.x + sign * landingLength, y: end.y))
                    }
                    let outline = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                    let inset = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
                    context.stroke(path, with: .color(.black), style: outline)
                    context.stroke(path, with: .color(Color(hex: "#D3D5DA")), style: inset)
                }
            }
        }
    }
}
