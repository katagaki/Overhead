import SwiftUI
import CoreText
import Backbone

// MARK: - FIND LCD View

/// R160 FIND. The LCD carries service information, the LED strip shows stops.
struct FindLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private static let designWidth: CGFloat = 720
    private static let designHeight: CGFloat = 114
    private static let amber = Color(hex: "#FF9F2C")
    private static let red = Color(hex: "#FF244B")

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Self.panel(serviceScreen) { width in
            strip(pixelScale: width * displayScale / Self.designWidth)
        }
    }

    private static func panel<Strip: View>(_ serviceScreen: some View, strip: @escaping (CGFloat) -> Strip) -> some View {
        GeometryReader { geo in
            HStack(spacing: 8) {
                serviceScreen
                    .frame(width: 122, height: 92)
                    .padding(.bottom, 6)
                strip(geo.size.width)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(width: Self.designWidth, height: Self.designHeight)
            .background(Color(hex: "#09090C"))
            .scaleEffect(geo.size.width / Self.designWidth, anchor: .topLeading)
        }
        .aspectRatio(Self.designWidth / Self.designHeight, contentMode: .fit)
        .modifier(LCDScreenClip())
        .modifier(LCDBezel())
    }

    static func walk(_ content: WalkLCDContent) -> some View {
        let message = WalkStripMessage(content)
        let page = Int(content.now.timeIntervalSinceReferenceDate / (content.reduceMotion ? 8 : 4))
        let screen = VStack(alignment: .leading, spacing: 0) {
            LCDMapLabel(text: message.minutes, font: LCDFont.latin(size: 25, weight: .bold),
                        color: Color(hex: "#DDEEFF"), anchor: .leading)
            if let time = message.time {
                HStack(spacing: 3) {
                    if message.late {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 16, weight: .bold)).foregroundStyle(red)
                    }
                    LCDMapLabel(text: time, font: LCDFont.latin(size: 20),
                                color: message.late ? red : Color(hex: "#DDEEFF"), anchor: .leading)
                }
            }
            HStack(spacing: 2) {
                LCDMapLabel(text: content.isLoading ? "" : content.language.walkLabel, font: LCDFont.latin(size: 18),
                            color: Color(hex: "#DDEEFF"), anchor: .leading)
                content.stationBadge(size: 36)
            }
            .frame(height: 38)
        }
        .padding([.horizontal, .bottom], 5)
        .background(Color(hex: "#202126"))
        return panel(screen) { _ in
            Canvas { ctx, _ in
                var lens = Path()
                lens.addLines([CGPoint(x: 2, y: 3), CGPoint(x: 293, y: 3), CGPoint(x: 293, y: 76),
                               CGPoint(x: 281, y: 88), CGPoint(x: 2, y: 88)])
                lens.closeSubpath()
                ctx.fill(lens, with: .color(Color(hex: "#18181C")))
                ctx.stroke(lens, with: .color(red), lineWidth: 2)
                var arrow = Path()
                for (y, row) in message.arrow.enumerated() {
                    for x in 0..<16 where row & (0x8000 >> x) != 0 {
                        arrow.addEllipse(in: CGRect(x: 10 + CGFloat(x) * 4, y: 14 + CGFloat(y) * 4, width: 3.7, height: 3.7))
                    }
                }
                ctx.fill(arrow, with: .color(amber))
                func row(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, scale: CGFloat, color: Color) {
                    ctx.drawLayer { line in
                        line.translateBy(x: x, y: y)
                        if let lamps = cachedRow(text) {
                            line.scaleBy(x: min(scale, width / max(1, lamps.advance)), y: scale)
                            line.fill(lamps.path, with: .color(color))
                        } else {
                            let label = line.resolve(Text(verbatim: text).font(.custom("OvertrainPixel12-Regular", fixedSize: 12)).foregroundColor(color))
                            let natural = label.measure(in: CGSize(width: 10000, height: 16))
                            line.scaleBy(x: min(scale, width / max(1, natural.width)), y: scale)
                            line.draw(label, at: .zero, anchor: .leading)
                        }
                    }
                }
                row(message.distance, x: 86, y: 32, width: 197, scale: 4, color: amber)
                row(message.turn, x: 86, y: message.distance.isEmpty ? 45 : 66, width: 197, scale: 2.6, color: amber)
                let names = LCDTextPaging.pages([.init(text: message.destination, style: 0)], width: 128) {
                    CGFloat($0.text.reduce(0) { $0 + ($1.isASCII ? 7 : 12) })
                }
                let name = names.isEmpty ? message.destination : names[abs(page % names.count)].map(\.text).joined()
                row(name, x: 310, y: 31, width: 256, scale: 3.2, color: amber)
                let detail = if let departure = content.departure, departure > content.now, let status = message.countdown {
                    "Dep. " + status
                } else {
                    message.countdown ?? content.captionText
                }
                row(detail, x: 310, y: 66, width: 256, scale: 2.6, color: message.late ? red : Color(hex: "#58AE32"))
                var rail = Path()
                rail.addLines([CGPoint(x: 10, y: 88), CGPoint(x: 18, y: 95), CGPoint(x: 292, y: 95), CGPoint(x: 300, y: 87)])
                rail.addLines([CGPoint(x: 292, y: 95), CGPoint(x: 546, y: 95), CGPoint(x: 556, y: 85), CGPoint(x: 565, y: 85)])
                ctx.stroke(rail, with: .color(.gray), lineWidth: 1.9)
            }
        }
    }

    @MainActor private static var rowCache: [String: LampGlyph] = [:]

    private static func cachedRow(_ text: String) -> LampGlyph? {
        if let row = rowCache[text] { return row }
        guard let row = lampRow(text) else { return nil }
        if rowCache.count >= 48 { rowCache.removeAll(keepingCapacity: true) }
        rowCache[text] = row
        return row
    }

    private var serviceScreen: some View {
        let name = TrainLCDLanguage.en.lineName(journey.line)
        let via = name.range(of: " via ", options: .caseInsensitive)
        let service = via.map { String(name[..<$0.lowerBound]) } ?? name
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: service)
                .font(LCDFont.latin(size: 16))
                .frame(height: 19)
                .padding(.bottom, 1)
            Text(verbatim: journey.lcdNextChange(state).map { "Change at " + TrainLCDLanguage.en.name($0) }
                ?? TrainLCDLanguage.en.destinationName(journey))
            if let via {
                let route = name[via.upperBound...]
                Text(verbatim: route.hasSuffix(" Lcl") || route.hasSuffix(" Exp") ? String(route) : "via " + route)
            } else if !service.hasSuffix(journey.service.trainType.displayNameEn) {
                Text(verbatim: journey.service.trainType.displayNameEn)
            }
            Spacer(minLength: 0)
            Text(verbatim: String((journey.line.lineSymbol.isEmpty ? journey.line.nameEn : journey.line.lineSymbol).prefix(3)))
                .font(LCDFont.badge(size: 31, weight: .bold))
                .foregroundStyle(bulletInk)
                .frame(width: 40, height: 40)
                .padding(3)
                .background(lineColor, in: Circle())
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.22)
        .font(LCDFont.latin(size: 9))
        .foregroundStyle(Color(hex: "#DDEEFF"))
        // The R160 service title sits against the top edge. Leave the
        // side and bottom margins around the route bullet.
        .padding([.horizontal, .bottom], 5)
        .background(Color(hex: "#202126"))
    }

    private var bulletInk: Color {
        var brightness: CGFloat = 0
        UIColor(lineColor).getWhite(&brightness, alpha: nil)
        return brightness > 0.6 ? .black : .white
    }

    // R160 stop modules use specific short forms. Keep suffixes on other
    // stations such as 63 Dr-Rego Park, and preserve the service LCD wording.
    private static func stopLabel(_ name: String) -> String {
        let key = name.components(separatedBy: CharacterSet(charactersIn: "-–—"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "-")
        switch key {
        case "Grand Av-Newtown", "Grand Avenue-Newtown": return "Grand Av"
        case "42 St-Port Authority Bus Terminal": return "42 St-PABT"
        case "Kew Gardens-Union Tpke", "Kew Gardens-Union Turnpike": return "Kew Gdns-Union Tpk"
        case "Sutphin Blvd-Archer Av-JFK Airport": return "Sutphin Blvd-JFK"
        case "Jamaica Center-Parsons/Archer": return "Jamaica Center"
        default: return key
        }
    }

    private struct Slot {
        let station: Station
        let index: Int
        let connections: String
    }

    // Each row is a ten-lamp mask, read from left to right. The R160's
    // compact p ends on the baseline, leaving a dark gap above the frame.
    private static let headingGlyphs: [Character: [UInt16]] = [
        "N": [0x303,0x303,0x383,0x3C3,0x363,0x333,0x31B,0x30F,0x307,0x303,0x303,0x303,0x303,0x303],
        "e": [0,0,0,0,0x0FC,0x1FE,0x303,0x303,0x3FF,0x3FE,0x300,0x303,0x1FE,0x0FC],
        "x": [0,0,0,0,0x303,0x387,0x1CE,0x0FC,0x078,0x078,0x0FC,0x1CE,0x387,0x303],
        "t": [0x0C0,0x0C0,0x0C0,0x0C0,0x3F0,0x3F0,0x0C0,0x0C0,0x0C0,0x0C0,0x0C6,0x0CE,0x07C,0x038],
        "S": [0x0FC,0x1FE,0x303,0x303,0x300,0x380,0x1FC,0x0FE,0x007,0x003,0x303,0x303,0x1FE,0x0FC],
        "o": [0,0,0,0,0x0FC,0x1FE,0x387,0x303,0x303,0x303,0x303,0x387,0x1FE,0x0FC],
        "p": [0,0,0,0,0x3FC,0x3FE,0x303,0x303,0x303,0x3FE,0x3FC,0x300,0x300,0x300],
        "T": [0x3FF,0x3FF,0x030,0x030,0x030,0x030,0x030,0x030,0x030,0x030,0x030,0x030,0x030,0x030],
        "h": [0x300,0x300,0x300,0x300,0x33C,0x37E,0x3C7,0x383,0x303,0x303,0x303,0x303,0x303,0x303],
        "i": [0x030,0x030,0,0,0x0F0,0x0F0,0x030,0x030,0x030,0x030,0x030,0x030,0x0FC,0x0FC],
        "s": [0,0,0,0,0x0FE,0x1FE,0x300,0x380,0x1FC,0x0FE,0x007,0x003,0x1FE,0x1FC]
    ]

    private static func heading(_ title: String, diameter: CGFloat) -> Path {
        // Slight overlap keeps the lamps legible when the angled strip is scaled down.
        let pitch: CGFloat = 0.8
        var dots = Path()
        var origin: CGFloat = 0
        for letter in title {
            guard let rows = headingGlyphs[letter] else {
                origin += 7 * pitch
                continue
            }
            for (row, bits) in rows.enumerated() {
                for column in 0..<10 where bits & (1 << (9 - column)) != 0 {
                    dots.addEllipse(in: CGRect(x: origin + CGFloat(column) * pitch,
                                               y: CGFloat(row) * pitch, width: diameter, height: diameter))
                }
            }
            origin += 12 * pitch
        }
        return dots
    }

    private static let compact = (next: heading("Next Stop", diameter: 1.04),
                                  current: heading("This is", diameter: 1.04),
                                  marker: accessibilityMarker(inset: 0))
    private static let detailed = (next: heading("Next Stop", diameter: 0.74),
                                   current: heading("This is", diameter: 0.74),
                                   marker: accessibilityMarker(inset: 0.18))

    // The R160 uses a five-by-seven lamp symbol on the station name row.
    private static func accessibilityMarker(inset: CGFloat) -> Path {
        let rows = [0b01100, 0b01100, 0b01000, 0b01111, 0b10010, 0b10011, 0b01100]
        var dots = Path()
        for (row, bits) in rows.enumerated() {
            for column in 0..<5 where bits & (1 << (4 - column)) != 0 {
                dots.addEllipse(in: CGRect(x: CGFloat(column) * 1.25, y: CGFloat(row) * 0.96,
                                           width: 1.5, height: 1.24).insetBy(dx: inset, dy: inset))
            }
        }
        return dots
    }

    // Sample the bundled pixel font once. Keep normal text shaping for
    // other scripts and for displays too small to resolve individual LEDs.
    private struct LampGlyph {
        let path: Path
        let advance: CGFloat
    }

    private static let lamps: [UInt16: LampGlyph] = {
        let font = CTFontCreateWithName("OvertrainPixel12-Regular" as CFString, 12, nil)
        guard CTFontCopyPostScriptName(font) as String == "OvertrainPixel12-Regular" else { return [:] }
        var table = [UInt16: LampGlyph]()
        for var code in Array(UInt16(32)...126) + [183] {
            var glyph = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1) else { continue }
            let advance = CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1)
            var path = Path()
            if let outline = CTFontCreatePathForGlyph(font, glyph, nil) {
                for y in -2...9 {
                    for x in 0..<Int(advance) {
                        let center = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
                        if outline.contains(center) {
                            path.addEllipse(in: CGRect(x: center.x - 0.46, y: 3.5 - center.y - 0.46,
                                                       width: 0.92, height: 0.92))
                        }
                    }
                }
            }
            table[code] = LampGlyph(path: path, advance: advance)
        }
        return table
    }()

    private static func lampRow(_ caption: String) -> LampGlyph? {
        var path = Path()
        var offset: CGFloat = 0
        for code in caption.utf16 {
            guard let glyph = lamps[code] else { return nil }
            path.addPath(glyph.path, transform: CGAffineTransform(translationX: offset, y: 0))
            offset += glyph.advance
        }
        return LampGlyph(path: path, advance: offset)
    }

    private func strip(pixelScale: CGFloat) -> some View {
        let symbols = pixelScale * 0.8 >= 2 ? Self.detailed : Self.compact
        let stops = journey.remainingServiceCalls(from: state, includingTransfers: true)
        let mirrored = orientation == .left
        let dwelling = state.currentStationIndex != nil
        let fixedCount = 10
        let local = min(fixedCount, stops.count)
        let terminal = stops.last?.id == journey.service.destinationStationId && journey.service.throughDestination == nil
        let separateLast = terminal && stops.count > 15
        let furtherEnd = stops.count - (separateLast ? 1 : 0)
        let pageCount = max(1, (furtherEnd - local + 4) / 5)
        return LCDTimeline(every: 0.5) { context in
            let page = abs(Int(context.date.timeIntervalSinceReferenceDate / 4) % pageCount)
            let start = local + 5 * page
            let extra = start < furtherEnd ? Array(start..<min(start + 5, furtherEnd)) : []
            let indices = Array(0..<local) + extra + (separateLast ? [stops.count - 1] : [])
            let slots = indices.map { index in
                let station = stops[index]
                if let label = station.findConnections?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !label.isEmpty {
                    return Slot(station: station, index: index, connections: label)
                }
                // Imported lines can carry the connecting route symbols after the primary code.
                let symbols = station.stationCode.split(separator: "/").dropFirst().map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
                let connections = symbols.isEmpty ? journey.lcdTransfers(at: station).map(\.lineSymbol) : symbols
                return Slot(station: station, index: index,
                            connections: connections.filter { !$0.isEmpty }.joined(separator: "·"))
            }
            Canvas { ctx, size in
                let baseline = size.height - 10
                let direction: CGFloat = mirrored ? -1 : 1
                let anchor: UnitPoint = mirrored ? .trailing : .leading
                // Leave one diagonal slot for Further Stops and a wider gap for Last Stop.
                let pitch = (size.width - 101) / 17.5
                func position(_ distance: CGFloat) -> CGFloat {
                    mirrored ? size.width - distance : distance
                }
                var rail = Path()
                // The first ten stop numbers and ticks are printed on the sign.
                // Empty LED modules remain dark beyond the end of the service.
                let columns = slots.isEmpty ? 0 : max(fixedCount, slots.count)
                for column in 0..<columns {
                    let slot = column < slots.count ? slots[column] : nil
                    let last = (separateLast || stops.count == 1) && terminal && slot?.index == stops.count - 1
                    let separate = last && column >= fixedCount
                    let offset = separate ? 17.5 * pitch : CGFloat(column) * pitch + (column >= fixedCount ? pitch * 1.1 : 0)
                    let x = position(offset + 10 + (column == 0 ? 5 : 0))
                    let foot = CGPoint(x: x, y: baseline)
                    if column == 0 {
                        rail.move(to: CGPoint(x: x + direction * 8, y: baseline - 4))
                        rail.addLine(to: CGPoint(x: x + direction * 11, y: baseline))
                    } else if column > 0 && separate {
                        // The printed rail turns up toward the short edge of the
                        // angled Last Stop frame. Reflect the bend with the sign.
                        let tip = CGPoint(x: x - direction * 5, y: baseline - 9)
                        rail.addLine(to: CGPoint(x: x - direction * 16, y: baseline))
                        rail.addLine(to: tip)
                        rail.addLine(to: CGPoint(x: tip.x - direction * 7, y: tip.y))
                        rail.move(to: tip)
                        rail.addLine(to: CGPoint(x: tip.x - direction * 1.5, y: tip.y + 7))
                    } else if column > 0 {
                        if column == fixedCount {
                            let gap = position((CGFloat(fixedCount) - 0.65) * pitch + 10)
                            rail.addLine(to: CGPoint(x: gap, y: baseline))
                            for i in 1...3 {
                                let dot = CGRect(x: gap - 1 + direction * CGFloat(i * 5), y: baseline - 1, width: 2, height: 2)
                                ctx.fill(Path(ellipseIn: dot), with: .color(.gray))
                            }
                            rail.move(to: CGPoint(x: gap + direction * 20, y: baseline))
                            ctx.drawLayer { layer in
                                layer.translateBy(x: x - direction * 19, y: baseline - 11)
                                layer.rotate(by: .degrees(mirrored ? 40 : -40))
                                layer.draw(Text(verbatim: "Further Stops").font(LCDFont.latin(size: 9, weight: .bold))
                                    .foregroundColor(Color(hex: "#B6BDE8")), at: .zero, anchor: anchor)
                            }
                        }
                        rail.addLine(to: foot)
                        rail.addLine(to: CGPoint(x: x + direction * 8, y: baseline - 8))
                        rail.move(to: foot)
                        let further = column >= fixedCount
                        let count = String((slot?.index ?? column) + 1)
                        let number = CGPoint(x: x, y: baseline + (further ? 5.5 : 5))
                        if further {
                            // The changing count is an LED readout. “Stops”
                            // and the numbers under the first ten are printed.
                            let digits = Text(verbatim: count)
                                .font(.custom("OvertrainPixel12-Regular", fixedSize: 9))
                                .tracking(0.55)
                                .foregroundColor(Self.red)
                            // Keep long counts inside the same printed window so
                            // neither adjacent “Stops” legend runs into the LEDs.
                            ctx.drawLayer { readout in
                                readout.translateBy(x: number.x, y: number.y)
                                if count.count > 2 {
                                    let width = readout.resolve(digits).measure(in: size).width
                                    readout.scaleBy(x: min(1, 10 / max(1, width)), y: 1)
                                }
                                readout.draw(digits, at: .zero)
                                readout.draw(digits, at: CGPoint(x: 0.45, y: 0.15))
                            }
                        } else {
                            ctx.draw(Text(verbatim: count).font(LCDFont.latin(size: 8, weight: .bold))
                                .foregroundColor(.gray), at: number)
                        }
                        let spacing: CGFloat = 6
                        ctx.draw(Text(verbatim: "Stops").font(LCDFont.latin(size: 4.6)).foregroundColor(.gray),
                                 at: CGPoint(x: x + direction * spacing, y: baseline + 6), anchor: anchor)
                    }
                    ctx.drawLayer { layer in
                        layer.translateBy(x: x + direction * (column == 0 || separate ? 0 : 9), y: baseline - 11)
                        layer.rotate(by: .degrees(mirrored ? 40 : -40))
                        let highlight = column == 0 || last
                        // Each two-line LED module has a dark lens. Keep the gap
                        // between adjacent lenses when the strip is mirrored.
                        let lensHeight: CGFloat = highlight ? 20 : 15.5
                        let lens = Path(CGRect(x: mirrored ? -108 : 0, y: -lensHeight / 2,
                                               width: 108, height: lensHeight))
                        layer.fill(lens, with: .color(Color(hex: "#18181C")))
                        guard let slot else { return }
                        if highlight {
                            let tint = last ? Color.white : Self.red
                            if last {
                                layer.draw(Text(verbatim: "Last Stop").font(LCDFont.latin(size: 13, weight: .bold))
                                    .tracking(1.2).foregroundColor(tint),
                                    at: CGPoint(x: direction * 3, y: -17), anchor: anchor)
                            } else {
                                let title = dwelling ? symbols.current : symbols.next
                                layer.drawLayer { heading in
                                    heading.translateBy(x: mirrored ? -title.boundingRect.width - 4 : 4, y: -29)
                                    heading.fill(title, with: .color(tint))
                                }
                            }
                            let color = last || context.isLit(period: 0.5) ? tint : tint.opacity(0.6)
                            layer.stroke(lens, with: .color(color), lineWidth: 1.8)
                        }
                        func row(_ text: String, y: CGFloat, color: Color, accessible: Bool = false) {
                            let caption = text.split(whereSeparator: \.isNewline).joined(separator: " ")
                            let limit: CGFloat = accessible ? 91 : 101
                            let label = layer.resolve(Text(verbatim: caption)
                                .font(.custom("OvertrainPixel12-Regular", fixedSize: 12))
                                .foregroundColor(color))
                            let natural = label.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
                            // Leave a dark row between the amber name and green
                            // connections, even on adjacent two-line modules.
                            let scale = min(0.82, limit / max(1, natural.width))
                            layer.drawLayer { line in
                                line.translateBy(x: direction * (mirrored && accessible ? 13 : 3), y: y)
                                line.scaleBy(x: scale, y: 0.68)
                                if min(scale, 0.68) * pixelScale >= 2,
                                   let lamps = Self.lampRow(caption), lamps.advance * scale <= limit + 0.5 {
                                    if mirrored { line.translateBy(x: -lamps.advance, y: 0) }
                                    line.fill(lamps.path, with: .color(color))
                                    return
                                }
                                // Preserve the thin dot strokes after rotation and downsampling.
                                line.draw(label, at: .zero, anchor: anchor)
                                line.draw(label, at: CGPoint(x: 0.2, y: 0.15), anchor: anchor)
                            }
                            if accessible {
                                // The red marker follows the name on the same row,
                                // including on panels read from right to left.
                                let x = mirrored ? -10 : 5 + natural.width * scale
                                layer.drawLayer { marker in
                                    marker.translateBy(x: x, y: y - 3.5)
                                    marker.fill(symbols.marker, with: .color(Self.red))
                                }
                            }
                        }
                        row(Self.stopLabel(TrainLCDLanguage.en.name(slot.station)), y: -4.25, color: Self.amber,
                            accessible: slot.station.wheelchairAccessible == true)
                        if !slot.connections.isEmpty {
                            row(slot.connections, y: 4.25, color: Color(hex: "#58AE32"))
                        }
                    }
                }
                ctx.stroke(rail, with: .color(.gray), lineWidth: 1.9)
            }
        }
    }
}
