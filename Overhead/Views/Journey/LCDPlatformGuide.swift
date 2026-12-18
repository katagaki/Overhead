import Backbone
import SwiftUI

/// Train order and screen orientation are independent. Car 1 leads on the
/// outer loop and southbound, even on a screen pointing to the right.
struct LCDFormation {
    /// Jōban and Keihin–Tōhoku share the E233 diagram.
    let keihin: Bool
    let left: Bool
    let reversed: Bool
    let platform: PlatformGuide?
    let stationID: String
    private(set) var arrivalSide: PlatformGuide.DoorSide?
    let count: Int
    // On the Keihin–Tōhoku E233 the cars span x=104…977 at 1080 wide.
    // Both outer margins accommodate the arrow, so reversing the display
    // never shifts the train relative to the gate and facility anchors.
    var centeredE233: Bool { keihin && stationID.hasPrefix("Station:JR-East.KeihinTohoku.") }
    // The stopped E235 diagram spans 760 of the 890 display units in
    // Hitachi Review Fig. 6. Keep access points in that same coordinate space.
    private(set) var stoppedLoopGuide = false
    private var loopInset: CGFloat { stoppedLoopGuide ? 26 : 17 }
    var leadingInset: CGFloat { centeredE233 ? 34.5 : keihin ? 22 + (left ? 11 : 0) : loopInset }
    var trailingInset: CGFloat { centeredE233 ? 34.5 : keihin ? 22 + (left ? 0 : 11) : loopInset }

    init?(joban journey: Journey, state: TrainPositionState, orientation: TrainLCDOrientation, renewed: Bool = false) {
        let path = journey.journeyStations
        let focus = state.currentStationIndex ?? state.segmentTo
        guard !journey.line.isCustom, path.indices.contains(focus),
              let station = journey.scheduledCall(from: focus) else { return nil }
        let odakyu = renewed && station.id.hasPrefix("Station:Odakyu.Odawara.")
        if odakyu && (!journey.hasSchedule || !journey.service.isOdakyuChiyodaCommuter) { return nil }
        let chiyoda = station.id.hasPrefix("Station:TokyoMetro.Chiyoda.")
        // The Ayase – Kita-ayase shuttle can be three cars. A ten-car
        // diagram is safe only when the service extends beyond the branch.
        if chiyoda && !journey.service.timetable.contains(where: {
            $0.stationId != "Station:TokyoMetro.Chiyoda.KitaAyase" &&
            $0.stationId != "Station:TokyoMetro.Chiyoda.Ayase" &&
            $0.stationId != "Station:JR-East.JobanLocal.Ayase"
        }) { return nil }
        let id = chiyoda ? "Railway:TokyoMetro.Chiyoda"
            : odakyu ? "Railway:Odakyu.Odawara" : "Railway:JR-East.JobanLocal"
        guard journey.line.id.split(separator: "+").contains(Substring(id)),
              let index = path[focus...].firstIndex(where: { $0.id == station.id }),
              let line = StaticTrainData.line(withId: id, on: journey.serviceDay.midday)
        else { return nil }

        // Through runs can have a Chiyoda neighbour at Ayase. Only use
        // adjacent stations belonging to this line to resolve travel order.
        func neighbor(_ id: String) -> String {
            if chiyoda && id == "Station:JR-East.JobanLocal.Ayase" { return "Station:TokyoMetro.Chiyoda.Ayase" }
            if odakyu && id == "Station:TokyoMetro.Chiyoda.YoyogiUehara" { return "Station:Odakyu.Odawara.YoyogiUehara" }
            if chiyoda && id == "Station:Odakyu.Odawara.YoyogiUehara" { return "Station:TokyoMetro.Chiyoda.YoyogiUehara" }
            return id
        }
        let inbound = index > 0 ? line.ascends(from: neighbor(path[index - 1].id), to: station.id) : nil
        let outbound = index + 1 < path.count ? line.ascends(from: station.id, to: neighbor(path[index + 1].id)) : nil
        guard let ascending = inbound ?? outbound,
              let guide = line.platformGuide(atStationId: station.id, ascending: ascending, cars: 10,
                                             departure: journey.upcomingTimetable(from: state).first?.departureTime,
                                             calendar: journey.serviceDay.scheduleCalendar,
                                             service: odakyu ? journey.service : nil) else { return nil }
        keihin = true
        count = 10
        stationID = station.id
        left = orientation == .left
        // Odakyu car 1 leads toward Odawara, opposite the JR numbering order.
        reversed = odakyu ? left != ascending : left == ascending
        platform = guide
    }

    init?(journey: Journey, state: TrainPositionState, orientation: TrainLCDOrientation) {
        guard !journey.line.isCustom else { return nil }
        switch journey.line.id {
        case "Railway:JR-East.KeihinTohoku": keihin = true
        case "Railway:JR-East.Yamanote": keihin = false
        default: return nil
        }

        let path = journey.journeyStations
        // GPS follows every physical station. The guide belongs to the next call.
        let focus = state.currentStationIndex ?? state.segmentTo
        guard path.count > 1, path.indices.contains(focus),
              let station = journey.scheduledCall(from: focus),
              let index = path[focus...].firstIndex(where: { $0.id == station.id }) else { return nil }
        stationID = station.id
        let start = min(index, path.count - 2)
        guard let line = StaticTrainData.line(withId: journey.line.id, on: journey.serviceDay.midday),
              let ascending = line.ascends(from: path[start].id, to: path[start + 1].id)
        else { return nil }

        left = orientation == .left
        reversed = left == ascending
        let call = journey.upcomingTimetable(from: state).first
        stoppedLoopGuide = !keihin && state.currentStationIndex != nil && state.currentStationIndex == index
        if keihin, state.currentStationIndex == nil, let call, call.stationId == stationID {
            arrivalSide = line.doorSide(for: call, ascending: ascending, calendar: journey.serviceDay.scheduleCalendar, service: journey.service)
        }
        let departure = call?.departureTime
        count = keihin ? (journey.service.usesYokohamaFormation ? 8 : 10) : 11
        platform = line.platformGuide(atStationId: station.id, ascending: ascending, cars: count,
                                      departure: departure, calendar: journey.serviceDay.scheduleCalendar, service: journey.service)
    }
}

extension PlatformGuide {
    func yamanoteCenters(width: CGFloat) -> [CGFloat] {
        let splitLevel = !connectingAccess.isEmpty
        // Reserve the projecting rail on the high side in car-number order.
        // The whole layout mirrors later, including these clearances.
        let tiles: [(position: Double, leading: CGFloat, trailing: CGFloat)] = access.map { point in
            // The standalone cap reaches x = 11.4 + 9.2 / 2 on a 14-point tile.
            let extra: CGFloat = switch point.facility {
            case .escalator where !splitLevel: 2
            case .stairsAndEscalator, .escalator: 1.5
            default: 0
            }
            let left = point.lowerEnd == .lastCar
            // The E235 drawing spaces adjacent symbols half a car apart.
            // Use the tile edges for measured centers and keep the usual
            // padding when spreading physical access points into a diagram.
            let measured = point.onboardPosition != nil && point.onboardCenter < Double(cars)
            let half: CGFloat = measured ? (point.facility == .elevator ? 6.5 : 7) : 8
            return (position: measured ? point.onboardCenter : point.position,
                    leading: half + (left ? extra : 0), trailing: half + (left ? 0 : extra))
        }
        return centeredTiles(tiles, width: width)
    }

    // A 16-point pitch leaves a one-point gap between Keihin's 15-point
    // tiles and two points between Jōban's 14-point tiles.
    func jobanCenters(width: CGFloat, renewed: Bool = false, keihin: Bool = false) -> (access: [CGFloat], gates: [CGFloat]) {
        let positions = access.map {
            if keihin { return $0.keihinCenter(cars: cars) }
            return renewed && $0.onboardCenter < Double(cars) ? $0.onboardCenter : $0.position
        } + gates.compactMap(\.position)
        let order = positions.indices.sorted { positions[$0] < positions[$1] }
        let tiles = order.map { index in
            let half: CGFloat = index < access.count ? 8 : 12
            return (position: positions[index], leading: half, trailing: half)
        }
        // The Yokohama stair tiles extend into the platform margins.
        // Reserve space only at a measured end, keeping all anchors in
        // car coordinates until the entire diagram is mirrored.
        let leading: CGFloat = (positions.min() ?? 0) < 0 ? 25 : 0
        let trailing: CGFloat = (positions.max() ?? 0) >= Double(cars) ? 25 : 0
        let sorted = centeredTiles(tiles, width: width, leading: leading, trailing: trailing)
        var centers = sorted
        for (i, index) in order.enumerated() { centers[index] = sorted[i] }
        return (Array(centers.prefix(access.count)), Array(centers.dropFirst(access.count)))
    }

    // Use the same visible group for the tab and its caption. A shared
    // lift between exits belongs to neither tab.
    func keihinGateRanges(centers: [CGFloat]) -> [ClosedRange<CGFloat>?] {
        gates.indices.map { gate in
            let group = access.indices.filter { access[$0].gateIndex == gate }
            guard let first = group.first, let last = group.last else { return nil }
            return centers[first]...centers[last]
        }
    }

    // Subtract each tile's reserved space, then pool out-of-order neighbors
    // at their mean so a tight group spreads equally in both directions.
    private func centeredTiles(_ tiles: [(position: Double, leading: CGFloat, trailing: CGFloat)],
                               width: CGFloat, leading: CGFloat = 0, trailing: CGFloat = 0) -> [CGFloat] {
        var offsets: [CGFloat] = []
        var reserved: CGFloat = 0
        for tile in tiles {
            offsets.append(reserved + tile.leading)
            reserved += tile.leading + tile.trailing
        }
        guard width >= reserved else {
            return spacedCenters(tiles.map { $0.position }, width: width, pitch: 24)
        }
        var groups: [(mean: CGFloat, count: Int)] = []
        for (i, point) in tiles.enumerated() {
            var mean = width * CGFloat(point.position) / CGFloat(cars) - offsets[i]
            var count = 1
            while let last = groups.last, last.mean > mean {
                groups.removeLast()
                mean = (last.mean * CGFloat(last.count) + mean * CGFloat(count)) / CGFloat(last.count + count)
                count += last.count
            }
            groups.append((mean, count))
        }
        var index = 0
        for group in groups {
            let shift = min(width + trailing - reserved, max(-leading, group.mean))
            for _ in 0..<group.count {
                offsets[index] += shift
                index += 1
            }
        }
        return offsets
    }

    func hankyuCenters(width: CGFloat) -> (access: [CGFloat], restrooms: [CGFloat], ramps: [CGFloat]) {
        let toilets = restroomPositions ?? []
        // Keep a close pair centered on its recorded car position. At Kameari
        // the lift and stairs share an anchor, so both must move equally.
        let positions = access.map(\.position) + toilets + (rampPositions ?? [])
        let order = positions.indices.sorted { positions[$0] < positions[$1] }
        let tiles = order.map { (position: positions[$0], leading: CGFloat(8), trailing: CGFloat(8)) }
        let sorted = centeredTiles(tiles, width: width)
        var centers = sorted
        for (i, index) in order.enumerated() { centers[index] = sorted[i] }
        let other = centers.dropFirst(access.count)
        return (Array(centers.prefix(access.count)), Array(other.prefix(toilets.count)), Array(other.dropFirst(toilets.count)))
    }

    /// The TX-3000 has separate stair and escalator drawings even at a shared exit.
    func txSymbols(width: CGFloat) -> [(facility: Facility, center: CGFloat, width: CGFloat)] {
        let icons = access.flatMap { point -> [(Double, Facility)] in
            let center = point.onboardCenter < Double(cars) ? point.onboardCenter : point.position
            guard point.facility == .stairsAndEscalator else { return [(center, point.facility)] }
            return [(center - 0.25, .stairs), (center + 0.25, .escalator)]
        }
        // A lift can share a position with one half of a stair/escalator pair.
        // Center the whole group before mirroring it for the opposite panel.
        let centers = centeredTiles(icons.map { (position: $0.0, leading: 11, trailing: 11) }, width: width)
        // The Kenkyu-gakuen stair recess spans about 63 pixels on a
        // 720-pixel panel. Reserve a point between neighboring symbols.
        let fullWidth: CGFloat = 31.5
        return centers.indices.map { i in
            let x = centers[i]
            let before = i == 0 ? x * 2 : x - centers[i - 1]
            let after = i == centers.count - 1 ? (width - x) * 2 : centers[i + 1] - x
            return (icons[i].1, x, max(0, min(fullWidth, min(before, after) - 1)))
        }
    }

    private func spacedCenters(_ positions: [Double], width: CGFloat, pitch: CGFloat) -> [CGFloat] {
        guard !positions.isEmpty else { return [] }
        let spacing = min(pitch, width / CGFloat(positions.count))
        var centers: [CGFloat] = []
        for position in positions {
            let x = width * CGFloat(position) / CGFloat(cars)
            centers.append(max(x, (centers.last ?? -spacing / 2) + spacing))
        }
        var limit = width - spacing / 2
        for i in centers.indices.reversed() {
            centers[i] = min(centers[i], limit)
            limit = centers[i] - spacing
        }
        return centers
    }
}

/// Keep each name near its access group. Adjacent groups can share a
/// car, so reserve room for the remaining names before placing each one.
struct JobanGateNames: View {
    let guide: PlatformGuide
    let anchors: [Double]
    let reversed: Bool
    let language: TrainLCDLanguage
    var renewed = false
    // Keihin–Tōhoku captions can extend under the track beyond the end cars.
    // Keep the anchors in car coordinates while fitting text to the wider row.
    var trackMargins: (leading: CGFloat, trailing: CGFloat)? = nil

    private var compactJapanese: Bool { trackMargins != nil && !language.isLatin }

    private func frames(width: CGFloat) -> [CGRect] {
        let gap: CGFloat = trackMargins == nil ? 4 : 6
        let leading = trackMargins?.leading ?? 0
        let trailing = trackMargins?.trailing ?? 0
        let carsWidth = width - leading - trailing
        var targets = anchors.map { (reversed ? trailing : leading) + carsWidth * CGFloat($0) / CGFloat(guide.cars) }
        if trackMargins != nil {
            let centers = guide.jobanCenters(width: carsWidth, keihin: true).access
            for (i, range) in guide.keihinGateRanges(centers: centers).enumerated() {
                guard let range else { continue }
                targets[i] = (reversed ? trailing : leading) + (range.lowerBound + range.upperBound) / 2
            }
        }
        let sizes: [CGFloat] = guide.gates.map { gate in
            if trackMargins != nil {
                if language.isLatin { return min(width, CGFloat(gate.en.count) * 4.5 + 2) }
                // Yokohama's paired exits use a half-width separator. At
                // 900 px the eleven-character south caption spans 156 px.
                let cells = gate.ja.reduce(CGFloat.zero) { $0 + ($1 == "・" ? 0.5 : 1) }
                return min(width, cells * 6)
            }
            let length = max(CGFloat(gate.ja.count) * 8, CGFloat(gate.en.count) * 4.5)
            return min(trackMargins == nil ? 104 : width, max(48, length + 8))
        }
        let available = max(0, width - CGFloat(sizes.count - 1) * gap)
        var scale = min(1, available / max(1, sizes.reduce(0, +)))
        if trackMargins != nil {
            // At Yurakucho two exits sit half a car apart. Keep the labels
            // on either side of the midpoint between their symbols.
            for i in targets.indices.dropFirst() {
                let boundary = (targets[i - 1] + targets[i]) / 2
                let before = boundary - (CGFloat(i) - 0.5) * gap
                let after = available - before
                let fit = min(before / sizes[..<i].reduce(0, +), after / sizes[i...].reduce(0, +))
                scale = min(scale, max(0.75, fit))
            }
        }
        var remaining = sizes.reduce(0, +) * scale + CGFloat(sizes.count - 1) * gap
        var lower: CGFloat = 0
        let frames = anchors.indices.map { i in
            let span = sizes[i] * scale
            let target = targets[i]
            let x = max(lower, min(width - remaining, target - span / 2))
            lower = x + span + gap
            remaining -= span + gap
            return CGRect(x: x, y: 0, width: span, height: renewed ? 13 : 9)
        }
        // At Yurakucho the final caption can start beyond its own stairs.
        // Keep each gap between its two gate markers. Fit the whole row at
        // one scale so the middle label does not get squeezed on its own.
        let misplaced = frames.indices.contains { i in
            targets[i] < frames[i].minX || targets[i] > frames[i].maxX
        }
        var fitted = frames
        if trackMargins != nil && misplaced {
            var starts = [CGFloat.zero]
            var ends = [CGFloat]()
            for (a, b) in zip(targets, targets.dropFirst()) {
                let clearance = min((b - a) / 2, gap + 5)
                ends.append(b - clearance - gap / 2)
                starts.append(a + clearance + gap / 2)
            }
            ends.append(width)
            // Any consecutive group has to fit between its outer limits.
            for i in sizes.indices {
                var total: CGFloat = 0
                for j in i..<sizes.count {
                    total += sizes[j]
                    let room = ends[j] - starts[i] - CGFloat(j - i) * gap
                    scale = min(scale, room / max(1, total))
                }
            }
            if scale > 0 {
                for i in starts.indices.dropFirst() {
                    starts[i] = max(starts[i], starts[i - 1] + sizes[i - 1] * scale + gap)
                }
                var limit = width
                for i in fitted.indices.reversed() {
                    let span = sizes[i] * scale
                    let right = min(limit, ends[i])
                    let x = max(starts[i], min(right - span, targets[i] - span / 2))
                    fitted[i].origin.x = x
                    fitted[i].size.width = span
                    limit = x - gap
                }
            }
        }
        return fitted.map { original in
            var frame = original
            if reversed { frame.origin.x = width - frame.maxX }
            return frame
        }
    }

    var body: some View {
        GeometryReader { geo in
            let boxes = frames(width: geo.size.width)
            ForEach(boxes.indices, id: \.self) { i in
                let gate = guide.gates[i]
                let ja = compactJapanese ? gate.ja.replacingOccurrences(of: "・", with: "･") : gate.ja
                LCDMapLabel(text: language.isLatin ? gate.en : ja,
                            font: LCDFont.label(language, size: compactJapanese ? 6.8 : renewed ? 7 : 8, weight: .bold))
                    .frame(width: boxes[i].width, height: boxes[i].height)
                    .background(renewed ? Color(hex: "#F8EE62") : Color.clear)
                    .position(x: boxes[i].midX, y: boxes[i].midY)
            }
        }
        .frame(height: renewed ? 13 : 9)
    }
}

/// A gate on the platform itself has no stairs or lift to mark its location.
struct LCDDirectGates: View {
    let centers: [CGFloat]
    let reversed: Bool
    let language: TrainLCDLanguage

    var body: some View {
        GeometryReader { geo in
            ForEach(centers.indices, id: \.self) { i in
                LCDMapLabel(text: language.isLatin ? "Gate" : "改札",
                            font: LCDFont.label(language, size: 8, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 22, height: 12)
                    .background(Color(hex: "#F8EE62"))
                    .overlay(Rectangle().strokeBorder(.black, lineWidth: 0.6))
                    .position(x: reversed ? geo.size.width - centers[i] : centers[i],
                              y: geo.size.height / 2)
            }
        }
    }
}

struct LCDPlatformGuide: View {
    let platform: PlatformGuide
    let formation: LCDFormation
    let language: TrainLCDLanguage

    private var splitLevel: Bool { !formation.keihin && !platform.connectingAccess.isEmpty }

    var body: some View {
        VStack(spacing: 1) {
            if !formation.keihin && !platform.gates.isEmpty {
                if platform.hasGateGroups {
                    GeometryReader { geo in
                        let frames = gateFrames(width: geo.size.width)
                        ForEach(platform.gates.indices, id: \.self) { i in
                            banner(platform.gates[i], width: frames[i].width, secondRow: frames[i].minY > 0)
                                .frame(width: frames[i].width)
                                .position(x: frames[i].midX, y: frames[i].midY)
                        }
                    }.frame(height: 13)
                        .zIndex(1)
                } else { gates }
            }
            GeometryReader { geo in
                let centers = formation.keihin ? platform.jobanCenters(width: geo.size.width, keihin: formation.centeredE233)
                    : (access: platform.yamanoteCenters(width: geo.size.width), gates: [CGFloat]())
                let links = formation.keihin ? [] : platform.connectingAccess
                // Allow the car pointer to extend into the platform below the banner.
                let bannerTop = geo.size.height - 18
                if formation.centeredE233 {
                    // The tabs under the platform span the access symbols
                    // for each exit. Shared lifts have no single gate.
                    Canvas { context, size in
                        for case let range? in platform.keihinGateRanges(centers: centers.access) {
                            let start = range.lowerBound - JRPlatformIcon.keihinTileSize / 2
                            let end = range.upperBound + JRPlatformIcon.keihinTileSize / 2
                            let x = formation.reversed ? size.width - end : start
                            let tab = Path(CGRect(x: x, y: size.height - 2.5, width: end - start, height: 2))
                            context.fill(tab, with: .color(Color(hex: "#BAC4D0")))
                            context.stroke(tab, with: .color(.black.opacity(0.7)), lineWidth: 0.5)
                        }
                    }
                    .offset(y: 2)
                }
                if formation.keihin {
                    LCDDirectGates(centers: centers.gates, reversed: formation.reversed, language: language)
                }
                if !formation.keihin {
                    Path { path in
                        for y: CGFloat in [3, geo.size.height - 3] {
                            path.move(to: CGPoint(x: -22, y: y))
                            path.addLine(to: CGPoint(x: geo.size.width + 22, y: y))
                        }
                    }
                    .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 0.7, dash: [3, 2]))
                }
                if let gate = platform.connectingGate, let first = links.first, let last = links.last {
                    let start = centers.access[first]
                    let end = centers.access[last]
                    let mid = (start + end) / 2
                    // Fig. 6 extends the lower sign nine points past each outer connector.
                    let span = min(geo.size.width, max(end - start + 18, CGFloat(gate.ja.count) * 8 + 4))
                    let x = max(span / 2, min(geo.size.width - span / 2, mid))
                    banner(gate, width: span)
                        .frame(width: span)
                        .position(x: formation.reversed ? geo.size.width - x : x, y: bannerTop + 6.5)
                }
                ForEach(platform.access.indices, id: \.self) { index in
                    let point = platform.access[index]
                    let facility = point.facility
                    let position = formation.reversed ? geo.size.width - centers.access[index] : centers.access[index]
                    if formation.keihin {
                        let arrow = point.lowerEnd == nil ? nil : point.escalatorDirection
                        let style: JRPlatformIcon.Style = formation.centeredE233 ? .keihin : .joban
                        VStack(spacing: 0) {
                            if facility == .stairsAndEscalator {
                                JRPlatformIcon(facility: .stairs, style: style)
                                JRPlatformIcon(facility: .escalator, arrow: arrow, style: style)
                            } else {
                                JRPlatformIcon(facility: facility, arrow: arrow, style: style)
                            }
                        }
                        .overlay {
                            if style == .keihin {
                                // The two facilities occupy separate cells of the same tile.
                                if facility == .stairsAndEscalator {
                                    Rectangle().fill(.black.opacity(0.5)).frame(height: 0.45)
                                }
                                RoundedRectangle(cornerRadius: 0.9).strokeBorder(.black.opacity(0.55), lineWidth: 0.45)
                            } else {
                                Rectangle().strokeBorder(.black.opacity(0.65), lineWidth: 0.5)
                            }
                        }
                        .scaleEffect(x: point.slopesDownToRight(reversed: formation.reversed) ? -1 : 1, y: 1)
                        .position(x: position, y: geo.size.height / 2)
                    } else {
                        let below = links.contains(index)
                        let icon = YamanoteFacility(point: point, raised: below, splitLevel: !links.isEmpty)
                        let centerY: CGFloat = facility == .stairs ? 30 : facility == .escalator ? 29 : facility == .elevator ? 25 : 27
                        // Fig. 6 aligns the feet of the split-level pictograms
                        // at 27 points. The freestanding escalator ends higher.
                        let y: CGFloat = if links.isEmpty { centerY }
                            else if facility == .elevator { 17 }
                            else { 27 - icon.height / 2 }
                        if below || (platform.hasGateGroups && point.gateIndex != nil) {
                            let edge: CGFloat = below ? bannerTop : (links.isEmpty ? 0 : -1)
                            Rectangle().fill(.white.opacity(splitLevel ? 0.8 : 0.55))
                                .overlay(Rectangle().fill(.black.opacity(splitLevel ? 0.85 : 0.55))
                                    .frame(width: splitLevel ? 0.8 : 0.6))
                                .frame(width: 2, height: abs(edge - y)).position(x: position, y: (edge + y) / 2)
                        }
                        icon
                            .scaleEffect(x: point.slopesDownToRight(reversed: formation.reversed) ? -1 : 1, y: 1)
                            .position(x: position, y: y)
                    }
                }
            }
            .padding(.leading, formation.leadingInset)
            .padding(.trailing, formation.trailingInset)
            .frame(height: formation.centeredE233 ? 33 : formation.keihin ? 30 : 53)
            .background {
                if formation.keihin {
                    Rectangle().fill(Color(hex: "#E0E6ED"))
                        .overlay(Rectangle().strokeBorder(.black.opacity(0.6), lineWidth: 0.7))
                        .padding(.horizontal, formation.centeredE233 ? 8 : 0)
                } else {
                    Color(hex: "#536B99")
                }
            }
            .overlay {
                // The Yamanote platform rim crosses over the gate connectors.
                if !formation.keihin {
                    Rectangle().strokeBorder(.black.opacity(0.6), lineWidth: 0.7)
                }
            }
            .padding(.bottom, formation.centeredE233 ? 1.5 : 0)
            if formation.keihin && !platform.gates.isEmpty {
                if let anchors = platform.gateCenters {
                    if formation.stationID.hasPrefix("Station:JR-East.KeihinTohoku.") {
                        let inset: CGFloat = language.isLatin ? 4 : 11
                        JobanGateNames(guide: platform, anchors: anchors, reversed: formation.reversed,
                                       language: language, trackMargins: (formation.leadingInset - inset, formation.trailingInset - inset))
                            .padding(.horizontal, inset)
                            .background {
                                if formation.stationID == "Station:JR-East.KeihinTohoku.Yokohama" {
                                    Color(hex: "#D1D9E2")
                                }
                            }
                    } else {
                        JobanGateNames(guide: platform, anchors: anchors, reversed: formation.reversed, language: language)
                            .padding(.leading, formation.leadingInset)
                            .padding(.trailing, formation.trailingInset)
                    }
                } else { gates }
            }
        }
    }

    // Initially bound each banner by the midpoints between adjacent groups. Reflect the
    // coordinates, never the lettering, when the car numbers run right to left.
    private func gateFrames(width: CGFloat) -> [CGRect] {
        let inset = formation.reversed ? formation.trailingInset : formation.leadingInset
        let xs = platform.yamanoteCenters(width: width - formation.leadingInset - formation.trailingInset)
        let groups = platform.gates.indices.map { i in
            platform.access.indices.filter { platform.access[$0].gateIndex == i }
                .map { inset + xs[$0] }
        }
        let preferred = platform.gates.map { gate in
            max(CGFloat(gate.ja.count) * 8, CGFloat(gate.en.count) * 2.4) + 4
        }
        var frames = groups.indices.map { i in
            let start = groups[i][0]
            let end = groups[i].last ?? start
            let lower = i == 0 ? 2 : ((groups[i - 1].last ?? start) + start) / 2 + 2
            let upper = i == groups.count - 1 ? width - 2 : (groups[i + 1][0] + end) / 2 - 2
            // The upper sign on the split-level diagram has wider shoulders
            // than the lower sign (59 units per side on the 890-unit panel).
            let margin: CGFloat = splitLevel ? 24 : 5
            let span = min(upper - lower, max(42, preferred[i], end - start + 2 * margin))
            let x = max(lower, min(upper - span, (start + end - span) / 2))
            return CGRect(x: x, y: 0, width: span, height: 13)
        }
        // Nearby stairs can leave a long caption squeezed on one side of a
        // midpoint (Yurakucho). Extend into unused space without moving the
        // access points, shrinking a neighbour or covering the four-point gap.
        for i in frames.indices where frames[i].width < preferred[i] {
            // A neighbouring sign can slide outward until its nearest
            // connector is five points from the edge. Keep compact captions
            // in their original slots when the full name cannot fit.
            var left = i == 0 ? 2 : frames[i - 1].maxX + 4
            var right = i == frames.count - 1 ? width - 2 : frames[i + 1].minX - 4
            if right - left < preferred[i], platform.gates[i].compact == nil {
                if i > 0, let last = groups[i - 1].last {
                    let limit = i > 1 ? frames[i - 2].maxX + 4 : 2
                    let shift = max(0, min(frames[i - 1].minX - limit, frames[i - 1].maxX - last - 5,
                                           preferred[i] - (right - left)))
                    frames[i - 1].origin.x -= shift
                    left -= shift
                }
                if i + 1 < frames.count, let first = groups[i + 1].first {
                    let limit = i + 2 < frames.count ? frames[i + 2].minX - 4 : width - 2
                    let shift = max(0, min(limit - frames[i + 1].maxX, first - frames[i + 1].minX - 5,
                                           preferred[i] - (right - left)))
                    frames[i + 1].origin.x += shift
                    right += shift
                }
            }
            let span = min(preferred[i], right - left)
            guard span > frames[i].width else { continue }
            let x = min(right - span, max(left, frames[i].midX - span / 2))
            frames[i] = CGRect(x: x, y: 0, width: span, height: 13)
        }
        // On both Shinjuku platforms the middle two gate groups sit on
        // the platform itself. Leave the outer connectors clear on each side.
        if formation.stationID == "Station:JR-East.Yamanote.Shinjuku",
           groups.count == 4, let east = groups[0].last, let south = groups[3].first,
           south - east > 164 {
            let middle = ((groups[1].last ?? east) + groups[2][0]) / 2
            let split = min(south - 60, max(east + 100, middle))
            frames[1] = CGRect(x: east + 5, y: 15, width: split - east - 7, height: 13)
            frames[2] = CGRect(x: split + 2, y: 15, width: south - split - 7, height: 13)
            frames[3] = CGRect(x: width - 140, y: 0, width: 140, height: 13)
        }
        guard formation.reversed else { return frames }
        return frames.map { frame in
            CGRect(x: width - frame.maxX, y: frame.minY, width: frame.width, height: frame.height)
        }
    }

    private var gates: some View {
        HStack(spacing: 8) {
            ForEach(platform.gates.indices, id: \.self) { i in
                banner(platform.gates[formation.reversed ? platform.gates.count - 1 - i : i])
            }
        }
        .padding(.horizontal, 4)
    }

    private func banner(_ gate: PlatformGuide.Gate, width: CGFloat = .infinity, secondRow: Bool = false) -> some View {
        let compact = !secondRow && width - 4 < max(CGFloat(gate.ja.count) * 6, CGFloat(gate.en.count) * 2) ? gate.compact : nil
        return VStack(spacing: 0) {
            LCDMapLabel(text: formation.keihin && language.isLatin ? gate.en : (compact?.ja ?? gate.ja),
                        font: LCDFont.label(language, size: formation.keihin ? 8 : 7.5, weight: .bold))
                .frame(height: formation.keihin ? 9 : 8)
            if !formation.keihin {
                LCDMapLabel(text: compact?.en ?? gate.en, font: LCDFont.latin(size: 5, weight: .bold))
                    .frame(height: 5)
            }
        }
        .padding(.horizontal, formation.keihin ? 0 : 2)
        .background(formation.keihin ? Color.clear : Color(hex: "#F5EE86"))
        .overlay {
            if splitLevel || secondRow {
                Rectangle().strokeBorder(.black.opacity(0.6), lineWidth: 0.4)
            }
        }
    }
}

/// JR platform drawings share the 14-point walking figures. The
/// escalator arrow is only present for a verified slope and direction.
struct JRPlatformIcon: View {
    // Yokohama's stacked tile spans 90 of the 608 display pixels.
    static let keihinTileSize: CGFloat = 15
    let facility: PlatformGuide.Facility
    var arrow: PlatformGuide.Access.EscalatorDirection? = nil
    enum Style { case joban, renewedJoban, keihin }
    let style: Style
    private var renewed: Bool { style == .renewedJoban }
    private var keihin: Bool { style == .keihin }

    var body: some View {
        Canvas { ctx, _ in
            func stroke(_ points: [CGPoint], _ width: CGFloat, _ color: Color = .black) {
                var path = Path()
                path.addLines(points)
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func head(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
                ctx.fill(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2)), with: .color(.black))
            }
            func walker(_ x: CGFloat, _ y: CGFloat, _ sign: CGFloat) {
                func p(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: x + sign*dx, y: y+dy) }
                if renewed {
                    // Kyodo: the upper figure lifts a knee, the lower one
                    // reaches back to the tread above its planted foot.
                    head(x, y, 0.68)
                    stroke([p(0, 1.55), p(0, 4.15)], 1.08)
                    stroke([p(-1.65, 3.3), p(0, 1.65), p(1.4, 3.1)], 0.64)
                    let knee: CGFloat = sign > 0 ? 1.35 : -1.45
                    stroke([p(0, 6.75), p(0, 4.15), p(knee, 4.65), p(knee, 5.65)], 0.78)
                    return
                }
                if keihin {
                    // The descending figure has one planted leg and a bent
                    // trailing knee. Its partner steps onto the higher tread.
                    head(x, y, 0.69)
                    stroke([p(0, 1.55), p(0, 3.85)], 1.05)
                    stroke([p(-1.48, 3.15), p(0, 1.65), p(1.48, 3.1)], 0.62)
                    let knee: CGFloat = sign < 0 ? -1.3 : 1.3
                    stroke([p(0, 6.55), p(0, 3.85), p(knee, 4.2), p(knee, 5.25)], 0.74)
                    return
                }
                head(x, y, 0.77)
                stroke([p(0, 1.65), p(-0.18, 3.65)], 1.25)
                stroke([p(-1.65, 3.6), p(-0.95, 2.2), p(0, 1.65), p(1, 2.95), p(1.7, 2.95)], 0.65)
                stroke([p(-1.25, 5.95), p(-0.18, 3.65), p(1.36, 4.1), p(1.36, 5.1)], 0.84)
            }
            switch facility {
            case .stairs, .stairsAndEscalator:
                var steps = [CGPoint(x: 1.2, y: 12.6)]
                let count = style == .joban ? 5 : 7
                let rise = 5.75 / CGFloat(count)
                for i in 1...count {
                    let x = 1.2 + 10.5 * CGFloat(i) / CGFloat(count)
                    let y = 12.6 - rise * CGFloat(i)
                    steps += [CGPoint(x: x, y: y + rise), CGPoint(x: x, y: y)]
                }
                steps.append(CGPoint(x: 12.8, y: 6.85))
                stroke(steps, keihin ? 0.76 : 0.9)
                walker(4.1, keihin ? 3.95 : 4.35, -1)
                walker(renewed ? 9.1 : 9.5, keihin ? 1.4 : 1.65, 1)
            case .escalator:
                let rider: CGFloat = style == .joban ? 5.15 : 6.1
                head(rider, 3.35, 0.8)
                stroke([CGPoint(x: rider, y: 5.05), CGPoint(x: rider, y: style == .joban ? 8.4 : 7.7)], 1.45)
                // The Kyodo pictogram has a longer landing at the foot of
                // the incline. Keep both caps inside the white tile.
                let rail = renewed
                    ? [CGPoint(x: 2.75, y: 10), CGPoint(x: 4.9, y: 10),
                       CGPoint(x: 9.95, y: 4.95), CGPoint(x: 11.25, y: 4.95)]
                    : [CGPoint(x: 2.6, y: 10.25), CGPoint(x: 4.25, y: 10.25),
                       CGPoint(x: 9.55, y: 4.7), CGPoint(x: 11.4, y: 4.7)]
                stroke(rail, 3.1)
                stroke(rail, 1.55, .white)
                if let arrow {
                    let weight: CGFloat = style == .joban ? 0.85 : 0.65
                    let bottom = CGPoint(x: style == .joban ? 8.45 : 9, y: style == .joban ? 12 : 11.5)
                    let top = CGPoint(x: style == .joban ? 12 : 11.4, y: style == .joban ? 8.45 : 9.05)
                    let tip = arrow == .down ? bottom : top
                    let delta: CGFloat = arrow == .down ? 2.25 : -2.25
                    stroke([bottom, top], weight)
                    stroke([CGPoint(x: tip.x, y: tip.y - delta), tip, CGPoint(x: tip.x + delta, y: tip.y)], weight)
                }
            case .elevator:
                if keihin {
                    // On the Yokohama panel the arrowheads span the cabin.
                    // Draw them in tile coordinates so the square cabin does
                    // not compress them or stretch the riders’ heads.
                    for x: CGFloat in [5, 9] {
                        let tip: CGFloat = x < 7 ? 4.55 : 1.05
                        stroke([CGPoint(x: x, y: 1.05), CGPoint(x: x, y: 4.55)], 0.78)
                        stroke([CGPoint(x: x - 1.65, y: 2.8), CGPoint(x: x, y: tip),
                                CGPoint(x: x + 1.65, y: 2.8)], 0.78)
                    }
                    ctx.stroke(Path(CGRect(x: 3.4, y: 5.85, width: 7.2, height: 6.8)),
                               with: .color(.black), lineWidth: 0.72)
                    for x: CGFloat in [5, 7, 9] {
                        head(x, 7.65, 0.59)
                        stroke([CGPoint(x: x, y: 9.15), CGPoint(x: x, y: 11.1)], 1.14)
                    }
                    return
                }
                // On set 7 the cabin is nearly square. Draw the riders at
                // native aspect ratio and leave space between the arrowheads.
                let cabin = renewed ? CGRect(x: 3.7, y: 5.8, width: 6.6, height: 6.5)
                                    : CGRect(x: 2.25, y: 6.15, width: 9.5, height: 6.2)
                ctx.stroke(Path(cabin), with: .color(.black), lineWidth: 0.78)
                let spacing: CGFloat = renewed ? 1.78 : 2.55
                for x in [7 - spacing, 7, 7 + spacing] {
                    head(x, renewed ? 7.55 : 7.75, 0.62)
                    stroke([CGPoint(x: x, y: renewed ? 9 : 9.4), CGPoint(x: x, y: 10.85)], renewed ? 1.16 : 1.35)
                }
                let arrowOffset: CGFloat = renewed ? 1.95 : 2.3
                for x in [7 - arrowOffset, 7 + arrowOffset] {
                    let tip: CGFloat = x < 7 ? 4.65 : 1.45
                    let span: CGFloat = renewed ? 1.45 : 1.4
                    stroke([CGPoint(x: x, y: 1.45), CGPoint(x: x, y: 4.65)], 0.8)
                    stroke([CGPoint(x: x-span, y: 3.05), CGPoint(x: x, y: tip), CGPoint(x: x+span, y: 3.05)], 0.8)
                }
            @unknown default: break
            }
        }
        .frame(width: 14, height: 14)
        .frame(width: keihin ? Self.keihinTileSize : nil, height: keihin ? Self.keihinTileSize : nil)
        .background(.white, in: RoundedRectangle(cornerRadius: style == .joban ? 0 : 0.9))
    }
}

private struct YamanoteFacility: View {
    let point: PlatformGuide.Access
    let raised: Bool
    let splitLevel: Bool

    var height: CGFloat {
        switch point.facility {
        case .stairs: raised ? 18 : 11
        case .elevator: 21
        case .stairsAndEscalator: 19
        case .escalator: raised ? 20 : splitLevel ? 12 : 14
        }
    }

    var body: some View {
        let facility = point.facility
        let ink = Color(hex: "#14223B")
        let lift = facility == .elevator
        let stairs = facility == .stairs || facility == .stairsAndEscalator
        // The split-level drawing shows the entire ascent above the platform.
        // Descending facilities disappear into the dark opening as at Tokyo.
        Canvas { context, _ in
            if raised && facility == .stairs {
                // Akihabara, Fig. 6. The treads overlap more vertically
                // than horizontally. Keep the bottom step on the same baseline.
                for step in 0..<3 {
                    let offset = CGFloat(step) * 3.5
                    context.fill(Path(CGRect(x: 3 + offset, y: 8, width: 3.5, height: height - 8 - 1.65 * CGFloat(step))),
                                 with: .color(ink.opacity(0.22)))
                }
                for step in 0..<5 {
                    let x = 0.25 + CGFloat(step) * 2.1
                    let y = 0.3 + CGFloat(4 - step) * 1.85
                    let tread = Path(CGRect(x: x, y: y, width: 5.1, height: 10))
                    context.fill(tread, with: .color(.white))
                    context.stroke(tread, with: .color(ink), lineWidth: 0.5)
                }
                return
            }
            if lift {
                // The shaft narrows below the crossbar, around the lift cabin.
                var shaft = Path()
                shaft.addLines([CGPoint(x: 0.25, y: 0.25), CGPoint(x: 11.75, y: 0.25),
                                CGPoint(x: 11.75, y: 8.5), CGPoint(x: 10.5, y: 20.75),
                                CGPoint(x: 1.5, y: 20.75), CGPoint(x: 0.25, y: 8.5)])
                shaft.closeSubpath()
                context.fill(shaft, with: .color(Color(hex: "#A1B3D7")))
                context.fill(Path(CGRect(x: 0.25, y: 0.25, width: 11.5, height: 8.25)),
                             with: .color(Color(hex: "#B6C4E2")))
                context.stroke(shaft, with: .color(ink), lineWidth: 0.5)

                // The arrowheads sit clear of both the divider and cabin.
                // Rounded joins avoid a miter projecting into the roof at 2×.
                context.fill(Path(CGRect(x: 0.25, y: 8, width: 11.5, height: 0.4)), with: .color(ink.opacity(0.72)))
                var arrows = Path()
                for x: CGFloat in [4.25, 7.75] {
                    let tip: CGFloat = x < 6 ? 12.1 : 9.55
                    arrows.move(to: CGPoint(x: x, y: 9.55))
                    arrows.addLine(to: CGPoint(x: x, y: 12.1))
                    arrows.move(to: CGPoint(x: x - 1.3, y: 10.85))
                    arrows.addLine(to: CGPoint(x: x, y: tip))
                    arrows.addLine(to: CGPoint(x: x + 1.3, y: 10.85))
                }
                context.stroke(arrows, with: .color(ink), style: StrokeStyle(lineWidth: 0.72, lineJoin: .round))
                let cabin = CGRect(x: 2.9, y: 13.4, width: 6.2, height: 6)
                context.stroke(Path(cabin), with: .color(ink), lineWidth: 0.65)
                for x: CGFloat in [4.2, 6, 7.8] {
                    context.fill(Path(ellipseIn: CGRect(x: x - 0.56, y: 14.15, width: 1.12, height: 1.12)), with: .color(ink))
                    let torso = CGRect(x: x - 0.62, y: 15.6, width: 1.24, height: 2.9)
                    context.fill(Path(roundedRect: torso, cornerRadius: 0.48), with: .color(ink))
                }
                return
            }
            if stairs && !(splitLevel && facility == .stairsAndEscalator) {
                // Keep the original standalone glyph for uncharted stairs.
                // Otherwise all tiles start low on the left before mirroring.
                if facility == .stairs && point.lowerEnd == nil {
                    context.translateBy(x: 14, y: 0)
                    context.scaleBy(x: -1, y: 1)
                }
                // Both tiles share the wide top landing. The combined icon
                // continues one tread farther down, behind the two rails.
                let count = facility == .stairs ? 5 : 6
                for step in 0..<count {
                    let inset = CGFloat(step) * 2
                    // Stop each tread inside the rear rail, above the rounded tip.
                    let bottom: CGFloat = facility == .stairs ? 10.5 : max(10.5, 7.5 + inset)
                    let bar = CGRect(x: 10.5 - inset, y: 0.5 + inset,
                                     width: step == 0 ? 3.25 : 1.75, height: bottom - 0.5 - inset)
                    context.fill(Path(bar), with: .color(.white))
                }
            }
            if facility == .escalator || facility == .stairsAndEscalator {
                // The rail ends project beyond the navy tile. Draw the nearer
                // rail last so its rim overlaps the farther rail on the slope.
                // Keep the wide diagonal bands, but round off the smaller
                // landings where the rails meet the stair treads.
                let lowerLanding: CGFloat = if stairs { splitLevel ? 6.7 : 13.75 }
                    else if raised { 9.25 }
                    else { splitLevel ? 7.3 : 9.4 }
                let railRise: CGFloat = 5.75
                // Fig. 6 distinguishes the recessed rail from the white
                // foreground rail even where their outlines overlap.
                let rearRail = Color(hex: "#D8D8D8")
                if raised && !stairs {
                    // Both ends of the freestanding escalator are visible at
                    // Akihabara. The shadow sits under the upper landing.
                    context.fill(Path(CGRect(x: 5, y: 7, width: 9, height: railRise + 1.75)),
                                 with: .color(ink.opacity(0.4)))
                    // Fig. 6 has a short horizontal landing on each side of
                    // the slope. The lower cap is wider to contain the arrow.
                    let foot = lowerLanding + railRise
                    for rear in [true, false] {
                        let y = foot - (rear ? 3.65 : 0)
                        let top = y - 5.75
                        var rail = Path()
                        rail.move(to: CGPoint(x: 11.65, y: top - 2.15))
                        rail.addLine(to: CGPoint(x: 9.25, y: top - 2.15))
                        rail.addLine(to: CGPoint(x: 3.85, y: y - 2.35))
                        rail.addArc(center: CGPoint(x: 3.35, y: y), radius: 2.35,
                                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
                        rail.addLine(to: CGPoint(x: 5.25, y: y + 2.35))
                        rail.addLine(to: CGPoint(x: 11.2, y: top + 2.15))
                        rail.addArc(center: CGPoint(x: 11.65, y: top), radius: 2.15,
                                    startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
                        rail.closeSubpath()
                        context.fill(rail, with: .color(rear ? rearRail : .white))
                        context.stroke(rail, with: .color(ink), lineWidth: rear ? 1.05 : 0.85)
                    }
                } else if stairs && splitLevel {
                    // Hitachi Review, Fig. 6. Both rails end over the wide
                    // top tread. The foreground steps cover the lower rail.
                    let top: CGFloat = 8.6
                    let landingX: CGFloat = 8.4
                    let rise: CGFloat = 1.85
                    for rear in [true, false] {
                        let y = rear ? lowerLanding - 3.8 : lowerLanding
                        var rail = Path()
                        rail.addLines([CGPoint(x: -2, y: y + 11.2), CGPoint(x: 9.2, y: y),
                                       CGPoint(x: 11.1, y: y)])
                        context.stroke(rail, with: .color(ink),
                                       style: StrokeStyle(lineWidth: 5.8, lineCap: .round, lineJoin: .round))
                        context.stroke(rail, with: .color(rear ? rearRail : .white),
                                       style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round))
                    }
                    var landing = Path()
                    landing.addLines([CGPoint(x: 0, y: 15), CGPoint(x: landingX, y: 6.6),
                                      CGPoint(x: landingX, y: top), CGPoint(x: 12, y: top),
                                      CGPoint(x: 12, y: 19), CGPoint(x: 0, y: 19)])
                    landing.closeSubpath()
                    context.fill(landing, with: .color(.white))
                    for step in 0..<6 {
                        let inset = CGFloat(step) * rise
                        let x = landingX - inset
                        var tread = Path()
                        tread.move(to: CGPoint(x: x, y: 19))
                        tread.addLine(to: CGPoint(x: x, y: top + inset))
                        tread.addLine(to: CGPoint(x: step == 0 ? 12 : x + rise, y: top + inset))
                        context.stroke(tread, with: .color(ink), lineWidth: 0.55)
                    }
                } else if stairs {
                    func band(at y: CGFloat) -> Path {
                        var path = Path()
                        path.move(to: CGPoint(x: -2, y: y + 8.6))
                        path.addLine(to: CGPoint(x: 8.6, y: y - 2))
                        path.addQuadCurve(to: CGPoint(x: 10.6, y: y - 2.9),
                                          control: CGPoint(x: 9.5, y: y - 2.9))
                        path.addLine(to: CGPoint(x: 12.3, y: y - 2.9))
                        path.addArc(center: CGPoint(x: 12.3, y: y), radius: 2.9,
                                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                        path.addLine(to: CGPoint(x: 11.8, y: y + 2.9))
                        path.addLine(to: CGPoint(x: -2, y: y + 16.7))
                        path.closeSubpath()
                        return path
                    }
                    // The Tokyo tile has a four-point rise between landing centers.
                    for y in [lowerLanding - 4, lowerLanding] {
                        let rail = band(at: y)
                        context.fill(rail, with: .color(.white))
                        context.stroke(rail, with: .color(ink), lineWidth: 1)
                    }
                } else if splitLevel {
                    // Akihabara, Fig. 6. The broad slope tapers into a short
                    // round landing, leaving the dark well visible below it.
                    for rear in [true, false] {
                        let y = rear ? lowerLanding - 4.2 : lowerLanding
                        var rail = Path()
                        rail.addLines([CGPoint(x: -2, y: y + 7.9), CGPoint(x: 8, y: y - 2.1)])
                        rail.addQuadCurve(to: CGPoint(x: 8.8, y: y - 2.45),
                                          control: CGPoint(x: 8.35, y: y - 2.45))
                        rail.addArc(center: CGPoint(x: 11.5, y: y), radius: 2.45,
                                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                        rail.addLine(to: CGPoint(x: 10.9, y: y + 2.4))
                        rail.addLine(to: CGPoint(x: -2, y: y + 15.3))
                        rail.closeSubpath()
                        context.fill(rail, with: .color(rear ? rearRail : .white))
                        context.stroke(rail, with: .color(ink), lineWidth: 1.1)
                    }
                } else {
                    let bend: CGFloat = 8
                    for y in [4.6, lowerLanding] {
                        var rail = Path()
                        rail.addLines([CGPoint(x: -2, y: y + bend + 2), CGPoint(x: bend, y: y),
                                       CGPoint(x: 11.4, y: y)])
                        context.stroke(rail, with: .color(ink),
                                       style: StrokeStyle(lineWidth: 9.2, lineCap: .round, lineJoin: .round))
                        context.stroke(rail, with: .color(.white),
                                       style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    }
                }
                // A reversible or uncharted escalator has no fixed arrow.
                guard point.lowerEnd != nil, let direction = point.escalatorDirection else { return }
                // Place the arrow where the passenger enters from this platform.
                if stairs && splitLevel {
                    // Leave a white gap between the shaft and the curved rim
                    // even at the two-pixel scale used by the platform strip.
                    context.translateBy(x: 10.55, y: lowerLanding)
                    context.scaleBy(x: 0.65, y: 0.65)
                } else if raised && !stairs {
                    // The freestanding landing has a tall arrowhead and a
                    // short tail with white space before the rounded end.
                    context.translateBy(x: 3.6, y: lowerLanding + railRise)
                    context.scaleBy(x: 0.59, y: 0.72)
                } else {
                    let center: CGFloat = if stairs { 12.2 } else if splitLevel { 10.9 } else { 11.25 }
                    context.translateBy(x: center, y: lowerLanding)
                    if stairs {
                        context.scaleBy(x: 0.6, y: 0.79)
                    } else if splitLevel {
                        context.scaleBy(x: 0.65, y: 0.68)
                    }
                }
                if direction == .up { context.scaleBy(x: -1, y: 1) }
                // Fig. 6 uses open arrowheads on the split-level landings.
                // The tail stops short of the cap even after mirroring.
                var arrow = Path()
                if splitLevel {
                    arrow.addLines([CGPoint(x: -2.4, y: 0), CGPoint(x: 2.55, y: 0)])
                    arrow.move(to: CGPoint(x: -0.35, y: -1.95))
                    arrow.addLine(to: CGPoint(x: -2.4, y: 0))
                    arrow.addLine(to: CGPoint(x: -0.35, y: 1.95))
                    context.stroke(arrow, with: .color(ink), style: StrokeStyle(lineWidth: 1.05, lineJoin: .round))
                    return
                }
                arrow.addLines([CGPoint(x: -2.75, y: 0),
                                CGPoint(x: 0, y: -2.1),
                                CGPoint(x: 0, y: -0.6),
                                CGPoint(x: 2.75, y: -0.6),
                                CGPoint(x: 2.75, y: 0.6),
                                CGPoint(x: 0, y: 0.6),
                                CGPoint(x: 0, y: 2.1)])
                arrow.closeSubpath()
                context.fill(arrow, with: .color(ink))
            }
        }
        .frame(width: lift ? 12 : facility == .stairs ? 14 : 16,
               height: height)
        .clipped()
        .frame(width: lift ? 12 : 14, alignment: .leading)
        .background {
            if !lift && !raised {
                if splitLevel && facility == .escalator {
                    // The dark well ends before the round caps on both rails.
                    ink.padding(.top, 1.6).padding(.trailing, 2.8)
                } else if splitLevel && facility == .stairsAndEscalator {
                    ink.padding(.top, 1.5).padding(.trailing, 2)
                } else {
                    ink
                }
            }
        }
        .overlay {
            if facility == .stairs && !raised {
                Rectangle().strokeBorder(ink, lineWidth: 0.5)
            }
        }
    }
}

/// Passenger silhouettes on the Ginza, renewed Jōban and TX platform diagrams.
struct LCDPassengerPictogram: View {
    let facility: PlatformGuide.Facility
    var color: Color = .black
    var surface: Color = .white

    var body: some View {
        Canvas { ctx, _ in
            let ink = GraphicsContext.Shading.color(color)
            func person(_ x: CGFloat, _ y: CGFloat, height: CGFloat) {
                let r = height * 0.14
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y, width: 2*r, height: 2*r)), with: ink)
                ctx.fill(Path(roundedRect: CGRect(x: x - r, y: y + 2.5*r, width: 2*r, height: height - 2.5*r),
                              cornerRadius: r / 2), with: ink)
            }
            var path = Path()
            switch facility {
            case .stairs, .stairsAndEscalator:
                path.move(to: CGPoint(x: 1, y: 12.5))
                for i in 1...5 {
                    let x = 1 + CGFloat(i) * 2.1
                    path.addLine(to: CGPoint(x: x, y: 12.5 - CGFloat(i - 1) * 1.5))
                    path.addLine(to: CGPoint(x: x, y: 12.5 - CGFloat(i) * 1.5))
                }
                path.addLine(to: CGPoint(x: 13.5, y: 5))
                ctx.stroke(path, with: ink, lineWidth: 1.2)
                person(3.7, 4.3, height: 6)
                person(8, 1.2, height: 6)
            case .escalator:
                path.move(to: CGPoint(x: 2, y: 11.5))
                path.addLine(to: CGPoint(x: 4, y: 11.5))
                path.addLine(to: CGPoint(x: 10, y: 4.5))
                path.addLine(to: CGPoint(x: 12, y: 4.5))
                ctx.stroke(path, with: ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ctx.stroke(path, with: .color(surface), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                person(5, 2, height: 6.5)
            case .elevator:
                path.addRect(CGRect(x: 1.5, y: 6, width: 11, height: 7))
                for x: CGFloat in [4, 10] {
                    path.move(to: CGPoint(x: x, y: 0.7))
                    path.addLine(to: CGPoint(x: x, y: 5))
                    path.move(to: CGPoint(x: x - 1.8, y: 2.8))
                    path.addLine(to: CGPoint(x: x, y: x == 4 ? 1 : 4.6))
                    path.addLine(to: CGPoint(x: x + 1.8, y: 2.8))
                }
                ctx.stroke(path, with: ink, lineWidth: 0.9)
                for x: CGFloat in [4, 7, 10] { person(x, 7, height: 5) }
            @unknown default: break
            }
        }
        .frame(width: 14, height: 14)
    }
}

/// Front view shared by the Tokyo platform board and the curved transfer key.
struct LCDShinkansenIcon: View {
    let color: Color

    var body: some View {
        Canvas { context, _ in
            let nose = Path(roundedRect: CGRect(x: 1.1, y: 0.65, width: 5.8, height: 6.7),
                            cornerRadius: 2.2)
            context.fill(nose, with: .color(.white))
            context.fill(Path(roundedRect: CGRect(x: 1.85, y: 2, width: 4.3, height: 1.9),
                              cornerRadius: 0.7), with: .color(color))
            for x: CGFloat in [2, 5] {
                context.fill(Path(ellipseIn: CGRect(x: x, y: 4.8, width: 1, height: 1)), with: .color(color))
            }
        }
        .frame(width: 8, height: 8)
        .background(color)
    }
}

/// The legacy platform screens group several timetable services under a
/// single corridor and include Shinkansen outside the local timetable.
struct LCDPlatformConnections: View {
    private struct Sign {
        let ja: String
        let en: String
        let color: Color
        let icon: String?
        let captionWidth: CGFloat?

        init(_ ja: String, _ en: String, _ hex: String, _ icon: String? = nil, captionWidth: CGFloat? = nil) {
            self.ja = ja
            self.en = en
            self.color = Color(hex: hex)
            self.icon = icon
            self.captionWidth = captionWidth
        }
    }

    private enum Board { case tokyo, ueno, akihabara, shinjuku, yokohama }
    private let board: Board
    private var yokohama: Bool { board == .yokohama }

    init?(formation: LCDFormation) {
        switch formation.stationID {
        case "Station:JR-East.Yamanote.Tokyo": board = .tokyo
        case "Station:JR-East.Yamanote.Shinjuku": board = .shinjuku
        case "Station:JR-East.Yamanote.Ueno": board = .ueno
        case "Station:JR-East.Yamanote.Akihabara": board = .akihabara
        case "Station:JR-East.KeihinTohoku.Yokohama": board = .yokohama
        default: return nil
        }
    }

    private static let tokaido = Sign("東海道線", "Tōkaidō Line", "#ED7D16")
    private static let yokosuka = Sign("横須賀線", "Yokosuka Line", "#175393")
    private static let uenoTokyo = Sign("上野東京ライン", "Ueno-Tōkyō Line", "#2065AF")
    private static let tokyoTop = [
        Sign("東北･山形･秋田･上越･北陸新幹線", "Tōhoku·Yamagata·Akita·Jōetsu·Hokuriku Shinkansen", "#157859", "shinkansen", captionWidth: 125),
        Sign("東海道･山陽新幹線", "Tōkaidō·Sanyō Shinkansen", "#165FA2", "shinkansen", captionWidth: 67),
        Sign("中央線", "Chūō Line", "#DE5126"), tokaido
    ]
    private static let tokyoBottom = [
        Sign(uenoTokyo.ja, "Ueno-Tōkyō Line", "#2065AF"), Sign("横須賀線", "Yokosuka Line", "#172B88"),
        Sign("総武快速線", "Sōbu Line (Rapid Service)", "#172B88", captionWidth: 58),
        Sign("京葉線", "Keiyō Line", "#922639"), Sign("丸ノ内線", "Marunouchi Line", "#D82130", "M")
    ]
    // JR East’s Ueno station diagram groups all six Shinkansen routes.
    // Ueno–Tokyo shares tracks with the northbound services but has its own sign.
    private static let uenoTop = [
        Sign("東北･山形･秋田･北海道･上越･北陸新幹線", "Tōhoku·Yamagata·Akita·Hokkaidō·Jōetsu·Hokuriku Shinkansen", "#157859", "shinkansen"),
        Sign("宇都宮線", "Utsunomiya Line", "#ED7D16"),
        Sign("高崎線", "Takasaki Line", "#ED7D16"), uenoTokyo
    ]
    private static let uenoBottom = [
        Sign("常磐線", "Jōban Line", "#00885A"),
        Sign("京浜東北線", "Keihin-Tōhoku Line", "#00A7E3"),
        Sign("銀座線", "Ginza Line", "#F39700", "G"),
        Sign("日比谷線", "Hibiya Line", "#B5B5AC", "H"),
        Sign("京成線（京成上野）", "Keisei Line (Keisei-Ueno)", "#171921", "train")
    ]
    // The Shinjuku E235 guide groups services by corridor. Both header
    // languages keep the same Japanese-first, five-column transfer key.
    private static let shinjukuTop = [
        Sign("中央線", "Chūō Line", "#F15A22", "JC"),
        Sign("中央線各駅停車", "Chūō Line (Local)", "#FFD400", "JB"),
        Sign("湘南新宿ライン", "Shōnan-Shinjuku Line", "#E31F26", "JS"),
        Sign("埼京線", "Saikyō Line", "#00AC9B", "JA"),
        Sign("小田急線", "Odakyū Line", "#171921", "train")
    ]
    private static let shinjukuBottom = [
        Sign("京王線", "Keiō Line", "#171921", "train"),
        Sign("丸ノ内線", "Marunouchi Line", "#E60012", "M"),
        Sign("都営新宿線", "Toei Shinjuku Line", "#6CBB5A", "S"),
        Sign("都営大江戸線", "Toei Oedo Line", "#B6007A", "E")
    ]
    private static let yokohamaTop = [
        tokaido, uenoTokyo, Sign("湘南新宿ライン", "Shōnan-Shinjuku Line", "#2065AF"), yokosuka
    ]
    private static let yokohamaBottom = [
        Sign("京急線", "Keikyū Line", "#171921", "train"),
        Sign("東急東横線", "Tōkyū Tōyoko Line", "#171921", "train"),
        Sign("相鉄線", "Sōtetsu Line", "#171921", "train"),
        Sign("みなとみらい線", "Minatomirai Line", "#171921", "train"),
        Sign("横浜市営地下鉄（ブルーライン）", "Yokohama Subway Blue Line", "#171921", "train")
    ]

    var body: some View {
        if board == .akihabara {
            // Hitachi Review, E235 Fig. 6. These three destinations share a
            // single bilingual row even when the header rotates to English.
            HStack(alignment: .top, spacing: 0) {
                sign(Sign("総武線各駅停車", "Sōbu Line (Local)", "#FFD400", "JB"))
                    .frame(width: 94.5)
                sign(Sign("つくばエクスプレス線", "Tsukuba Express Line", "#171921", "train"))
                    .frame(width: 117)
                sign(Sign("日比谷線", "Hibiya Line", "#B5B5AC", "H"))
                    .frame(width: 48)
            }
            .padding(.top, 3.5)
        } else {
            twoRowBoard
        }
    }

    private var twoRowBoard: some View {
        // The first Shinkansen entry spans the first two columns and their gap.
        // Both rows then share the same three icon positions.
        let top: ([Sign], [CGFloat])
        let bottom: ([Sign], [CGFloat])
        switch board {
        case .shinjuku:
            top = (Self.shinjukuTop, [46, 72, 76, 63, 48])
            bottom = (Self.shinjukuBottom, [46, 72, 76, 63])
        case .ueno:
            top = (Self.uenoTop, [146, 59, 52, 68])
            bottom = (Self.uenoBottom, [62, 80, 48, 49, 82])
        case .yokohama:
            top = (Self.yokohamaTop, [50, 67, 72, 44])
            bottom = (Self.yokohamaBottom, [49.5, 71.5, 51, 65, 90])
        default:
            top = (Self.tokyoTop, [140.5, 84, 46.5, 54])
            bottom = (Self.tokyoBottom, [72, 64.5, 84, 46.5, 54])
        }
        return VStack(alignment: board == .shinjuku ? .leading : .center, spacing: yokohama ? 0.5 : 2) {
            HStack(alignment: .top, spacing: 4) {
                let signs = top.0
                ForEach(signs.indices, id: \.self) { index in
                    if yokohama && index == 2 {
                        Text(verbatim: "のりかえのご案内")
                            .font(LCDFont.gothic(size: 8.4, weight: .bold))
                            .frame(width: 94, height: 12)
                            .background(LinearGradient(colors: [Color(hex: "#91A1CC"), Color(hex: "#D0DAF2"), Color(hex: "#596FAE")],
                                                       startPoint: .top, endPoint: .bottom), in: Capsule())
                            .offset(y: -7)
                    }
                    sign(signs[index])
                        .frame(width: top.1[index])
                }
            }
            HStack(spacing: 4) {
                let signs = bottom.0
                ForEach(signs.indices, id: \.self) { index in
                    sign(signs[index])
                        .frame(width: bottom.1[index])
                }
            }
            if yokohama {
                LCDMapLabel(text: "電車とホームの間があいています。ご注意ください。",
                            font: LCDFont.gothic(size: 9.8, weight: .heavy), color: Color(hex: "#C52D25"))
                    .frame(width: 194, height: 12)
                    .padding(.top, 1.5)
            }
        }
        // The Yokohama heading sits above the first row, just below the gate names.
        .padding(.top, yokohama ? 7 : 1)
        // Keep the car strip fixed and leave the gap below the warning clear for the date.
        .padding(.bottom, yokohama ? 3.5 : 0)
    }

    // The E235 transfer tile has a single windshield, two lamps and
    // short rails that flare out to the width of the cab (Fig. 6).
    private func transferTrain(color: Color, side: CGFloat) -> some View {
        Canvas { context, _ in
            context.scaleBy(x: side / 24, y: side / 24)
            context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 24, height: 24),
                              cornerRadius: 2), with: .color(color))
            context.fill(Path(roundedRect: CGRect(x: 5.5, y: 2, width: 13, height: 15.5),
                              cornerRadius: 3.5), with: .color(.white))
            context.fill(Path(CGRect(x: 10, y: 2.8, width: 4, height: 1.4)), with: .color(color))
            context.fill(Path(roundedRect: CGRect(x: 7.3, y: 5.7, width: 9.4, height: 4.8),
                              cornerRadius: 1), with: .color(color))
            var rails = Path()
            for x: CGFloat in [8.5, 15.5] {
                context.fill(Path(ellipseIn: CGRect(x: x - 1, y: 13, width: 2, height: 2)), with: .color(color))
                rails.move(to: CGPoint(x: x, y: 16.5))
                rails.addLine(to: CGPoint(x: x < 12 ? 5 : 19, y: 21))
            }
            context.stroke(rails, with: .color(.white), lineWidth: 1.6)
        }
        .frame(width: side, height: side)
    }

    private func sign(_ item: Sign) -> some View {
        let large = board == .akihabara
        let side: CGFloat = large ? 9.5 : yokohama ? 7 : 8
        return HStack(alignment: .top, spacing: large ? 1 : yokohama ? 2 : 1.5) {
            if item.icon == "shinkansen" {
                LCDShinkansenIcon(color: item.color)
            } else if item.icon == "train" {
                if yokohama {
                    KeihinTransferTrain(size: side)
                } else {
                    transferTrain(color: item.color, side: side)
                }
            } else if item.ja == Self.uenoTokyo.ja || (item.ja == "湘南新宿ライン" && item.icon == nil) {
                VStack(spacing: 0) {
                    Self.tokaido.color
                    (yokohama ? item.color : Color(hex: "#17255E"))
                }.frame(width: side, height: side)
            } else if let code = item.icon, code.hasPrefix("J") {
                // Shinjuku's two-letter codes leave white space inside a thin square.
                Text(verbatim: code).font(LCDFont.badge(size: board == .shinjuku ? 4.5 : 5.8, weight: .bold))
                    .frame(width: side, height: side)
                    .overlay(Rectangle().strokeBorder(item.color, lineWidth: board == .shinjuku ? 0.8 : 1.2))
            } else if let code = item.icon {
                Text(verbatim: code).font(LCDFont.badge(size: large ? 5 : 4.5, weight: .bold))
                    .frame(width: side, height: side)
                    .overlay(Circle().strokeBorder(item.color, lineWidth: large ? 2 : 1.6))
            } else {
                Rectangle().fill(item.color).frame(width: side, height: side)
            }
            VStack(alignment: .leading, spacing: 0) {
                LCDMapLabel(text: item.ja, font: LCDFont.gothic(size: large ? 8.9 : yokohama ? 7.2 : 7.5, weight: .bold), anchor: .leading)
                    .frame(height: large ? 9.3 : 8)
                    .offset(y: large ? -0.7 : 0)
                LCDMapLabel(text: item.en, font: LCDFont.latin(size: 5.7, weight: .bold), anchor: .leading)
                    .frame(height: 7)
                    .frame(maxWidth: yokohama ? 73 : nil)
                    // The E233 pairs captions tightly, leaving a gap between transfer rows.
                    .scaleEffect(x: 1, y: yokohama ? 1.06 : 1, anchor: .leading)
                    .offset(y: yokohama ? -0.9 : 0)
            }
            // Long captions stop short of the next icon. Both scripts share a left edge.
            .frame(width: item.captionWidth, height: large ? 17 : yokohama ? 14 : 16, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
