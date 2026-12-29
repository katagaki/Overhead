import SwiftUI
import Backbone

extension AustralianScreen {
    static let metroPink = Color(hex: "#BF006E")
    static let metroTeal = Color(hex: "#008D96")
    static let waratahInk = Color(hex: "#242931")
    static let waratahYellow = Color(hex: "#FFFA45")

    func metroClock(_ date: Date) {
        box(0, 0, 76, height, Self.metroPink)
        let day = time(date, format: "EEE d")
        let number = Int(day.split(separator: " ").last ?? "") ?? 0
        let suffix = switch number {
        case 1, 21, 31: "st"
        case 2, 22: "nd"
        case 3, 23: "rd"
        default: "th"
        }
        text(day + suffix, at: 38, 15, size: 11, width: 70)
        text(time(date, format: "MMM yyyy"), at: 38, 27, size: 11, width: 70)
        text(time(date, format: "HH:mm"), at: 38, 71, size: 16, width: 70, bold: true)
    }

    func sydneyMetro(_ train: AustralianTrain, phase: LCDPhase, clock: LCDTimelineContext) {
        box(0, 0, width, height, .white)
        let page = clock.australianPage(3)
        if let status = train.status, page == 2 {
            text(status, at: width / 2, 50, size: 62, width: width - 30, color: .black)
            return
        }
        if let door = train.door, phase != .next, page == 1 {
            let here = opensHere(door)
            text(here ? "Doors open on this side" : "Doors open on the other side",
                 at: width / 2, 50, size: 78, width: width - 25, color: .black)
            return
        }
        metroClock(clock.date)
        let route = train.route
        let stops = route.calls
        let range = route.sydneyCallRange
        let count = range.count
        let first = range.lowerBound
        let pitch = (width - 216) / CGFloat(max(1, count - 1))
        let grey = Color(hex: "#8C969F")
        let teal = Self.metroTeal
        let y: CGFloat = 50
        func x(_ index: Double) -> CGFloat {
            let distance = CGFloat(index - Double(first)) * pitch
            return count == 1 ? 558 : left ? width - 70 - distance : 146 + distance
        }
        let firstX = x(Double(first))
        let finalX = x(Double(first + count - 1))
        let trainX = x(route.stopPosition)
        box(min(firstX, finalX), y - 5.2, abs(finalX - firstX), 10.4, teal)
        box(min(firstX, trainX), y - 5.2, abs(trainX - firstX), 10.4, grey)
        for index in range {
            let call = stops[index]
            let centre = x(Double(index))
            let station = route.stations[call]
            let change = train.interchanges.contains(call)
            let passed = Double(index) < route.stopPosition
            let color = passed ? grey : teal
            if change { dot(centre, y, 14, grey) }
            dot(centre, y, 9, passed && change ? .white : color)
            dot(centre, y, 7, passed ? grey : .white)
            let name = TrainLCDLanguage.en.name(station)
            let nameY: CGFloat = (index - first).isMultiple(of: 2) ? 75 : 22
            let limit = min(pitch * 2 - 4, min(centre - 76, width - centre) * 2 - 4)
            let size: CGFloat = count < 10 ? 19 : 15.5
            let badge: CGFloat = change ? 17 : 0
            let span = min(limit - badge, length(label(name, size: size)))
            text(name, at: centre - badge / 2, nameY, size: size, width: span, color: .black)
            if change {
                let badgeX = centre + span / 2 + 2
                dot(badgeX, nameY, 7.5, Color(hex: "#F58220"))
                text("T", at: badgeX, nameY, size: 11, width: 14, bold: true)
            }
        }
    }

    func sydneyBoard(car: Int? = nil) {
        box(0, 0, 1000, height, .white)
        guard style == .mariyung else { return }
        box(1000, 0, width - 1000, height, Color(hex: "#243846"))
        if let car {
            text("Car", at: 1052, 40, size: 30, width: 90, bold: true)
            text(String(car), at: 1052, 108, size: 78, width: 94, bold: true)
        } else {
            symbol("figure.walk", at: 1052, 87, size: 66)
        }
    }

    func sydneyTrains(_ train: AustralianTrain, phase: LCDPhase, clock: LCDTimelineContext, car: Int) {
        let ink = Self.waratahInk
        sydneyBoard(car: car)
        if let status = train.status, clock.australianPage(3) == 2 {
            box(113, 28, 130, 120, ink)
            symbol("person.wave.2.fill", at: 178, 88, size: 83)
            text(status, at: 280, 88, size: 60, width: 680, color: ink, bold: true, anchor: .leading)
            return
        }
        if phase == .dwelling {
            text(train.name, at: 500, 88, size: 95, width: 952, color: ink)
            return
        }
        let intercity = style == .mariyung
        let stops = train.remaining
        let pages = (stops.count + 2) / 3
        let changes = train.connections.map { TrainLCDLanguage.en.lineName($0) }
        let page = clock.australianPage(pages + (changes.isEmpty ? 0 : 1))
        let route = train.color
        let header: CGFloat = intercity ? 32 : 47
        let titleY: CGFloat = intercity ? 14 : 31
        let stationY: CGFloat = intercity ? 69 : 81
        let track: CGFloat = intercity ? 528 : 550
        box(0, 0, intercity ? 979 : 1000, header, ink)
        box(99, 0, 24, height, .white)
        box(105, 0, 12, height, route)
        dot(111, stationY, 13, route)
        dot(111, stationY, 9, .white)
        text("Next stop", at: 140, titleY, size: 18, width: 302, bold: true, anchor: .leading)
        let lines = train.name.lcdRows(after: 18)
        for (row, line) in lines.enumerated() {
            text(line, at: 140, stationY + CGFloat(row) * 48, size: 43, width: track - 163, color: ink, anchor: .leading)
        }
        let timeX: CGFloat = intercity ? 884 : 834
        text("Time now", at: timeX - 99, titleY, size: 18, width: 93, bold: true, anchor: .leading)
        text(time(clock.date, format: "HH:mm"), at: timeX, titleY - 1, size: 27, width: 92, anchor: .leading)
        if page < pages {
            let rows = stops.dropFirst(page * 3).prefix(3)
            let firstY: CGFloat = intercity ? 54 : 67
            let pitch: CGFloat = intercity ? 46 : 38
            let terminates = intercity && page == pages - 1 && train.endsAtTerminus
            let end = terminates ? firstY + CGFloat(rows.count - 1) * pitch : height
            box(track - 7, 0, 14, height, .white)
            box(track - 3, 0, 6, end, route)
            text("Stopping At", at: track + 17, titleY, size: 18, width: 159, bold: true, anchor: .leading)
            for (offset, stop) in rows.enumerated() {
                let y = firstY + CGFloat(offset) * pitch
                dot(track, y, 7, route)
                if !terminates || offset < rows.count - 1 { dot(track, y, 4.5, .white) }
                let minutes = train.minutesToStop(page * 3 + offset, at: clock.date)
                text(stop, at: track + 17, y, size: 30, width: minutes == nil ? 420 : 310, color: ink, anchor: .leading)
                if let minutes {
                    text("\(minutes) min", at: 978, y, size: 28, width: 104, color: ink, anchor: .trailing)
                }
            }
        } else {
            text("Change at " + train.name + " for", at: 552, 75, size: 26, width: 428,
                 color: ink, bold: true, anchor: .leading)
            let rows = AustralianTrain.list(Array(changes.prefix(3))).lcdRows(after: 31)
            for (i, row) in rows.enumerated() {
                text(row, at: 552, 108 + 32 * CGFloat(i), size: 26, width: 428, color: ink, bold: true, anchor: .leading)
            }
        }
    }
}

struct WaratahTicker: View {
    let title: String
    let message: String
    var start: Date = .init(timeIntervalSinceReferenceDate: 0)
    var walkClock: LCDTimelineContext?

    var body: some View {
        let font = UIFont(name: "ArialMT", size: 65) ?? .systemFont(ofSize: 65)
        if (message as NSString).size(withAttributes: [.font: font]).width <= 950 {
            screen(nil)
        } else {
            StripTimeline(clock: walkClock, scrolling: true, interval: 1 / 30) { clock in
                screen(clock)
            }
        }
    }

    private func screen(_ clock: LCDTimelineContext?) -> some View {
        AustralianPanel(style: .waratahClassic, orientation: .right) { panel in
            let yellow = AustralianScreen.waratahYellow
            panel.text(title, at: 500, 45, size: 65, width: 954, color: yellow)
            guard let clock else {
                panel.text(message, at: 500, 130, size: 65, width: 950, color: yellow)
                return
            }
            let elapsed = clock.date < start ? abs(clock.date.timeIntervalSinceReferenceDate) : clock.date.timeIntervalSince(start)
            if clock.reduceMotion {
                let pages = LCDTextPaging.pages([.init(text: message, style: 0)], width: 950) {
                    panel.length(panel.label($0.text, size: 65))
                }
                guard !pages.isEmpty else { return }
                let index = Int(elapsed / LCDTextPaging.pageSeconds) % pages.count
                panel.text(pages[index].map(\.text).joined(), at: 500, 130, size: 65, width: 950, color: yellow)
            } else {
                let row = panel.label(message, size: 65, color: yellow)
                let distance = panel.length(row) + 130
                let offset = CGFloat(elapsed * 122).truncatingRemainder(dividingBy: distance)
                for x in [24 - offset, 24 - offset + distance] where x < 1000 {
                    panel.context.draw(row, at: CGPoint(x: x, y: 130), anchor: .leading)
                }
            }
        }
    }
}
