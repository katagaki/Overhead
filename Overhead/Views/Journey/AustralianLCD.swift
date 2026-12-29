import SwiftUI
import Backbone

struct AustralianTrainLCD: View {
    @Environment(\.lcdCar) private var car
    let style: TrainLCDStyle
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    let walkingChange: (arrivalID: String, line: TrainLine)?

    var body: some View {
        if let route = OnboardRoute(journey: journey, state: state) {
            let train = AustralianTrain(display: self, route: route)
            if style == .waratahClassic {
                WaratahTicker(title: train.name, message: train.stoppingAt, start: train.start)
            } else {
                LCDTimeline(every: 1) { clock in
                    let phase = train.phase(at: clock.date)
                    AustralianPanel(style: style, orientation: orientation) { panel in
                        switch style {
                        case .sydneyMetro:
                            panel.sydneyMetro(train, phase: phase, clock: clock)
                        case .waratah, .mariyung:
                            panel.sydneyTrains(train, phase: phase, clock: clock, car: car.number)
                        case .hcmt, .xtrapolis:
                            panel.melbourneOverhead(train, phase: phase, clock: clock)
                        case .hcmtMap, .xtrapolisMap:
                            panel.melbourneMap(train, phase: phase, clock: clock)
                        case .siemens, .comeng:
                            panel.melbourneStrip(train, phase: phase, clock: clock)
                        default: break
                        }
                    }
                }
            }
        } else {
            AustralianPanel(style: style, orientation: orientation) { panel in
                panel.text(journey.destinationNameEn, at: panel.width / 2, panel.height / 2,
                           size: panel.height * 0.48, width: panel.width * 0.94)
            }
        }
    }
}

extension OnboardRoute {
    var sydneyCallRange: Range<Int> {
        let count = min(13, calls.count)
        let first = min(max(0, callIndex - 3), calls.count - count)
        return first..<(first + count)
    }

    var melbourneStationRange: Range<Int> {
        let count = min(35, stations.count)
        let first = min(max(0, focus - 9), stations.count - count)
        return first..<(first + count)
    }
}

struct AustralianTrain {
    let route: OnboardRoute
    let color: Color
    let destination: String
    let endsAtTerminus: Bool
    let service: String
    let via: String?
    let start: Date
    let connections: [TrainLine]
    let door: PlatformGuide.DoorSide?
    let status: String?
    let interchanges: Set<Int>
    let bands: [(color: Color, range: ClosedRange<Int>)]
    private let arrival: Date?
    private let arrivals: [Date?]
    private let dwelling: Bool
    private let untimed: Bool

    var name: String { TrainLCDLanguage.en.name(route.station) }
    var serviceDescription: String { via.map { service + " via " + $0 } ?? service }
    var remaining: [String] {
        route.calls[route.callIndex...].map { TrainLCDLanguage.en.name(route.stations[$0]) }
    }
    var stoppingAt: String {
        if let status { return status }
        return "Stopping at " + Self.list(remaining)
    }

    func minutesToStop(_ index: Int, at date: Date) -> Int? {
        guard index > 0, arrivals.indices.contains(index), let time = arrivals[index] else { return nil }
        return max(0, Int(ceil(time.timeIntervalSince(date) / 60)))
    }

    static func list(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }

    init(display: AustralianTrainLCD, route: OnboardRoute) {
        let journey = display.journey
        let state = display.state
        let style = display.style
        self.route = route
        color = display.lineColor
        let end = route.stations.last
        if let end, journey.transferStationIds.contains(end.id) {
            endsAtTerminus = true
            destination = TrainLCDLanguage.en.name(end)
        } else {
            endsAtTerminus = journey.isServiceTerminus(stationId: end?.id)
            destination = journey.destinationNameEn
        }
        let type = journey.displayTrainType(at: state)
        if type != .local {
            service = type.displayNameEn
        } else if route.stations.count == route.calls.count {
            service = "Stopping all stations"
        } else if route.stations.count == route.calls.count + 1,
                  let skip = route.calls.indices.first(where: { route.calls[$0] != $0 }) {
            service = "Stopping all stations except " + TrainLCDLanguage.en.name(route.stations[skip])
        } else {
            service = "Limited stops"
        }
        if style == .waratah || style == .waratahClassic || style == .mariyung || style == .sydneyMetro {
            via = nil
        } else {
            let names = Set(route.stations.map(TrainLCDLanguage.en.name))
            if names.isSuperset(of: ["Flagstaff", "Melbourne Central", "Parliament"]) {
                via = "City Loop"
            } else if names.isSuperset(of: ["Arden", "Parkville", "State Library", "Town Hall", "Anzac"]) {
                via = "Metro Tunnel"
            } else {
                via = nil
            }
        }
        dwelling = state.currentStationIndex != nil || state.status == .arrived
        untimed = !journey.hasSchedule
        status = state.lcdServiceStatus?.en
        let calls = journey.hasSchedule ? journey.upcomingTimetable(from: state) : []
        let call = calls.first
        let previous = calls.startIndex > 0 ? journey.service.timetable[calls.startIndex - 1] : nil
        func date(_ seconds: Int?) -> Date? {
            seconds.map { journey.serviceDay.date(atRailSeconds: $0 + state.delayMinutes * 60) }
        }
        start = date(previous?.departureSeconds() ?? previous?.arrivalSeconds()) ?? journey.startedAt
        arrival = date(call?.arrivalSeconds() ?? call?.departureSeconds())
        if style == .mariyung {
            arrivals = zip(route.calls[route.callIndex...], calls).map { index, entry in
                guard route.stations[index].id == entry.stationId else { return nil }
                return date(entry.arrivalSeconds() ?? entry.departureSeconds())
            }
        } else {
            arrivals = []
        }
        if state.status == .notStarted || state.status == .suspended || call?.stationId != route.station.id ||
            (state.currentStationIndex == 0 && route.station.id == journey.boardingStationId) {
            door = nil
        } else {
            door = call?.arrivalDoorSide ?? journey.platformArrival(at: route.station.id, leg: 0)?.side
        }
        var lines = style == .waratahClassic ? [] : journey.lcdTransfers(at: route.station)
        if let change = display.walkingChange, change.arrivalID == route.station.id,
           !lines.contains(where: { $0.id == change.line.id }) {
            lines.insert(change.line, at: 0)
        }
        connections = lines

        let map = style == .hcmtMap || style == .xtrapolisMap
        if (map || style == .sydneyMetro) && !journey.line.isCustom {
            let visible = map ? route.calls.filter(route.melbourneStationRange.contains) : Array(route.calls[route.sydneyCallRange])
            interchanges = Set(visible.filter { index in
                index == route.focus ? !lines.isEmpty : !journey.lcdTransfers(at: route.stations[index]).isEmpty
            })
        } else {
            interchanges = []
        }
        if map && !journey.line.isCustom && (journey.line.id.contains("+") || journey.serviceLineIds != nil) {
            bands = LCDBandSegments.runs(route.stations, on: journey, fallback: display.lineColor)
        } else {
            bands = []
        }
    }

    func phase(at date: Date) -> LCDPhase {
        if dwelling { return .dwelling }
        if let arrival, arrival.timeIntervalSince(date) <= Double(LCDPhase.approachSeconds) { return .approaching }
        if untimed, route.stopPosition > Double(route.callIndex) - 0.2 { return .approaching }
        return .next
    }
}

extension LCDTimelineContext {
    func australianPage(_ count: Int, seconds: Double = 4) -> Int {
        guard count > 1 else { return 0 }
        let step = Int(floor(date.timeIntervalSinceReferenceDate / (reduceMotion ? seconds * 2 : seconds)))
        return (step % count + count) % count
    }
}

struct AustralianPanel: View {
    let style: TrainLCDStyle
    let orientation: TrainLCDOrientation
    var walk: WalkLCDContent? = nil
    let draw: (AustralianScreen) -> Void

    private var size: CGSize {
        switch style {
        case .waratah, .waratahClassic: CGSize(width: 1000, height: 176)
        case .mariyung: CGSize(width: 1104, height: 176)
        case .sydneyMetro: CGSize(width: 1040, height: 100)
        case .hcmt: CGSize(width: 900, height: 162)
        case .xtrapolis: CGSize(width: 900, height: 148)
        case .hcmtMap: CGSize(width: 1440, height: 168)
        case .xtrapolisMap: CGSize(width: 1440, height: 160)
        case .comeng: CGSize(width: 1200, height: 102)
        default: CGSize(width: 1080, height: 104)
        }
    }

    var body: some View {
        let design = size
        Canvas(opaque: true) { context, area in
            context.scaleBy(x: area.width / design.width, y: area.height / design.height)
            context.fill(Path(CGRect(origin: .zero, size: design)), with: .color(.black))
            draw(AustralianScreen(context: context, width: design.width, height: design.height,
                                  style: style, left: orientation == .left))
        }
        .aspectRatio(design.width / design.height, contentMode: .fit)
        .overlay {
            if (style == .hcmtMap || style == .xtrapolisMap), let walk, let path = walk.path {
                GeometryReader { geo in
                    let scale = geo.size.width / design.width
                    WalkRouteMap(path: path, progress: walk.progress, palette: .init(route: walk.lineColor, lineWidth: 5),
                                 endsAtStation: walk.kind == .toStation)
                        .frame(width: 374, height: 110)
                        .environment(\.colorScheme, .dark)
                        .scaleEffect(scale, anchor: .topLeading)
                        .offset(x: (orientation == .left ? design.width - 404 : 30) * scale, y: 7 * scale)
                }
            }
        }
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }
}

struct AustralianScreen {
    let context: GraphicsContext
    let width: CGFloat
    let height: CGFloat
    let style: TrainLCDStyle
    let left: Bool

    func opensHere(_ door: PlatformGuide.DoorSide) -> Bool {
        left == (door == .right)
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
        context.fill(Path(CGRect(x: x, y: y, width: width, height: height)), with: .color(color))
    }

    func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                     with: .color(color))
    }

    func line(_ points: [CGPoint], color: Color, thickness: CGFloat) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(color), lineWidth: thickness)
    }

    func label(_ value: String, size: CGFloat, color: Color = .white, bold: Bool = false) -> GraphicsContext.ResolvedText {
        let face: String = switch style {
        case .sydneyMetro, .waratahClassic: bold ? "Arial-BoldMT" : "ArialMT"
        case .waratah, .mariyung: bold ? "AvenirNext-DemiBold" : "AvenirNext-Medium"
        case .xtrapolis, .xtrapolisMap, .comeng: bold ? "HelveticaNeue-Medium" : "HelveticaNeue"
        default: bold ? "HelveticaNeue-Bold" : "HelveticaNeue"
        }
        return context.resolve(Text(verbatim: value).font(.custom(face, fixedSize: size)).foregroundColor(color))
    }

    func length(_ label: GraphicsContext.ResolvedText) -> CGFloat {
        label.measure(in: CGSize(width: 100000, height: 512)).width
    }

    func text(_ value: String, at x: CGFloat, _ y: CGFloat, size: CGFloat, width limit: CGFloat,
              color: Color = .white, bold: Bool = false, anchor: UnitPoint = .center) {
        guard !value.isEmpty, limit > 0 else { return }
        let label = label(value, size: size, color: color, bold: bold)
        var layer = context
        layer.translateBy(x: x, y: y)
        layer.scaleBy(x: min(1, limit / max(1, length(label))), y: 1)
        layer.draw(label, at: .zero, anchor: anchor)
    }

    func symbol(_ name: String, at x: CGFloat, _ y: CGFloat, size: CGFloat, color: Color = .white) {
        let icon = Text(Image(systemName: name)).font(.system(size: size, weight: .semibold)).foregroundColor(color)
        context.draw(icon, at: CGPoint(x: x, y: y))
    }

    func ink(on color: Color) -> Color {
        let rgb = color.resolve(in: context.environment)
        let luminance = 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
        return luminance > 0.18 ? .black : .white
    }

    func tag(_ value: String, at x: CGFloat, _ y: CGFloat, size: CGFloat, width: CGFloat, height: CGFloat,
             background: Color, color: Color, pointer: CGFloat = 0, bold: Bool = false) {
        box(x - width / 2, y - height / 2, width, height, background)
        if pointer != 0 {
            let edge = y + (pointer > 0 ? height / 2 : -height / 2)
            var triangle = Path()
            triangle.addLines([CGPoint(x: x - abs(pointer), y: edge), CGPoint(x: x, y: edge + pointer),
                               CGPoint(x: x + abs(pointer), y: edge)])
            context.fill(triangle, with: .color(background))
        }
        text(value, at: x, y, size: size, width: width - 8, color: color, bold: bold)
    }

    func time(_ date: Date, format: String) -> String {
        let formatter = Self.clocks[format] ?? LCDClock.formatter
        return formatter.string(from: date)
    }

    private static let clocks = Dictionary(uniqueKeysWithValues: ["HH:mm", "h:mm a", "hh:mm a", "EEE d", "MMM yyyy"].map { format in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = LCDClock.formatter.timeZone
        f.dateFormat = format
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        return (format, f)
    })
}
