import SwiftUI
import Backbone

struct AustralianWalkLCD: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent
    let orientation: TrainLCDOrientation

    var body: some View {
        if style == .waratahClassic {
            let clock = LCDTimelineContext(date: content.now, reduceMotion: content.reduceMotion)
            let title = content.isLate ? "⚠ " + content.cue : content.cue
            WaratahTicker(title: title, message: content.walkSummary, walkClock: clock)
        } else {
            AustralianPanel(style: style, orientation: orientation, walk: content) { panel in
                panel.walking(content)
            }
        }
    }
}

private extension WalkLCDContent {
    var cue: String {
        [turnText, distanceText].compactMap { $0 }.joined(separator: "  ")
    }

    var timing: String {
        [departureText ?? arrivalText, departureStatus].compactMap { $0 }.joined(separator: "  ")
    }

    var walkSummary: String {
        [destinationText, minutesText, timing].filter { !$0.isEmpty }.joined(separator: "  •  ")
    }

    var icon: String {
        isLoading ? "ellipsis" : isEstimate ? "point.topleft.down.to.point.bottomright.curvepath" : symbolName
    }
}

private extension AustralianScreen {
    func walking(_ walk: WalkLCDContent) {
        let warning = Color(hex: "#F44639")
        let accent = walk.isLate ? warning : walk.lineColor
        let timing = walk.isLate ? "⚠ " + walk.timing : walk.timing
        switch style {
        case .waratah, .mariyung:
            let ink = Self.waratahInk
            sydneyBoard()
            box(0, 0, 1000, 45, ink)
            box(105, 0, 12, height, accent)
            box(547, 0, 6, height, accent)
            dot(111, 80, 13, accent)
            dot(111, 80, 9, .white)
            symbol(walk.icon, at: 50, 108, size: 54, color: ink)
            text(walk.captionText, at: 141, 28, size: 20, width: 384, bold: true, anchor: .leading)
            text(walk.turnText, at: 141, 83, size: 45, width: 384, color: ink, anchor: .leading)
            text(walk.distanceText ?? "", at: 141, 135, size: 40, width: 384, color: ink, anchor: .leading)
            text("Time now  " + walk.clockText, at: 971, 26, size: 23, width: 284, anchor: .trailing)
            for (index, row) in [walk.destinationText, walk.minutesText, timing].enumerated() {
                text(row, at: 571, 69 + CGFloat(index) * 40, size: 32, width: 404,
                     color: index == 2 && walk.isLate ? warning : ink, anchor: .leading)
            }
        case .sydneyMetro:
            box(0, 0, width, height, .white)
            metroClock(walk.now)
            symbol(walk.icon, at: 145, 50, size: 57, color: Self.metroTeal)
            text(walk.cue, at: 210, 48, size: 48, width: 375, color: .black, anchor: .leading)
            box(606, 8, 5, 84, Self.metroTeal)
            text(walk.destinationText, at: 819, 27, size: 33, width: 385, color: .black)
            text([walk.minutesText, timing].joined(separator: "  "), at: 819, 72, size: 28, width: 385,
                 color: walk.isLate ? warning : .black)
        case .hcmt, .xtrapolis:
            symbol(walk.icon, at: 80, height * 0.5, size: 77)
            box(159, 17, 2, height - 34, .white)
            text(walk.cue, at: 527, 25, size: 36, width: 675, bold: true)
            tag(walk.destinationText, at: 527, height * 0.52, size: 49, width: 658, height: 60,
                background: accent, color: ink(on: accent), bold: xtrapolis)
            text(walk.minutesText + "  " + timing, at: 527, height - 21, size: 29, width: 660,
                 color: walk.isLate ? warning : .white)
        case .hcmtMap, .xtrapolisMap:
            let hasMap = walk.path != nil
            let x: CGFloat = hasMap ? (left ? 517 : 923) : 720
            let heading = walk.instructionText ?? walk.captionText
            symbol(walk.icon, at: x - 398, 63, size: 75)
            tag(walk.cue, at: x + 46, 40, size: 50, width: 753, height: 65,
                background: accent, color: ink(on: accent))
            text(heading, at: x + 46, 99, size: 33, width: 785)
            mapFooter(destination: "To " + walk.destinationText, detail: walk.minutesText, clock: walk.now, notice: timing)
        case .siemens:
            siemensMessage((walk.isLate ? "⚠ " : "") + walk.cue + "   " + walk.walkSummary, title: "Walk")
        case .comeng:
            comengStation(walk.cue, color: accent, message: (walk.isLate ? "⚠ " : "") + walk.walkSummary, title: "Walk")
        default: break
        }
    }
}
