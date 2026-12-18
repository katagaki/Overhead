import SwiftUI
import Backbone

/// Geographic STARiS panel beside the silver station card. Coordinates are
/// display points on the 360 × 202.5 schematic, indexed by station number.
/// Only draw a geographic panel for a recognisable run on one of the trunks.
struct MRTNetworkMap: View {
    private struct Stop {
        let point: CGPoint
        let connections: [Color]
        let served: Bool
    }

    private let stops: [Stop]
    private let originPoint: CGPoint
    private let destinationPoint: CGPoint
    private let origin: Station
    private let destination: Station
    private let language: TrainLCDLanguage
    private let northSouth: Bool
    private let color: Color
    private let title: String
    private let destinationCode: String
    private let originCode: String

    // The NS6 number is unused. NS12 is present only on newer diagrams.
    // Shared points keep the two routes joined in either direction.
    private static let jurongEast = (114, 121)
    private static let cityHall = (217, 155)
    private static let rafflesPlace = (220, 163)
    private static let ns: [Int: CGPoint] = coordinates([
        jurongEast,(123,107),(123,95),(117,80),(121,59),(0,0),(121,44),(131,39),(143,32),
        (160,26),(186,17),(193,24),(197,38),(191,60),(203,72),(214,96),(210,107),(209,117),
        (210,128),(207,136),(202,142),(197,151),(203,155),(210,156),cityHall,rafflesPlace,
        (216,171),(222,179)
    ])
    private static let ew: [Int: CGPoint] = coordinates([
        (300,86),(294,102),(306,118),(306,126),(296,132),(274,136),(259,139),(248,140),
        (242,141),(234,145),(228,148),(222,151),cityHall,rafflesPlace,(204,173),(192,169),
        (181,165),(171,162),(161,153),(151,150),(144,146),(136,144),(128,134),jurongEast,
        (100,114),(86,118),(75,126),(64,135),(49,141),(38,139),(31,133),(25,127),(21,122)
    ])

    private static func coordinates(_ points: [(Int, Int)]) -> [Int: CGPoint] {
        Dictionary(uniqueKeysWithValues: points.enumerated().map { index, xy in
            (index + 1, CGPoint(x: xy.0, y: xy.1))
        })
    }

    init?(line: [Station], service: [Station], language: TrainLCDLanguage, title: String,
          plates: (Station) -> [MRTLCDView.ArrivalCode]) {
        guard let first = service.first, let last = service.last, first.id != last.id else { return nil }
        guard line.count >= 4, line.count <= 33 else { return nil }
        let badges = line.map(plates)
        let labels = badges.map { $0.map(\.code) }
        guard let prefix = ["NS", "EW"].first(where: { key in
            labels.allSatisfy { $0.contains { $0.hasPrefix(key) } }
        }) else { return nil }
        let isNS = prefix == "NS"
        let points = isNS ? Self.ns : Self.ew
        let trunk = labels.compactMap { $0.first { $0.hasPrefix(prefix) } }
        let numbers = trunk.compactMap { Int($0.dropFirst(2)) }
        let served = Set(service.map(\.id))
        guard numbers.count == line.count,
              numbers.allSatisfy({ points[$0] != nil && (!isNS || $0 != 6) }),
              Set(numbers).count == numbers.count,
              numbers == numbers.sorted() || numbers == numbers.sorted(by: >),
              served.isSubset(of: Set(line.map(\.id))),
              let start = line.firstIndex(where: { $0.id == first.id }),
              let end = line.firstIndex(where: { $0.id == last.id }) else { return nil }
        guard let originPoint = points[numbers[start]], let destinationPoint = points[numbers[end]] else { return nil }
        self.originPoint = originPoint
        self.destinationPoint = destinationPoint
        self.stops = line.indices.compactMap { i in
            guard let point = points[numbers[i]] else { return nil }
            let connections = badges[i].filter { !$0.code.hasPrefix(prefix) }.map(\.color)
            return Stop(point: point, connections: connections, served: served.contains(line[i].id))
        }
        northSouth = isNS
        origin = first
        destination = last
        destinationCode = trunk[end]
        originCode = trunk[start]
        self.language = language
        self.title = title
        color = Color(hex: isNS ? "#EF4059" : "#009B57")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                drawGeography(&ctx)
                guard let first = stops.firstIndex(where: \.served),
                      let last = stops.lastIndex(where: \.served) else { return }
                // Keep the track geometry through stops the train bypasses.
                let line = Self.curve(stops[first...last].map(\.point))
                let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                ctx.drawLayer { glow in
                    glow.addFilter(.blur(radius: 2.2))
                    glow.stroke(line, with: .color(.white.opacity(0.95)), lineWidth: 8)
                }
                ctx.stroke(line, with: .color(color), style: style)
                let calls = stops.filter(\.served)
                for (i, stop) in calls.enumerated() {
                    // Keep the outer rings separate through the downtown bends.
                    var radius: CGFloat = 4.5
                    for j in [i - 1, i + 1] where calls.indices.contains(j) {
                        let other = calls[j].point
                        let distance = hypot(other.x - stop.point.x, other.y - stop.point.y)
                        radius = min(radius, distance / 2)
                    }
                    drawStation(&ctx, at: stop.point, connections: stop.connections, radius: radius)
                }
                let legendX: CGFloat = northSouth ? 239 : 230
                for i in 0...1 {
                    let y: CGFloat = (northSouth ? 60 : 39) + CGFloat(i) * 10
                    var sample = Path()
                    sample.move(to: CGPoint(x: legendX - 10, y: y))
                    sample.addLine(to: CGPoint(x: legendX + 11, y: y))
                    ctx.stroke(sample, with: .color(color), style: style)
                    // The key shows two stations on each sample track.
                    for side: CGFloat in [-1, 1] {
                        let rim = side < 0 ? color : Color(hex: northSouth ? "#009B57" : "#EF4059")
                        drawStation(&ctx, at: CGPoint(x: legendX + 4 * side, y: y),
                                    connections: i == 0 ? [rim] : [], radius: 3.5)
                    }
                    let label = i == 0 ? "INTERCHANGE STATIONS" : "NON-INTERCHANGE STATIONS"
                    ctx.draw(Text(verbatim: label).font(LCDFont.latin(size: 4.2, weight: .bold))
                        .foregroundColor(Self.yellow), at: CGPoint(x: legendX + 13, y: y), anchor: .leading)
                }
            }
            // On a northbound NS train the destination sits directly under
            // Jurong East, leaving room for the Marina South Pier origin.
            let endsAtJurong = northSouth && destinationCode == "NS1"
            let right = originPoint.x < 91 || originPoint.y > 160
            let width = min(105, right ? 350 - originPoint.x : originPoint.x - 10)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: originCode)
                    .font(LCDFont.badge(size: 5, weight: .bold))
                Text(verbatim: language.name(origin).uppercased())
                    .font(LCDFont.latin(size: 7.2, weight: .bold))
            }
                .foregroundStyle(Self.yellow)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: width, height: 10, alignment: right ? .leading : .trailing)
                .position(x: originPoint.x + (right ? 1 : -1) * (5 + width / 2),
                          y: originPoint.y - (originPoint.x < 91 ? 14 : 0))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title.uppercased())
                    .font(LCDFont.latin(size: 8.5, weight: .bold))
                    .foregroundStyle(Self.yellow)
                    .padding(.leading, endsAtJurong ? 38 : 27)
                HStack(alignment: .center, spacing: 3) {
                    LCDMapLabel(text: destinationCode, font: LCDFont.badge(size: 8, weight: .bold),
                                color: .white, anchor: .trailing)
                        .frame(width: 19, height: 11)
                    LCDMapLabel(text: language.name(destination).uppercased(),
                                font: LCDFont.latin(size: 17, weight: .bold), color: .white, anchor: .leading)
                        .frame(height: 20)
                }
            }
            .frame(width: endsAtJurong ? 134 : 172, alignment: .leading)
            .offset(x: endsAtJurong ? destinationPoint.x - 68 : 14,
                    y: endsAtJurong ? destinationPoint.y + 11 : 163)
        }
        .background(Color(hex: "#454E6D"))
        .clipped()
    }

    private static let yellow = Color(hex: "#F2E866")

    private func drawStation(_ ctx: inout GraphicsContext, at point: CGPoint,
                             connections: [Color], radius: CGFloat) {
        let interchange = !connections.isEmpty
        // Jurong East has a green EW rim outside the red NS ring. Share
        // the outer rim between connecting lines at a three-line station.
        for (index, tint) in connections.enumerated() {
            let sweep = 360.0 / Double(connections.count)
            var rim = Path()
            rim.addArc(center: point, radius: radius * 0.84,
                       startAngle: .degrees(Double(index) * sweep - 90),
                       endAngle: .degrees(Double(index + 1) * sweep - 90), clockwise: false)
            ctx.stroke(rim, with: .color(tint), lineWidth: radius * 0.32)
        }
        let r: CGFloat = interchange ? radius * 0.52 : 1.25
        let shape = Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
        ctx.fill(shape, with: .color(.white))
        ctx.stroke(shape, with: .color(color), lineWidth: interchange ? radius * 0.36 : 0.9)
    }

    private static func curve(_ points: [CGPoint]) -> Path {
        var line = Path()
        guard let first = points.first else { return line }
        line.move(to: first)
        for i in points.indices.dropFirst() {
            let a = points[max(0, i - 2)], b = points[i - 1], c = points[i]
            let d = points[min(points.count - 1, i + 1)]
            line.addCurve(to: c, control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                          control2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6))
        }
        return line
    }

    private func drawGeography(_ ctx: inout GraphicsContext) {
        let land = Color(hex: "#586283")
        // Coast, southern islands and central reservoirs are a subdued
        // background, separate from the service and interchange symbols.
        func area(_ vertices: [(Int, Int)], _ color: Color) {
            var shape = Self.curve(vertices.map { CGPoint(x: $0.0, y: $0.1) })
            shape.closeSubpath()
            ctx.fill(shape, with: .color(color))
        }
        area([(1,164),(11,140),(18,122),(20,110),(25,101),(30,100),(32,94),
              (40,79),(44,75),(46,57),(50,60),(53,55),(50,51),(56,40),
              (64,43),(60,38),(75,32),(85,22),(95,18),(102,23),(105,18),
              (114,28),(134,26),(154,13),(172,10),(188,5),(201,14),(211,14),
              (213,21),(219,18),(216,28),(225,31),(219,44),(230,41),(239,47),
              (246,46),(251,52),(262,45),(270,45),(277,59),(293,66),(307,79),
              (318,76),(328,83),(339,71),(354,68),(359,96),(346,119),(332,134),
              (301,143),(267,153),(240,163),(229,172),(221,166),(213,175),
              (209,169),(203,172),(192,165),(187,170),(173,164),(167,158),
              (157,154),(151,160),(140,153),(133,157),(122,150),(115,143),
              (108,138),(103,147),(97,150),(90,146),(82,146),(78,153),
              (74,149),(73,159),(67,158),(60,149),(57,150),(59,161),
              (54,163),(50,153),(48,165),(38,156),(32,149),(29,153),
              (35,160),(31,162),(24,154),(33,172),(14,187),(22,203),(3,203)], land)
        // The port has straight quay walls, unlike the curved northern coast.
        var port = Path()
        port.addLines([(44,203),(37,187),(46,178),(66,166),(77,162),(64,176),
                       (68,180),(78,171),(86,179),(89,176),(80,166),(83,162),
                       (98,169),(101,177),(115,181),(111,186),(102,183),(99,188),
                       (107,193),(100,198),(83,184),(78,188),(88,197),(76,202),
                       (68,187),(61,185),(64,191),(70,194),(69,203)]
            .map { CGPoint(x: $0.0, y: $0.1) })
        port.closeSubpath()
        ctx.fill(port, with: .color(land))
        area([(125,171),(130,168),(142,176),(146,172),(154,176),(143,182)], land)
        area([(154,184),(164,180),(178,188),(187,195),(181,197),(168,191)], land)
        area([(281,43),(288,39),(306,47),(317,49),(337,45),(339,53),(324,56),
              (313,61),(309,65),(302,57),(293,55),(294,51)], land)
        let water = Color(hex: "#454E6D")
        area([(20,105),(26,111),(33,114),(39,122),(33,121),(30,117),(26,118)], water)
        area([(36,88),(42,77),(54,78),(58,81),(51,81),(48,87),(44,85)], water)
        area([(49,56),(55,58),(58,53),(60,61),(63,65),(57,65),(59,70),(53,69)], water)
        area([(88,55),(92,49),(100,52),(108,44),(112,36),(109,48),(104,53),
              (112,60),(104,58),(101,67),(94,72),(99,65),(99,56),(93,53)], water)
        area([(146,66),(153,64),(160,58),(154,54),(158,51),(165,57),(163,51),
              (169,55),(173,50),(177,60),(174,65),(168,63),(163,70),(160,65),
              (154,69),(155,75),(151,70),(147,76),(149,69)], water)
        area([(149,101),(155,96),(156,88),(161,86),(165,92),(170,92),(175,87),
              (180,90),(183,85),(191,90),(186,95),(181,91),(175,98),(170,95),
              (164,101),(161,100),(157,105),(158,98)], water)
        area([(178,113),(186,112),(191,109),(193,113),(200,108),(197,116),
              (190,115),(185,118)], water)
        let ink = Color(hex: "#292F49").opacity(0.54)
        for path in [Self.ns, Self.ew] {
            let points = path.keys.sorted().compactMap { path[$0] }.filter { $0 != .zero }
            ctx.stroke(Self.curve(points), with: .color(ink), lineWidth: 1.6)
        }
        for branch in [[(187,191),(203,175),(217,155),(228,127),(231,111),(248,94),
                        (249,73),(258,57),(268,62),(275,71),(263,78),(249,73)],
                       [(117,80),(128,84),(136,106),(149,115),(172,125),(202,142),(217,155)],
                       [(117,80),(131,83),(139,84),(142,80),(138,74),(133,77),(131,83)],
                       [(217,155),(236,132),(251,120),(266,118),(287,122),(287,104),
                        (294,102),(308,98),(317,118),(327,119),(335,101)],
                       [(307,126),(317,118)],
                       [(236,132),(242,142),(230,152),(217,155)]] {
            ctx.stroke(Self.curve(branch.map { CGPoint(x: $0.0, y: $0.1) }), with: .color(ink), lineWidth: 1.6)
        }
    }
}
