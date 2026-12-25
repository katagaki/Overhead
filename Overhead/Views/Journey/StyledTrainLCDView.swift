import SwiftUI
import Backbone

private struct LCDScreenCornerRadiusKey: EnvironmentKey {
    static let defaultValue: CGFloat = 6
}

extension EnvironmentValues {
    /// Corner rounding of the LCD screen inside the bezel; PiP bumps it up.
    var lcdScreenCornerRadius: CGFloat {
        get { self[LCDScreenCornerRadiusKey.self] }
        set { self[LCDScreenCornerRadiusKey.self] = newValue }
    }
}

private struct LCDBezelCornerRadiusKey: EnvironmentKey {
    static let defaultValue: CGFloat = 12
}

extension EnvironmentValues {
    /// Corner rounding of the glass bezel around the LCD.
    var lcdBezelCornerRadius: CGFloat {
        get { self[LCDBezelCornerRadiusKey.self] }
        set { self[LCDBezelCornerRadiusKey.self] = newValue }
    }
}

private struct LCDBezelHiddenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// PiP drops the bezel so the screen fills the window.
    var lcdBezelHidden: Bool {
        get { self[LCDBezelHiddenKey.self] }
        set { self[LCDBezelHiddenKey.self] = newValue }
    }
}

/// Only the Millennium design adds a reflection over the display artwork.
extension EnvironmentValues {
    @Entry var lcdGlassReflection = false
}

struct LCDScreenClip: ViewModifier {
    @Environment(\.lcdGlassReflection) private var reflection
    @Environment(\.lcdScreenCornerRadius) private var radius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .overlay {
                ZStack {
                    if reflection {
                        // Subtle anti-glare acrylic reflection across the upper-left corner.
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0.055), location: 0.0),
                                .init(color: .white.opacity(0.015), location: 0.32),
                                .init(color: .clear, location: 0.52),
                                .init(color: .black.opacity(0.03), location: 1.0),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        // Recessed top-edge inner shadow from the bezel lip.
                        VStack(spacing: 0) {
                            LinearGradient(
                                colors: [.black.opacity(0.18), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: 3)
                            Spacer(minLength: 0)
                        }
                    }
                    // Crisp inner seating hairline.
                    shape
                        .strokeBorder(Color.black.opacity(0.24), lineWidth: 0.8)
                }
                .allowsHitTesting(false)
            }
            .clipShape(shape)
    }
}

/// The glass bezel every LCD style wraps itself in.
struct LCDBezel: ViewModifier {
    @Environment(\.lcdBezelCornerRadius) private var radius
    @Environment(\.lcdBezelHidden) private var hidden

    @ViewBuilder
    func body(content: Content) -> some View {
        if hidden {
            content
        } else {
            content
                .padding(6)
                .glassEffect(
                    .regular.tint(Color(red: 0.2, green: 0.26, blue: 0.33).opacity(0.4)),
                    in: RoundedRectangle(cornerRadius: radius)
                )
        }
    }
}

/// Scheduled lengths take precedence over the simulated screen defaults.
extension TrainLCDStyle {
    func carCount(journey: Journey, state: TrainPositionState) -> Int? {
        guard let simulated = simulatedCount(journey: journey, state: state) else { return nil }
        return journey.scheduledCarCount(at: state) ?? simulated
    }

    private func simulatedCount(journey: Journey, state: TrainPositionState) -> Int? {
        switch self {
        case .keihinTohoku, .keihinTohokuNumbered:
            return !journey.line.isCustom && journey.service.usesYokohamaFormation ? 8 : 10
        case .joban, .jobanRenewed, .rinkai, .rinkaiClassic, .rinkai71000: return 10
        case .neon, .galaxy:
            // Use the line's formation when its guides agree. Otherwise simulate ten cars.
            if !journey.line.isCustom,
               let line = StaticTrainData.line(withId: journey.line.id, on: journey.serviceDay.midday),
               line.runCarCounts == nil, let guides = line.platformGuides,
               let count = guides.values.first?.cars, count > 0,
               guides.values.allSatisfy({ $0.cars == count }) {
                return count
            }
            return 10
        case .yamanote, .yamanoteClassic: return 11
        case .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic: return 6
        case .tokyoMetro:
            return !journey.line.isCustom && journey.line.id == "Railway:TokyoMetro.Ginza" ? 6 : 10
        case .keisei, .keiseiWide:
            let type = journey.activeTransfer(at: state)?.trainType ?? journey.displayTrainType(at: state)
            return type == .local ? 6 : 8
        case .hankyu:
            // Orientation mirrors the drawing without changing the number of cars.
            return HankyuPlatform.resolve(journey: journey, state: state, orientation: .left)?.guide.cars
        default: return nil
        }
    }
}

struct LCDCar {
    let number: Int
    let simulated: Bool

    static func resolve(ride: Journey, count: Int, selected: Int?) -> LCDCar {
        let choice = selected.flatMap { (1...count).contains($0) ? $0 : nil }
        return LCDCar(number: choice ?? Int(ride.id.uuid.0) % count + 1, simulated: choice == nil)
    }
}

extension EnvironmentValues {
    @Entry var lcdCar = LCDCar(number: 1, simulated: true)
}

/// Only map layers follow the complete itinerary. Announcements, doors,
/// destination and formation stay with the active train.
struct LCDItinerary {
    let journey: Journey
    let state: TrainPositionState
}

extension EnvironmentValues {
    @Entry var lcdItinerary: LCDItinerary? = nil
}

struct StyledTrainLCDView: View {
    @Environment(\.rinkaiReports) private var rinkaiReports
    @Environment(\.metroReports) private var reports
    let style: TrainLCDStyle
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation
    var selectedCar: Int? = nil

    var body: some View {
        let passenger = passengerState
        let leg = usesDisplayLeg ? journey.displayLeg(at: passenger) : nil
        let ride = leg?.journey ?? journey
        let position = leg?.state ?? passenger
        let count = style.carCount(journey: ride, state: position) ?? 1
        let car = LCDCar.resolve(ride: ride, count: count, selected: selectedCar)
        return display(journey: ride, passengerState: position, lineColor: leg?.journey.line.color ?? lineColor)
            .environment(\.lcdItinerary, journey.transferStationIds.isEmpty ? nil :
                         LCDItinerary(journey: journey, state: passenger))
            .environment(\.lcdCar, car)
            .environment(\.lcdGlassReflection, style == .kivotos)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilitySummary(journey: ride, state: position)))
    }

    private var usesDisplayLeg: Bool {
        switch style {
        case .neon, .galaxy: true
        case .tokyoMetro, .joban, .jobanRenewed, .yamanote, .yamanoteClassic, .keihinTohoku, .keihinTohokuNumbered,
             .keisei, .keiseiWide, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic, .rinkai, .rinkaiClassic, .rinkai71000, .hankyu: true
        default: false
        }
    }

    private var followsScheduledCalls: Bool {
        switch style {
        case .neon, .galaxy: true
        case .joban, .jobanRenewed, .keihinTohoku, .keihinTohokuNumbered, .yamanote, .yamanoteClassic, .rinkai, .rinkaiClassic, .rinkai71000, .shinkansen, .find, .mrt, .hankyu, .tube, .ledMatrix, .tokyoMetro, .keisei, .keiseiWide, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic: true
        default: false
        }
    }

    private var passengerState: TrainPositionState {
        guard followsScheduledCalls else { return state }
        let showOrigin: Bool = switch style {
        case .ledMatrix, .shinkansen, .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic: true
        default: false
        }
        return journey.passengerPosition(state, showOriginBeforeDeparture: showOrigin)
    }

    // The displayed leg has only the arriving train's timetable. Resolve the
    // next boarding station from the original itinerary, before changing legs.
    private var walkingChange: (arrivalID: String, line: TrainLine)? {
        guard let departures = journey.transferDepartures,
              let arrival = journey.lcdNextChange(passengerState),
              let index = journey.transferStationIds.firstIndex(of: arrival.id),
              departures.indices.contains(index) else { return nil }
        let next = departures[index]
        guard next.station.id != arrival.id,
              let line = StaticTrainData.trainLines(atStationId: next.station.id)
                .first(where: { $0.id == next.lineId }) else { return nil }
        return (arrival.id, line)
    }

    private func accessibilitySummary(journey: Journey, state: TrainPositionState) -> String {
        let lineName = journey.line.localizedName
        let serviceType = usesDisplayLeg ? journey.displayTrainType(at: state) : journey.service.trainType
        var type = serviceType.localizedDisplayName
        let keisei = style == .keisei || style == .keiseiWide
        if keisei {
            let route = journey.airportServiceLine(at: state)
            if journey.isKeiseiSkyliner {
                type = "Skyliner"
            } else if serviceType.isAccessExpress(on: route) {
                type = String(localized: "LCD.Service.AccessExpress")
            } else if serviceType == .rapidLimitedExpress && route == "Railway:Toei.Asakusa" {
                type = String(localized: "LCD.Service.AirportLimitedExpress")
            }
        }
        let destination = journey.destinationNames.localized
        let service = String(localized: "LCD.A11y.Service \(lineName) \(type) \(destination)")
        let stations = journey.journeyStations
        let position: String
        if state.status == .arrived, let last = stations.last {
            position = String(localized: "LCD.A11y.Arrived \(last.localizedName)")
        } else if let index = state.currentStationIndex, stations.indices.contains(index) {
            position = String(localized: "LCD.A11y.NowAt \(stations[index].localizedName)")
        } else if stations.indices.contains(state.segmentTo) {
            var next = followsScheduledCalls ? journey.scheduledCall(from: state.segmentTo) : nil
            if keisei, let call = journey.skylinerCall(), next?.id == call.before,
               journey.railSeconds(at: RailClock.now) < call.seconds + state.delayMinutes * 60 {
                next = call.station
            }
            position = String(localized: "LCD.A11y.Next \((next ?? stations[state.segmentTo]).localizedName)")
        } else {
            return service
        }
        let summary = String(localized: "LCD.A11y.Summary \(service) \(position)")
        if style == .rinkai || style == .rinkaiClassic {
            let notices = RinkaiLCDView.bulletins(rinkaiReports, at: RailClock.now).map(\.text)
            return ([summary] + [state.lcdServiceStatus?.localizedJaEn].compactMap { $0 } + notices).joined(separator: ". ")
        }
        if style == .keihinTohoku || style == .keihinTohokuNumbered {
            let alerts = MetroServiceReport.jrEastNotices(rinkaiReports, at: RailClock.now).map { notice in
                [notice.line, notice.direction, notice.status, notice.cause]
                    .compactMap { $0?.localizedJaEn }.filter { !$0.isEmpty }.joined(separator: ", ")
            }
            return ([summary] + [state.lcdServiceStatus?.localizedJaEn].compactMap { $0 } + alerts).joined(separator: ". ")
        }
        if (style == .neon || style == .galaxy || style == .ledMatrix), let status = state.lcdServiceStatus {
            return summary + ". " + status.localizedJaEn
        }
        guard style == .tokyoMetro, journey.line.id == "Railway:TokyoMetro.Ginza" else { return summary }
        let rows = GinzaServiceInformation.rows(reports, at: RailClock.now, journey: journey, state: state)
        let alerts = rows.map { row in
            row.cells.compactMap { $0?.localizedJaEn }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return ([summary] + alerts).joined(separator: ". ")
    }

    @ViewBuilder
    private func display(journey: Journey, passengerState: TrainPositionState, lineColor: Color) -> some View {
        switch style {
        case .jobanRenewed:
            RenewedJobanLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .joban:
            TrainLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .keihinTohoku, .keihinTohokuNumbered:
            KeihinTohokuLineLCDView(journey: journey, state: passengerState, lineColor: lineColor,
                                    orientation: orientation, numbered: style == .keihinTohokuNumbered)
        case .yamanote, .yamanoteClassic:
            LoopLCDView(journey: journey, state: passengerState, lineColor: lineColor,
                        orientation: orientation, classicArc: style == .yamanoteClassic)
        case .tokyoMetro:
            MetroLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .ledMatrix:
            LEDMatrixView(journey: journey, state: passengerState, lineColor: lineColor)
        case .kivotos:
            MillenniumLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .shinkansen:
            ShinkansenTickerView(journey: journey, state: passengerState, lineColor: lineColor)
        case .hankyu:
            HankyuLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .tube:
            TubeLCDView(journey: journey, state: passengerState, lineColor: lineColor)
        case .find:
            FindLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .neon:
            NeonLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .galaxy:
            GalaxyLCDView(journey: journey, state: passengerState, lineColor: lineColor, orientation: orientation)
        case .rinkai, .rinkaiClassic:
            RinkaiLCDView(journey: journey, state: passengerState, lineColor: lineColor,
                          orientation: orientation, classic: style == .rinkaiClassic)
        case .rinkai71000:
            Rinkai71000LCDView(journey: journey, state: passengerState, lineColor: lineColor,
                               orientation: orientation)
        case .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic:
            TsukubaExpressLCDView(journey: journey, state: passengerState, lineColor: lineColor,
                                  orientation: orientation, style: style)
        case .keisei, .keiseiWide:
            KeiseiLCDView(journey: journey, state: passengerState, transfer: journey.activeTransfer(at: passengerState),
                          walkingChange: walkingChange, orientation: orientation, wide: style == .keiseiWide)
        case .mrt:
            MRTLCDView(journey: journey, state: passengerState, lineColor: lineColor,
                       orientation: orientation)
        }
    }
}
