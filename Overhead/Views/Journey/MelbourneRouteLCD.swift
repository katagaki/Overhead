import SwiftUI
import Backbone

extension AustralianScreen {
    func melbourneMap(_ train: AustralianTrain, phase: LCDPhase, clock: LCDTimelineContext) {
        let local = phase == .approaching || clock.australianPage(2, seconds: 6) == 1
        let heading = melbourneHeading(phase)
        if local {
            nearbyStops(train, heading: heading, clock: clock)
        } else {
            overview(train, heading: heading)
        }
        let door = phase == .next ? nil : train.door
        mapFooter(destination: "To " + train.destination, detail: train.service, clock: clock.date,
                  notice: train.status, door: door, via: train.via)
    }

    func mapFooter(destination: String, detail: String, clock: Date, notice: String?,
                   door: PlatformGuide.DoorSide? = nil, via: String? = nil) {
        let y: CGFloat = xtrapolis ? 122 : 130
        let mid = y + 17
        let inset: CGFloat = xtrapolis ? 35 : 18
        box(inset, y, 1274 - inset, 1.4, .white)
        let size: CGFloat = xtrapolis ? 18 : 23
        let span = xtrapolis ? 197 : min(via == nil ? 400 : 269, length(label(destination, size: size)) + 4)
        text(destination, at: inset, mid, size: size, width: span, anchor: .leading)
        var detailX = inset + span + 25
        if let via {
            text((xtrapolis ? "Via " : "via ") + via, at: xtrapolis ? 555 : detailX, mid,
                 size: size, width: 175, anchor: .leading)
            if !xtrapolis { detailX += 181 }
        }
        let detailEnd: CGFloat = xtrapolis && via != nil ? 533 : 759
        text(detail, at: detailX, mid, size: size, width: detailEnd - detailX, anchor: .leading)
        if xtrapolis { box(773, y + 4, 1.3, 26, .white) }
        if let notice {
            text(notice, at: 1034, mid, size: 20, width: 471, bold: true)
        } else if let door {
            let here = opensHere(door)
            if xtrapolis {
                doors(at: 818, mid, size: 20)
                symbol(here ? "arrow.up" : "arrow.down", at: 849, mid, size: 21)
            }
            let message = here ? "Doors are opening this side of train" : "Doors are opening other side of train"
            text(message, at: xtrapolis ? 1068 : 1028, mid,
                 size: xtrapolis ? 18 : 16, width: 392)
        }
        melbourneTime(clock, x: 1282, y: y, width: 126, height: height - y - 7)
    }

    private func overview(_ train: AustralianTrain, heading: String) {
        let route = train.route
        let range = route.melbourneStationRange
        let first = range.lowerBound
        let last = range.upperBound - 1
        let pitch = min(xtrapolis ? 42 : 1273, 1273 / CGFloat(max(1, range.count - 1)))
        let origin: CGFloat = xtrapolis ? 30 : 19
        let y: CGFloat = xtrapolis ? 79 : 82
        let bar: CGFloat = xtrapolis ? 7 : 8
        func x(_ index: Double) -> CGFloat {
            let offset = pitch * CGFloat(index - Double(first))
            return left ? origin + 1273 - offset : origin + offset
        }
        func segment(_ start: Double, _ end: Double, _ color: Color) {
            let a = x(max(Double(first), start))
            let b = x(min(Double(last), end))
            box(min(a, b), y - bar / 2, abs(a - b), bar, color)
        }
        let start = Double(first)
        let end = Double(last)
        let progress = min(end, max(start, route.position))
        if train.bands.isEmpty {
            segment(start, end, train.color)
        } else {
            for (i, band) in train.bands.enumerated() {
                let a = max(start, Double(max(0, band.range.lowerBound - 1)))
                let b = min(end, Double(band.range.upperBound))
                guard a < b else { continue }
                segment(a, b, band.color)
                if i > 0, a > start { box(x(a) - 2, y - 7, 4, 14, .black) }
            }
        }
        let grey = Color(hex: "#666C78")
        segment(start, progress, xtrapolis ? grey : .black.opacity(0.58))
        let served = Set(route.calls)
        var skippedStart: Int?
        for index in range {
            let station = route.stations[index]
            let centre = x(Double(index))
            let skipped = !served.contains(index)
            let color = train.bands.first(where: { $0.range.contains(index) })?.color ?? train.color
            let passed = Double(index) < progress
            let track = passed ? (xtrapolis ? grey : color.opacity(0.42)) : color
            let joint = train.interchanges.contains(index)
            if skipped {
                if skippedStart == nil { skippedStart = index }
                if index == last || served.contains(index + 1) {
                    let middle = x(Double((skippedStart ?? index) + index) / 2)
                    let step: CGFloat = left ? -5 : 5
                    box(middle - 6, y - bar / 2, 12, bar, .black)
                    line([CGPoint(x: middle - step, y: y - 5), CGPoint(x: middle + step / 2, y: y),
                          CGPoint(x: middle - step, y: y + 5)], color: track, thickness: 4)
                    skippedStart = nil
                }
            } else if (joint || (xtrapolis && index == route.stations.count - 1)) && index != 0 {
                let capsule = Path(roundedRect: CGRect(x: centre - 5, y: y - 7, width: 10, height: 14), cornerRadius: 5)
                context.fill(capsule, with: .color(.white))
                context.stroke(capsule, with: .color(.black), lineWidth: 1.5)
            } else if index == 0 || index == route.stations.count - 1 {
                box(centre - 2.5, y - bar, 5, bar * 2, track)
            } else {
                box(centre - 2.5, y - bar, 5, bar, track)
            }
            let focus = index == route.focus
            let angle = Angle.degrees(xtrapolis ? -31 : -23)
            let font = min(xtrapolis ? 13 : 15, pitch * 0.36)
            let name = TrainLCDLanguage.en.name(station)
            let natural = length(label(name, size: font))
            let maximum = min((y - 20) / CGFloat(-sin(angle.radians)), (width - centre + 10) / CGFloat(cos(angle.radians)))
            let span = min(natural, maximum - 6)
            var layer = context
            layer.translateBy(x: centre - (xtrapolis ? 7 : 1), y: y - 16)
            layer.rotate(by: angle)
            if focus {
                layer.fill(Path(CGRect(x: -3, y: -font * 0.62, width: span + 6, height: font * 1.24)), with: .color(color))
            }
            let textColor: Color = focus ? stationInk(on: color) : skipped ? Color(white: 0.48) : .white
            layer.scaleBy(x: min(1, span / max(1, natural)), y: 1)
            layer.draw(label(name, size: font, color: textColor), at: .zero, anchor: .leading)
        }
        trainMarker(x(progress), y: y, radius: 5.5)
        let span = length(label(heading, size: 16)) + 19
        let centre = max(span / 2 + 4, min(width - span / 2 - 4, x(Double(route.focus))))
        tag(heading, at: centre, y + 25, size: 16, width: span, height: 22,
            background: .white, color: .black, pointer: -6)
    }

    private func trainMarker(_ centre: CGFloat, y: CGFloat, radius: CGFloat) {
        dot(centre, y, radius + 2, .black)
        dot(centre, y, radius, .white)
        dot(centre, y, radius * 0.68, .black)
    }

    private func nearbyStops(_ train: AustralianTrain, heading: String, clock: LCDTimelineContext) {
        let route = train.route
        let changes = train.connections
        let area: CGFloat = changes.isEmpty ? width : 938
        let y: CGFloat = 64
        let calls = Array(route.calls[route.callIndex...].prefix(4))
        let pitch = (area - 110) / CGFloat(calls.count)
        let color = train.color
        let origin = 55 + pitch / 2
        func x(_ slot: Int) -> CGFloat {
            let value = origin + CGFloat(slot) * pitch
            return left ? area - value : value
        }
        let railStart: CGFloat = 41
        let railEnd = area - 41
        let last = calls.last == route.stations.count - 1 && train.endsAtTerminus
        let upper = last && !left ? x(calls.count - 1) : railEnd
        let lower = last && left ? x(calls.count - 1) : railStart
        let trainX = x(0)
        box(lower, y - 8, upper - lower, 16, color)
        box(left ? trainX : lower, y - 8, left ? upper - trainX : trainX - lower, 16, .black.opacity(0.52))
        for i in 0..<3 {
            let gap = 6 + CGFloat(i) * 9
            if !left || !last { box(lower - gap, y - 8, 4, 16, color.opacity(left ? 1 : 0.5)) }
            if left || !last { box(upper + gap - 4, y - 8, 4, 16, color.opacity(left ? 0.5 : 1)) }
        }
        for (i, index) in calls.enumerated() {
            let centre = x(i)
            let top = i.isMultiple(of: 2)
            let name = TrainLCDLanguage.en.name(route.stations[index])
            let limit = pitch * 2 - 20
            if i == 0 {
                let size: CGFloat = 34
                let span = min(pitch + 86, length(label(name, size: size)) + 20)
                tag(name, at: centre, 26, size: size, width: span, height: 38, background: color, color: stationInk(on: color))
                let caption = min(pitch + 65, length(label(heading, size: 23)) + 25)
                tag(heading, at: centre, 101, size: 23, width: caption, height: 30,
                    background: .white, color: .black, pointer: -7)
                trainMarker(centre, y: y, radius: 9)
            } else {
                let safeWidth = min(limit, 2 * min(centre - 6, area - centre - 6), i == 1 ? pitch * 0.98 : limit)
                text(name, at: centre, top ? 30 : 101, size: 31, width: safeWidth)
                box(centre - 3, top ? y - 16 : y, 6, 16, color)
                if index - calls[i - 1] > 1 {
                    let middle = (centre + x(i - 1)) / 2
                    let step: CGFloat = left ? -8 : 8
                    line([CGPoint(x: middle - step, y: y - 10), CGPoint(x: middle, y: y),
                          CGPoint(x: middle - step, y: y + 10)], color: .black, thickness: 3)
                    text("Express", at: middle + (left ? -30 : 30), y, size: 12, width: 48, color: ink(on: color))
                }
            }
        }
        guard !changes.isEmpty else { return }
        let page = clock.australianPage((changes.count + 3) / 4)
        box(area, 8, 1.4, 115, .white)
        text("Change here for connections to:", at: area + 26, 18, size: 20, width: 442, anchor: .leading)
        for (i, change) in changes.dropFirst(page * 4).prefix(4).enumerated() {
            let row = 43 + CGFloat(i) * 23
            box(area + 26, row - 4, 42, 8, JourneyViewModel.lcdColor(change))
            text(TrainLCDLanguage.en.lineName(change), at: area + 80, row, size: 19, width: 406, anchor: .leading)
        }
    }
}
