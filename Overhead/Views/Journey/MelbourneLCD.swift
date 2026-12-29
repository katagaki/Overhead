import SwiftUI
import Backbone

extension AustralianScreen {
    var xtrapolis: Bool { style == .xtrapolis || style == .xtrapolisMap }

    func melbourneHeading(_ phase: LCDPhase) -> String {
        switch phase {
        case .next: xtrapolis ? "Next station" : "Next Station"
        case .approaching: "Now arriving at"
        case .dwelling: "Now at"
        }
    }

    func stationInk(on color: Color) -> Color {
        if xtrapolis && context.environment.colorSchemeContrast != .increased {
            let rgb = color.resolve(in: context.environment)
            if min(rgb.red, rgb.green, rgb.blue) < 0.6 { return .white }
        }
        return ink(on: color)
    }

    func melbourneOverhead(_ train: AustralianTrain, phase: LCDPhase, clock: LCDTimelineContext) {
        let side = phase == .next ? nil : train.door
        let page = clock.australianPage(4)
        let arrival = phase == .approaching
        if let message = train.status, page == 3 {
            announcement(message)
            return
        }
        if phase != .next, page == 2, !train.connections.isEmpty {
            let lines = train.connections.prefix(4).map { TrainLCDLanguage.en.lineName($0) }
            announcement("Change here for " + AustralianTrain.list(lines) + " services")
            return
        }
        let area: CGFloat = side == nil ? 0 : xtrapolis ? 185 : 230
        let centre = (width + (side == .left ? area : -area)) / 2
        let space = width - area - 46
        let color = train.color
        if let side {
            let leftDoor = side == .left
            let divider = leftDoor ? area : width - area
            let inset: CGFloat = xtrapolis ? 3 : 9
            box(divider, inset, 1.6, height - 2 * inset, .white)
            let x = leftDoor ? 14.0 : divider + (xtrapolis ? 13 : 36)
            let top: CGFloat = xtrapolis ? 13 : 36
            text("Doors opening", at: x, top, size: 21, width: 149, bold: true, anchor: .leading)
            text("this side", at: x, top + (xtrapolis ? 29 : 22), size: 21, width: 149, bold: true, anchor: .leading)
            let doorX = x + (leftDoor ? 103 : 56)
            let mid: CGFloat = xtrapolis ? 103 : 105
            doors(at: doorX, mid, size: xtrapolis ? 47 : 44)
            let arrowX = doorX + (leftDoor ? -81 : 76)
            let step: CGFloat = leftDoor ? 1 : -1
            line([CGPoint(x: arrowX + step * 20, y: mid), CGPoint(x: arrowX - step * 20, y: mid)],
                 color: .white, thickness: 6)
            line([CGPoint(x: arrowX, y: mid - 21), CGPoint(x: arrowX - step * 21, y: mid),
                  CGPoint(x: arrowX, y: mid + 21)], color: .white, thickness: 6)
        }
        if !arrival && page == 1 {
            let title = train.destination
            let size: CGFloat = xtrapolis ? 56 : 51
            let span = length(label(title, size: size, bold: xtrapolis)) + 30
            tag(title, at: centre, xtrapolis ? 33 : 46, size: size, width: min(space, max(xtrapolis ? 0 : 582, span)),
                height: 65, background: color, color: stationInk(on: color), bold: xtrapolis)
            text(train.serviceDescription, at: centre, xtrapolis ? 110 : 112,
                 size: xtrapolis ? 36 : 44, width: space, bold: true)
            return
        }
        let heading = melbourneHeading(phase)
        if xtrapolis && phase == .next {
            text(heading, at: centre, 21, size: 46, width: space, bold: true)
        } else {
            let tab: (size: CGFloat, y: CGFloat, height: CGFloat) = switch (xtrapolis, side) {
            case (true, _): (31, 19, 38)
            case (false, nil): (21, 30, 28)
            default: (27, 21, 35)
            }
            let span = length(label(heading, size: tab.size)) + (xtrapolis ? 34 : 20)
            tag(heading, at: centre, tab.y, size: tab.size, width: span, height: tab.height,
                background: .white, color: .black, pointer: xtrapolis ? 10 : 6)
            if side == nil {
                melbourneTime(clock.date, x: xtrapolis ? 666 : 750, y: xtrapolis ? 0 : 12,
                              width: xtrapolis ? 182 : 135, height: xtrapolis ? 38 : 34)
            }
        }
        let plate: (size: CGFloat, y: CGFloat, height: CGFloat, padding: CGFloat) = switch (xtrapolis, side) {
        case (true, _): (54, 98, 85, 32)
        case (false, nil): (62, 100, 92, 150)
        default: (67, 94, 86, 50)
        }
        let natural = length(label(train.name, size: plate.size, bold: xtrapolis))
        let span = min(space, natural + plate.padding)
        tag(train.name, at: centre, plate.y, size: plate.size, width: span, height: plate.height,
            background: color, color: stationInk(on: color), bold: xtrapolis)
    }

    func melbourneTime(_ date: Date, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        let frame = CGRect(x: x, y: y, width: width, height: height)
        context.stroke(Path(frame), with: .color(.white), lineWidth: 1.4)
        text(time(date, format: xtrapolis ? "hh:mm a" : "h:mm a"), at: frame.midX, frame.midY,
             size: height * 0.72, width: width - 8)
    }

    func doors(at x: CGFloat, _ y: CGFloat, size: CGFloat) {
        for offset in [-0.5, 0.04] {
            let edge = x + CGFloat(offset) * size
            box(edge, y - size / 2, size * 0.46, size, .white)
            box(edge + size * 0.07, y - size * 0.4, size * 0.32, size * 0.42, .black)
        }
    }

    private func announcement(_ message: String) {
        symbol("info.circle.fill", at: width / 2 - 158, 26, size: 35)
        text("Announcement", at: width / 2 + 15, 26, size: 37, width: 510, bold: true)
        let rows = message.lcdRows(after: 41)
        for (i, row) in rows.enumerated() {
            text(row, at: 61, (rows.count == 1 ? 96 : 75) + CGFloat(i) * 41,
                 size: 35, width: width - 122, anchor: .leading)
        }
    }

    func melbourneStrip(_ train: AustralianTrain, phase: LCDPhase, clock: LCDTimelineContext) {
        let comeng = style == .comeng
        let page = clock.australianPage(4)
        let name = train.name
        let lines = train.connections.prefix(3).map { TrainLCDLanguage.en.lineName($0) }
        let connection = lines.isEmpty ? nil : AustralianTrain.list(lines)
        let notice = page == 3 ? train.status : nil
        if phase == .dwelling || (phase == .approaching && page != 0) || notice != nil {
            if comeng {
                let message: String
                if let notice {
                    message = notice
                } else if let connection, page != 1 {
                    message = "Change for services to: " + connection
                } else if page == 0 {
                    message = ""
                } else {
                    message = "To " + train.destination + " " + train.serviceDescription
                }
                comengStation(name, color: train.color, message: message)
            } else if let notice {
                siemensMessage(notice, title: "Now")
            } else if let connection, page == 2 {
                siemensMessage("Change for " + connection + " services", title: "Now")
            } else if phase == .approaching {
                siemensMessage("Arriving at " + name, title: "Now")
            } else {
                siemensMessage(name, title: "Now", color: train.color)
            }
        } else if page == 2 {
            if comeng {
                comengStation(train.destination, color: train.color, message: train.serviceDescription, title: "To")
            } else {
                siemensMessage(train.destination + " " + train.serviceDescription, title: "To")
            }
        } else {
            stripRoute(train, comeng: comeng)
        }
    }

    func comengStation(_ name: String, color: Color, message: String, title: String = "Now") {
        box(7, 5, 98, 66, Color(white: 0.06))
        text(title, at: title == "To" ? 43 : 56, 49, size: 27, width: 91, bold: true)
        let span = min(464, length(label(name, size: 42)) + 32)
        box(116, 6, span, 66, color)
        text(name, at: 116 + span / 2, 44, size: 42, width: span - 8, color: ink(on: color), bold: true)
        guard !message.isEmpty else { return }
        box(612, 6, 1, 90, Color(white: 0.35))
        let rows = message.lcdRows(after: 37)
        for (i, row) in rows.enumerated() {
            text(row, at: 626, 23 + CGFloat(i) * 31, size: 26, width: 549,
                 bold: true, anchor: .leading)
        }
    }

    func siemensMessage(_ message: String, title: String, color: Color? = nil) {
        let filled = title == "Now"
        box(0, 0, 123, height, .white)
        if !filled { box(2, 2, 119, height - 4, .black) }
        text(title, at: title == "To" ? 41 : 61, 66, size: 38, width: 114, color: filled ? .black : .white)
        if let color {
            let span = min(812, length(label(message, size: 76)) + 51)
            tag(message, at: 558, height / 2, size: 76, width: span, height: height,
                background: color, color: ink(on: color))
        } else {
            let rows = message.lcdRows(after: 42)
            let size: CGFloat = rows.count == 1 ? (message.count < 25 ? 76 : 60) : 47
            for (i, row) in rows.enumerated() {
                text(row, at: 558, (rows.count == 1 ? 53 : 27) + CGFloat(i) * 49, size: size, width: 827)
            }
        }
        hearingLoop(at: 1035, 40, size: 74)
    }

    private func hearingLoop(at x: CGFloat, _ y: CGFloat, size: CGFloat) {
        box(x - size / 2, y - size / 2, size, size, Color(hex: "#45338A"))
        symbol("ear", at: x, y, size: size * 0.76)
        for sign: CGFloat in [-1, 1] {
            line([CGPoint(x: x + sign * size * 0.27, y: y - sign * size * 0.27),
                  CGPoint(x: x + sign * size * 0.48, y: y - sign * size * 0.48)], color: .white, thickness: size / 13)
        }
    }

    private func stripRoute(_ train: AustralianTrain, comeng: Bool) {
        let route = train.route
        let indices = comeng ? Array(route.calls[route.callIndex...].prefix(7)) : Array(route.upcomingStations(limit: 4))
        guard let first = indices.first, let next = indices.firstIndex(of: route.focus) else { return }
        let remaining = comeng ? route.calls.count - route.callIndex : route.stations.count - first
        let showDestination = remaining > indices.count || !train.endsAtTerminus
        let express = comeng && route.skipsBeforeCall > 0
        let anchor: CGFloat = comeng ? (express ? 257 : 138) : 206
        let end: CGFloat = comeng ? 1079 : 924
        let pitch = comeng && showDestination && indices.count == 7 ? 128 :
            (end - anchor) / CGFloat(max(1, indices.count - (showDestination ? 0 : 1)))
        let destination = "To " + train.destination
        let destinationSize: CGFloat = comeng ? 18 : 24
        let sharesRow = indices.count.isMultiple(of: 2) == comeng
        let available = sharesRow ? pitch - 5 : pitch * 1.6
        let destinationWidth = min(available, (width - end) * 2 - 5, length(label(destination, size: destinationSize)))
        let color = train.color
        let y = height / 2
        let bar: CGFloat = comeng ? 11 : 10
        func x(_ value: CGFloat) -> CGFloat { left ? width - value : value }
        let progress = comeng ? 1 + route.stopPosition - Double(route.callIndex) : max(0, 1 + route.position - Double(first))
        let marker = min(anchor, 54 + (anchor - 54) * progress)
        let tail = indices.count == 1 && !showDestination ? anchor : end
        func track(_ start: CGFloat, _ finish: CGFloat, _ opacity: Double = 1) {
            box(min(x(start), x(finish)), y - bar / 2, finish - start, bar, color.opacity(opacity))
        }
        track(42, marker, 0.45)
        track(23, 29, 0.45)
        track(32, 38, 0.45)
        if remaining > indices.count {
            let gap = end - (comeng ? 24 : 84)
            track(marker, gap - 12)
            for offset in [-8, 2, 12] { track(gap + CGFloat(offset), gap + CGFloat(offset) + 5) }
            track(gap + 21, tail)
        } else {
            track(marker, tail)
        }
        box(x(tail) - 3, y - bar, 6, bar * 2, color)
        for (slot, index) in indices.enumerated() {
            let absolute = anchor + CGFloat(slot) * pitch
            let point = x(absolute)
            let top = slot.isMultiple(of: 2)
            let nameY: CGFloat = top ? (comeng ? 20 : 17) : height - (comeng ? 21 : 20)
            let skip = !route.calls.contains(index)
            let name = TrainLCDLanguage.en.name(route.stations[index])
            let font: CGFloat = comeng ? 23 : slot == 0 ? 34 : 30
            var limit = min(2 * min(point, width - point) - 12, 2 * pitch - 12)
            if abs(slot - next) == 1 { limit = min(limit, 2 * pitch - 68) }
            if showDestination && top != comeng {
                limit = min(limit, 2 * (end - absolute) - destinationWidth - 10)
            }
            if skip {
                if slot == 0 || route.calls.contains(index - 1) {
                    let count = indices[slot...].prefix { !route.calls.contains($0) }.count
                    let middle = x(absolute + CGFloat(count - 1) * pitch / 2)
                    let dx: CGFloat = left ? -9 : 9
                    box(middle - 10, y - 6, 20, 12, .black)
                    line([CGPoint(x: middle - dx, y: y - 10), CGPoint(x: middle + dx / 3, y: y),
                          CGPoint(x: middle - dx, y: y + 10)], color: color, thickness: 5)
                }
            } else {
                box(point - 3, top ? y - 12 : y, 6, 12, color)
            }
            if slot == next && !comeng {
                let span = min(limit, length(label(name, size: 33)) + 15)
                tag(name, at: point, top ? 19 : height - 20, size: 33, width: span, height: 38,
                    background: color, color: ink(on: color))
            } else {
                text(name, at: point, nameY, size: font, width: limit, bold: comeng)
            }
        }
        dot(x(marker), y, 10, .black)
        dot(x(marker), y, 8.4, .white)
        dot(x(marker), y, 5.6, .black)
        let below = next.isMultiple(of: 2)
        tag("Next", at: x(anchor + CGFloat(next) * pitch), below ? height - (comeng ? 22 : 17) : 20,
            size: comeng ? 19 : 24, width: comeng ? 55 : 58, height: comeng ? 24 : 28,
            background: .white, color: .black, pointer: below ? -5 : 5)
        if showDestination {
            text(destination, at: x(end), comeng ? height - 21 : 18,
                 size: destinationSize, width: destinationWidth)
        }
    }
}
