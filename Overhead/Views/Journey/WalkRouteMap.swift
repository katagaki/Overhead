import SwiftUI
import MapKit
import Backbone

// MARK: - Route Map

/// The whole route over the streets, north up, with the part already walked dimmed.
struct WalkRouteMap: View {
    struct Palette {
        var route: Color
        var walked = Color(hex: "#A3ACB8")
        var casing = Color.white
        var end = Color(hex: "#111113")
        var endSymbol = Color.white
        var walker = Color(hex: "#0A7AFF")
        var lineWidth: CGFloat = 3
        var corner: CGFloat = 4
    }

    let path: WalkPath
    let progress: WalkGuide.Progress
    let palette: Palette
    let endsAtStation: Bool

    @ObservedObject private var maps = WalkMapStore.shared
    @Environment(\.colorScheme) private var colorScheme

    private static let inset: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let area = area(in: geo.size)
            ZStack {
                if let map = maps.image(of: area, size: geo.size, isDark: colorScheme == .dark) {
                    Image(uiImage: map).resizable()
                }
                routeCanvas(area)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: palette.corner))
    }

    /// Grows in steps when the rider strays, so one picture serves many positions.
    private func area(in size: CGSize) -> MKMapRect {
        let points = path.points.map(MKMapPoint.init)
        let minX = points.map(\.x).min() ?? 0, maxX = points.map(\.x).max() ?? 0
        let minY = points.map(\.y).min() ?? 0, maxY = points.map(\.y).max() ?? 0
        let narrowest = 100 * MKMapPointsPerMeterAtLatitude(path.points[0].latitude)
        let inner = CGSize(width: max(1, size.width - Self.inset * 2), height: max(1, size.height - Self.inset * 2))
        var scale = max(max(maxX - minX, narrowest) / inner.width, max(maxY - minY, narrowest) / inner.height)
        func rect() -> MKMapRect {
            MKMapRect(x: (minX + maxX) / 2 - size.width * scale / 2, y: (minY + maxY) / 2 - size.height * scale / 2,
                      width: size.width * scale, height: size.height * scale)
        }
        if let walker = progress.location.map(MKMapPoint.init) {
            for _ in 0..<20 where !rect().insetBy(dx: 8 * scale, dy: 8 * scale).contains(walker) { scale *= 1.3 }
        }
        return rect()
    }

    private func routeCanvas(_ area: MKMapRect) -> some View {
        Canvas { context, size in
            func place(_ point: WalkPoint) -> CGPoint {
                let point = MKMapPoint(point)
                return CGPoint(x: (point.x - area.minX) / area.width * size.width,
                               y: (point.y - area.minY) / area.height * size.height)
            }

            var line = Path()
            line.addLines(path.points.map(place))
            let walked = path.length > 0 ? progress.along / path.length : 0
            let style = StrokeStyle(lineWidth: palette.lineWidth, lineCap: .round, lineJoin: .round)
            let unit = palette.lineWidth / 3
            func dot(_ center: CGPoint, _ radius: CGFloat, _ color: Color) {
                let radius = radius * unit
                context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(color))
            }
            context.stroke(line, with: .color(palette.casing), style: StrokeStyle(lineWidth: palette.lineWidth + 2 * unit, lineCap: .round, lineJoin: .round))
            context.stroke(line, with: .color(palette.walked), style: style)
            context.stroke(line.trimmedPath(from: min(1, walked), to: 1), with: .color(palette.route), style: style)

            let end = place(path.points[path.points.count - 1])
            let symbol = context.resolve(Text(Image(systemName: endsAtStation ? "tram.fill" : "mappin"))
                .font(.system(size: 9 * unit, weight: .bold)).foregroundColor(palette.endSymbol))
            dot(end, 9, palette.casing)
            dot(end, 7.8, palette.end)
            context.draw(symbol, at: end)

            let here = place(progress.location ?? path.point(at: progress.along))
            if let course = progress.course {
                var arrow = Path()
                arrow.addLines([CGPoint(x: 0, y: -10), CGPoint(x: 4.5, y: -4), CGPoint(x: -4.5, y: -4)])
                arrow.closeSubpath()
                let turned = arrow.applying(CGAffineTransform(translationX: here.x, y: here.y)
                    .rotated(by: course * .pi / 180).scaledBy(x: unit, y: unit))
                context.fill(turned, with: .color(palette.walker))
            }
            dot(here, 5.5, palette.casing)
            dot(here, 4, palette.walker)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 1) {
                Image(systemName: "arrow.up")
                Text(verbatim: "N")
            }
            .font(.system(size: 8, weight: .bold))
            .opacity(0.6)
            .padding(4)
        }
    }
}

nonisolated private extension MKMapPoint {
    init(_ point: WalkPoint) {
        self.init(CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
    }
}

// MARK: - Loading Ahead

/// Loads the pictures of both walks while the app is open: the last walk often begins in PiP.
struct WalkMapPreloader: ViewModifier {
    @ObservedObject var guide: WalkGuide
    let style: TrainLCDStyle
    let journey: Journey
    let lineColor: Color

    private struct Request: Equatable {
        let style: TrainLCDStyle
        let toStation: WalkPath?
        let fromStation: WalkPath?
    }

    func body(content: Content) -> some View {
        content.task(id: Request(style: style, toStation: guide.toStationRoute?.path, fromStation: guide.fromStationRoute?.path)) {
            for walk in [guide.toStation, guide.fromStation].compactMap(\.self) {
                guard let route = guide.route(for: walk.kind) else { continue }
                let screen = WalkLCDStyledScreen(style: style, content: WalkLCDContent(
                    kind: walk.kind, journey: journey, lineColor: lineColor, language: .ja, now: .now, reduceMotion: true,
                    station: walk.station, place: walk.place, path: route.path, progress: .init(), isEstimate: route.isEstimate,
                    seconds: route.seconds, departure: walk.kind == .toStation ? guide.departure : nil))
                _ = ImageRenderer(content: screen.frame(width: 360)).cgImage
            }
        }
    }
}
