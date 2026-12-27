import SwiftUI
import Backbone

struct WalkLCDStrip: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent
    @AppStorage(LCDLanguageRotation.storageKey) private var languagesRaw = ""

    private var messages: [WalkStripMessage] {
        LCDLanguageRotation.tickerLanguages(raw: languagesRaw).map { WalkStripMessage(content.showing($0)) }
    }

    private var clock: LCDTimelineContext {
        LCDTimelineContext(date: content.now, reduceMotion: content.reduceMotion)
    }

    var body: some View {
        switch style {
        case .ledMatrix:
            LEDMatrixView.walk(messages, clock: clock)
        case .shinkansen:
            ShinkansenTickerView.walk(messages, clock: clock)
        case .tube:
            TubeLCDView.walk(WalkStripMessage(content.showing(.en)), clock: clock)
        case .find:
            FindLCDView.walk(content.showing(.en))
        default:
            EmptyView()
        }
    }
}

struct StripTimeline<Content: View>: View {
    let clock: LCDTimelineContext?
    let scrolling: Bool
    var interval: TimeInterval = 1.0 / 60
    @ViewBuilder let content: (LCDTimelineContext) -> Content

    var body: some View {
        if let clock, !scrolling || clock.reduceMotion {
            content(clock)
        } else {
            LCDTimeline(animationInterval: interval, content: content)
        }
    }
}

struct WalkStripMessage: Hashable {
    let language: TrainLCDLanguage
    let arrow: [UInt16]
    let distance: String
    let turn: String
    let shortTurn: String
    let destination: String
    let stationCode: String?
    let minutes: String
    let time: String?
    let countdown: String?
    let late: Bool
    let instruction: String?

    init(_ content: WalkLCDContent) {
        language = content.language
        arrow = Self.bitmap(content)
        distance = content.distanceText ?? ""
        turn = content.turnText
        if content.isLoading {
            shortTurn = language == .ja ? "検索中" : "Searching"
        } else if content.isEstimate {
            shortTurn = language == .ja ? "直線" : "Direct"
        } else {
            switch content.next?.step.turn {
            case .straight: shortTurn = language == .ja ? turn : "Ahead"
            case .slightLeft: shortTurn = language == .ja ? "左前" : "Bear L"
            case .slightRight: shortTurn = language == .ja ? "右前" : "Bear R"
            case .left: shortTurn = language == .ja ? turn : "Left"
            case .right: shortTurn = language == .ja ? turn : "Right"
            case .uTurn: shortTurn = language == .ja ? "反転" : "U-turn"
            case nil: shortTurn = turn
            }
        }
        destination = content.destinationText
        stationCode = content.kind == .toStation ? content.station.stationCode.split(separator: "/").first.map(String.init) : nil
        minutes = content.minutesText
        time = content.departureText ?? content.arrivalText
        countdown = content.departureStatus ?? (content.arrivalText == nil ? nil : content.remainingText)
        late = content.isLate
        instruction = content.next == nil ? nil : content.instructionText
    }

    private static func bitmap(_ content: WalkLCDContent) -> [UInt16] {
        if content.isLoading { return [0,0,0,0,0,0,0x739c,0x739c,0x739c,0,0,0,0,0,0,0] }
        if content.isEstimate { return [0,0,0,0,0,0x6006,0x6006,0x6db6,0x6db6,0x6006,0x6006,0,0,0,0,0] }
        let bits: [UInt16]
        switch content.symbolName {
        case "arrow.up":
            return [0,0x0180,0x03c0,0x07e0,0x0ff0,0x1db8,0x399c,0x718e,0x6186,0x0180,0x0180,0x0180,0x0180,0x0180,0x0180,0]
        case "arrow.up.left", "arrow.up.right":
            bits = [0,0,0x7fe0,0x7fe0,0x7800,0x7c00,0x6e00,0x6700,0x6380,0x61c0,0x60e0,0x0070,0x0038,0x001c,0x0008,0]
        case "arrow.turn.up.left", "arrow.turn.up.right":
            bits = [0,0x0200,0x0600,0x0e00,0x1c00,0x3ff8,0x7ffc,0x3ffe,0x1c0e,0x0e0e,0x060e,0x020e,0x000e,0x000e,0x000e,0]
        case "arrow.uturn.down":
            return [0,0x07e0,0x0ff0,0x1c38,0x381c,0x381c,0x381c,0x381c,0x381c,0x38fe,0x38fe,0x387c,0x3838,0x3810,0x3800,0]
        default:
            return [0,0x7ffe,0x78e2,0x78e2,0x78e2,0x671e,0x671e,0x671e,0x78e2,0x78e2,0x7ffe,0x6000,0x6000,0x6000,0x6000,0]
        }
        guard content.symbolName.hasSuffix("right") else { return bits }
        return bits.map { row in
            (0..<16).reduce(UInt16.zero) { ($0 << 1) | ((row >> $1) & 1) }
        }
    }
}
