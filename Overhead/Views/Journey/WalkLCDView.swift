import SwiftUI
import Backbone

// MARK: - Walk LCD View

/// Takes over from the train LCD while the rider is on foot, in the same style and shape.
struct WalkLCDView: View {
    @ObservedObject var guide: WalkGuide
    let style: TrainLCDStyle
    let journey: Journey
    let lineColor: Color

    var body: some View {
        LCDTimeline(every: 1) { context in
            if let walk = guide.currentWalk {
                WalkLCDStyledScreen(style: style, content: content(walk, context: context))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private func content(_ walk: JourneyWalk, context: LCDTimelineContext) -> WalkLCDContent {
        let route = guide.route(for: walk.kind)
        return WalkLCDContent(
            kind: walk.kind, journey: journey, lineColor: lineColor, language: context.language, now: context.date,
            reduceMotion: context.reduceMotion, station: walk.station, place: walk.place,
            path: route?.path, progress: guide.progress, isEstimate: route?.isEstimate ?? false,
            seconds: route?.seconds ?? Double(walk.seconds),
            departure: walk.kind == .toStation ? guide.departure : nil)
    }

    private var accessibilitySummary: Text {
        guard let walk = guide.currentWalk else { return Text(verbatim: "") }
        let name = walk.kind == .toStation ? walk.station.localizedName : walk.place.localizedName
        guard let route = guide.route(for: walk.kind) else { return Text("Walk.To \(name)") }
        let minutes = max(1, Int((guide.remainingSeconds(route) / 60).rounded(.up)))
        let summary = String(localized: "Walk.To \(name)") + ". " + String(localized: "Candidate.Walk \(minutes)")
        guard !route.isEstimate, let next = route.path.nextTurn(after: guide.progress.along) else { return Text(verbatim: summary) }
        return Text(verbatim: "\(summary). \(WalkDistance.text(next.distance)): \(next.step.instruction)")
    }
}

/// Picks the walking screen that belongs to a train LCD style.
struct WalkLCDStyledScreen: View {
    let style: TrainLCDStyle
    let content: WalkLCDContent

    var body: some View {
        switch style {
        case .ledMatrix, .shinkansen, .tube, .find:
            WalkLCDStrip(style: style, content: content)
        case .kivotos, .neon, .galaxy:
            WalkLCDFictional(style: style, content: content)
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
