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

/// The screen clip every LCD style applies inside its bezel, with a subtle
/// recessed glass finish so panels read as backlit hardware behind acrylic.
struct LCDScreenClip: ViewModifier {
    @Environment(\.lcdScreenCornerRadius) private var radius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .overlay {
                ZStack {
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

/// The single switch over `TrainLCDStyle`, shared by every LCD consumer.
struct StyledTrainLCDView: View {
    let style: TrainLCDStyle
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    var body: some View {
        display
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilitySummary))
    }

    private var accessibilitySummary: String {
        let lineName = journey.line.localizedName
        let type = journey.service.trainType.localizedDisplayName
        let destination = journey.destinationNames.localized
        let service = String(localized: "LCD.A11y.Service \(lineName) \(type) \(destination)")
        let stations = journey.journeyStations
        let position: String
        if state.status == .arrived, let last = stations.last {
            position = String(localized: "LCD.A11y.Arrived \(last.localizedName)")
        } else if let index = state.currentStationIndex, stations.indices.contains(index) {
            position = String(localized: "LCD.A11y.NowAt \(stations[index].localizedName)")
        } else if stations.indices.contains(state.segmentTo) {
            position = String(localized: "LCD.A11y.Next \(stations[state.segmentTo].localizedName)")
        } else {
            return service
        }
        return String(localized: "LCD.A11y.Summary \(service) \(position)")
    }

    @ViewBuilder
    private var display: some View {
        switch style {
        case .joban:
            TrainLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .keihinTohoku:
            KeihinTohokuLineLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .yamanote:
            LoopLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .tokyoMetro:
            MetroLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .ledMatrix:
            LEDMatrixView(journey: journey, state: state, lineColor: lineColor)
        case .kivotos:
            MillenniumLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .shinkansen:
            ShinkansenTickerView(journey: journey, state: state, lineColor: lineColor)
        case .hankyu:
            HankyuLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .tube:
            TubeLCDView(journey: journey, state: state, lineColor: lineColor)
        case .find:
            FindLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .neon:
            NeonLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .galaxy:
            GalaxyLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .rinkai:
            RinkaiLCDView(journey: journey, state: state, lineColor: lineColor, orientation: orientation)
        case .tsukubaExpress:
            TsukubaExpressLCDView(journey: journey, state: state, lineColor: lineColor,
                                  orientation: orientation)
        case .keisei:
            KeiseiLCDView(journey: journey, state: state, lineColor: lineColor,
                          orientation: orientation)
        case .mrt:
            MRTLCDView(journey: journey, state: state, lineColor: lineColor,
                       orientation: orientation)
        }
    }
}
