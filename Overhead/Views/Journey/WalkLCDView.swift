import SwiftUI
import Backbone

// MARK: - Walk LCD View

/// Takes over from the train LCD while the rider is on foot, in the same style and shape.
struct WalkLCDView: View {
    @ObservedObject var guide: WalkGuide
    let style: TrainLCDStyle
    let journey: Journey
    let lineColor: Color
    let orientation: TrainLCDOrientation

    var body: some View {
        LCDTimeline(every: 1) { context in
            if let walk = guide.currentWalk {
                let screen = content(walk, context: context)
                WalkLCDStyledScreen(style: style, content: screen, orientation: orientation)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: screen.accessibilitySummary))
            }
        }
    }

    private func content(_ walk: JourneyWalk, context: LCDTimelineContext) -> WalkLCDContent {
        let route = guide.route(for: walk.kind)
        return WalkLCDContent(
            kind: walk.kind, journey: journey, lineColor: lineColor, language: context.language, now: context.date,
            reduceMotion: context.reduceMotion, station: walk.station, place: walk.place,
            route: route, progress: guide.progress.forDisplay(at: RailClock.real(context.date)),
            departure: walk.kind == .toStation ? guide.departure : nil)
    }
}

extension WalkLCDContent {
    var accessibilitySummary: String {
        let name = kind == .toStation ? station.localizedName : place.localizedName
        var parts = [String(localized: "Walk.To \(name)")]
        if isLate, let departure {
            let time = LCDClock.formatter.string(from: departure)
            parts.append(departure > now ? String(localized: "Walk.MayMissTrain \(time)")
                                         : String(localized: "Walk.DeparturePassed \(time)"))
        }
        guard !isLoading else { return parts.joined(separator: ". ") }
        if isEstimate {
            parts.append(String(localized: "Walk.NoDirections"))
            parts.append(remainingText)
        } else if let next {
            parts.append("\(WalkDistance.text(next.distance)): \(next.step.instruction)")
        } else {
            parts.append(remainingText)
        }
        parts.append(String(localized: "Candidate.Walk \(remainingMinutes)"))
        return parts.joined(separator: ". ")
    }
}

/// Picks the walking screen that belongs to a train LCD style.
struct WalkLCDStyledScreen: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent
    var orientation: TrainLCDOrientation = .left

    var body: some View {
        switch style {
        case .ledMatrix, .shinkansen, .tube, .find:
            WalkLCDStrip(style: style, content: content)
        case .sydneyMetro, .waratah, .waratahClassic, .mariyung, .hcmt, .hcmtMap, .xtrapolis, .xtrapolisMap, .siemens, .comeng:
            AustralianWalkLCD(style: style, content: content.showing(.en), orientation: orientation)
        case .kivotos, .neon, .galaxy:
            WalkLCDFictional(style: style, content: content, orientation: orientation)
        case .tokyoMetro, .hankyu, .mrt, .keisei, .keiseiWide:
            WalkLCDOperator(style: style, content: content)
        case .rinkai, .rinkaiClassic, .rinkai71000,
             .tsukubaExpress, .tsukubaExpressFullWidth, .tsukubaExpressClassic:
            WalkLCDRinkaiTsukuba(style: style, content: content)
        case .joban, .jobanRenewed, .yamanote, .yamanoteClassic, .keihinTohoku, .keihinTohokuNumbered:
            WalkLCDJR(style: style, content: content)
        }
    }
}

// MARK: - Frame

extension View {
    /// Lays a screen out at its design size and scales it to the width it is given.
    func walkLCDFrame(width: CGFloat, height: CGFloat) -> some View {
        GeometryReader { geo in
            self.frame(width: width, height: height)
                .scaleEffect(geo.size.width / width, anchor: .topLeading)
        }
        .aspectRatio(width / height, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }
}
