import SwiftUI
import WidgetKit
import ActivityKit

private struct ActivityLabel: View {
    let text: String
    let font: Font
    let color: Color
    var tracking: CGFloat = 0

    var body: some View {
        let label = Text(verbatim: text).font(font).kerning(tracking).foregroundColor(color)
        // Reserve the natural height and measure again at the width WidgetKit grants.
        label.lineLimit(1).minimumScaleFactor(1).hidden()
            .overlay {
                Canvas { context, size in
                    let resolved = context.resolve(label)
                    let width = resolved.measure(in: CGSize(width: 4096, height: 128)).width
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    context.scaleBy(x: min(1, size.width / max(1, width)), y: 1)
                    context.draw(resolved, at: .zero)
                }
                .accessibilityLabel(Text(verbatim: text))
            }
    }
}

// MARK: - Live Activity Widget

struct TrainJourneyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrainJourneyAttributes.self) { context in
            LiveActivityContentView(attributes: context.attributes, state: context.state,
                                    isStale: context.isStale)
                .environment(\.locale, context.attributes.displayLocale)
                .containerBackground(.clear, for: .widget)

        } dynamicIsland: { context in
            let attrs = context.attributes
            let state = context.state
            let isStale = context.isStale
            let stalePresence = isStale ? 0.4 : 1
            let nextIndex = state.currentStationIndex ?? state.nextStationIndex
            let leg = attrs.currentLeg(nextIndex: nextIndex)
            let legSymbol = leg?.lineSymbol ?? attrs.lineSymbol
            let legColor = Color(hex: leg?.lineColorHex ?? attrs.lineColorHex)

            return DynamicIsland {
                // Beside the camera, inset clear of the island's rounded corners.
                DynamicIslandExpandedRegion(.leading) {
                    IslandCornerTime(attributes: attrs, state: state, side: .leading)
                        .environment(\.locale, attrs.displayLocale)
                        .opacity(stalePresence)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 13)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    IslandCornerTime(attributes: attrs, state: state, side: .trailing)
                        .environment(\.locale, attrs.displayLocale)
                        .opacity(stalePresence)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 13)
                }

                // Full width; .center would be squeezed between the corner times.
                DynamicIslandExpandedRegion(.bottom) {
                    JobanActivityBoard(attributes: attrs, state: state, isStale: isStale, island: true)
                        .environment(\.locale, attrs.displayLocale)
                }

            } compactLeading: {
                Group {
                    if !legSymbol.isEmpty {
                        LCDLineSymbolBadge(symbol: legSymbol, color: legColor)
                            .sized(23)
                            .padding(.leading, 6)
                    } else {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(legColor)
                                .frame(width: 8, height: 8)
                            ActivityLabel(text: attrs.stationName(at: nextIndex, fallback: state.nextStationName),
                                          font: .system(size: 12, weight: .bold), color: .white)
                                .frame(maxWidth: 36)
                        }
                    }
                }
                .opacity(stalePresence)

            } compactTrailing: {
                Group {
                    if state.isDelayed {
                        Text("+\(state.delayMinutes)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundColor(.red)
                    } else if let transfer = attrs.upcomingTransfer(nextIndex: nextIndex),
                              !transfer.lineSymbol.isEmpty {
                        LCDLineSymbolBadge(symbol: transfer.lineSymbol,
                                           color: Color(hex: transfer.lineColorHex))
                            .sized(23)
                            .padding(.trailing, 6)
                    } else if !attrs.destinationCode.isEmpty {
                        LCDStationNumberBadge(code: attrs.destinationCode,
                                              color: Color(hex: attrs.destinationColorHex),
                                              dimension: 23)
                            .padding(.trailing, 6)
                    } else {
                        ActivityLabel(text: attrs.destinationName, font: .system(size: 12, weight: .bold), color: .white)
                            .frame(maxWidth: 36)
                    }
                }
                .opacity(stalePresence)

            } minimal: {
                ZStack {
                    Circle().stroke(legColor.opacity(0.3), lineWidth: 3)
                    Circle().trim(from: 0, to: CGFloat(min(max(state.progress, 0), 1)))
                        .stroke(legColor, lineWidth: 3)
                        .rotationEffect(.degrees(-90))
                    Circle().fill(legColor).frame(width: 6, height: 6)
                }
                .frame(width: 16, height: 16)
                .animation(nil, value: state.progress)
                .opacity(stalePresence)
            }
            // Insets above are measured from the island's edge.
            .contentMargins(.all, 0, for: .expanded)
        }
        // Lets the lock screen's two bands run to the container's edges.
        .contentMarginsDisabled()
        // Watch Smart Stack rendering (without this, watchOS shows a
        // bare system template).
        .supplementalActivityFamilies([.small])
    }
}

// MARK: - Family Switch

/// `.small` is the Watch Smart Stack; `.medium` the phone lock screen.
struct LiveActivityContentView: View {
    @Environment(\.activityFamily) private var family

    let attributes: TrainJourneyAttributes
    let state: TrainJourneyAttributes.ContentState
    var isStale = false

    var body: some View {
        switch family {
        case .small:
            WatchLiveActivityView(attributes: attributes, state: state, isStale: isStale)
        default:
            JobanActivityBoard(attributes: attributes, state: state, isStale: isStale, island: false)
        }
    }
}

// MARK: - Watch Smart Stack View

/// The phone lock screen's two-tone layout, condensed: black band with the
/// headline station, white band with the upcoming transfer and the ETA.
struct WatchLiveActivityView: View {
    let attributes: TrainJourneyAttributes
    let state: TrainJourneyAttributes.ContentState
    var isStale = false

    private static let darkInk = Color.black.opacity(0.9)
    private static let darkInkSecondary = Color.black.opacity(0.65)

    /// Dwelling at a station; the headline shows it (ただいま) instead of
    /// the segment target (つぎは).
    private var dwellingIndex: Int? {
        guard let idx = state.currentStationIndex,
              attributes.stationNames.indices.contains(idx) else { return nil }
        return idx
    }

    private var headlineIndex: Int? { dwellingIndex ?? state.nextStationIndex }

    private var headlineName: String {
        attributes.stationName(at: headlineIndex, fallback: state.nextStationName)
    }

    private var headlineCode: String {
        guard let idx = headlineIndex,
              attributes.stationCodes.indices.contains(idx) else { return "" }
        return attributes.stationCodes[idx]
    }

    private var headlineColor: Color {
        Color(hex: attributes.stationColorHex(at: headlineIndex))
    }

    private var transfer: TrainJourneyAttributes.LegLine? {
        attributes.upcomingTransfer(nextIndex: state.currentStationIndex ?? state.nextStationIndex)
    }

    private var transferStationName: String {
        guard let transfer,
              attributes.stationNames.indices.contains(transfer.stationIndex) else { return "" }
        return attributes.stationNames[transfer.stationIndex]
    }

    /// Arrival at the next 乗換 when there is one, otherwise at the destination.
    private var displayedTime: Date {
        transfer.flatMap { attributes.stationTime(at: $0.stationIndex, delayMinutes: state.delayMinutes) }
            ?? state.estimatedArrival
    }

    var body: some View {
        VStack(spacing: 0) {
            topBand
            bottomBand
        }
    }

    private var topBand: some View {
        HStack(spacing: 6) {
            if !headlineCode.isEmpty {
                LCDStationNumberBadge(code: headlineCode, color: headlineColor, dimension: 26)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(isStale ? "LiveActivity.UpdatesPaused" : dwellingIndex != nil ? "Label.NowAt" : "Label.Next")
                    if !isStale, dwellingIndex == nil, let hint = state.platformHint, !hint.isEmpty {
                        Text(verbatim: hint)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.white.opacity(0.65))
                ActivityLabel(text: headlineName, font: .system(size: 17, weight: .bold), color: .white)
                    .opacity(isStale ? 0.4 : 1)
            }
            Spacer(minLength: 0)
            if state.isDelayed {
                Text("LiveActivity.Delay.Minutes \(state.delayMinutes)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(.red)
            } else if let leg = attributes.currentLeg(nextIndex: state.currentStationIndex ?? state.nextStationIndex),
                      !leg.lineSymbol.isEmpty {
                LCDLineSymbolBadge(symbol: leg.lineSymbol,
                                   color: Color(hex: leg.lineColorHex))
                    .sized(20)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var bottomBand: some View {
        HStack(spacing: 4) {
            if let transfer, !transferStationName.isEmpty {
                Text("Label.Transfer")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.orange)
                if !transfer.lineSymbol.isEmpty {
                    LCDLineSymbolBadge(symbol: transfer.lineSymbol,
                                       color: Color(hex: transfer.lineColorHex))
                        .sized(14)
                }
                ActivityLabel(text: transferStationName, font: .system(size: 12, weight: .bold), color: Self.darkInk)
            } else {
                ActivityLabel(text: attributes.destinationName, font: .system(size: 12, weight: .bold), color: Self.darkInk)
                Text("Label.GetOffAt")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Self.darkInkSecondary)
            }
            Spacer(minLength: 4)
            Text(displayedTime.lcdTime)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(Self.darkInk)
        }
        .opacity(isStale ? 0.4 : 1)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Color.white)
    }
}

// MARK: - Time Formatting

extension Date {
    private static let lcdFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        return f
    }()

    var lcdTime: String { Self.lcdFormatter.string(from: self) }
}

// MARK: - Island Corner Time

struct IslandCornerTime: View {
    enum Side { case leading, trailing }

    let attributes: TrainJourneyAttributes
    let state: TrainJourneyAttributes.ContentState
    let side: Side
    var inline = false

    private var content: (caption: LocalizedStringKey, time: Date) {
        guard side == .leading else { return ("Label.ArrivalTime", state.estimatedArrival) }
        if state.status == .notStarted {
            return ("Label.BoardingTime", state.departure)
        }
        if let transfer = attributes.upcomingTransfer(nextIndex: state.currentStationIndex ?? state.nextStationIndex),
           let time = attributes.stationTime(at: transfer.stationIndex, delayMinutes: state.delayMinutes) {
            return ("Label.NextTransfer", time)
        }
        if let next = state.nextStationIndex, next < attributes.stationCount - 1 {
            return ("Label.Next", Date(timeIntervalSince1970: state.nextStationArrivalTimestamp))
        }
        return ("Label.GetOffTime", state.estimatedArrival)
    }

    var body: some View {
        let content = content
        let layout = inline ? AnyLayout(HStackLayout(spacing: 3))
            : AnyLayout(VStackLayout(spacing: 0))
        layout {
            Text(content.caption)
                .font(.system(size: inline ? 8 : 10, weight: .semibold))
                .foregroundColor(Color(white: inline ? 0.6 : 0.8))
                .minimumScaleFactor(0.7)
            Text(content.time.lcdTime)
                .font(.system(size: inline ? 11 : 15, weight: .bold))
                .monospacedDigit()
                .foregroundColor(.black)
                .padding(.horizontal, 3)
                .background(.white, in: RoundedRectangle(cornerRadius: 1))
        }
        .lineLimit(1)
    }
}

// MARK: - E233-2000 Live Activity

private struct ActivityStops {
    let focus: Int
    let standing: Bool
    let visible: [Int]

    init(attributes: TrainJourneyAttributes, state: TrainJourneyAttributes.ContentState, capacity: Int) {
        let indices = attributes.stationNames.indices
        let current = state.currentStationIndex.flatMap { indices.contains($0) ? $0 : nil }
        let target = state.nextStationIndex.flatMap { indices.contains($0) ? $0 : nil }
        let index = state.status == .notStarted ? 0 :
            state.status == .arrived ? indices.last ?? 0 : current ?? target ?? indices.last ?? 0
        focus = index
        standing = current != nil || state.status == .arrived || state.status == .notStarted
        let calls = indices.filter { i in
            i == index || i == 0 || i == indices.last ||
                !attributes.stationStops.indices.contains(i) || attributes.stationStops[i]
        }
        let offset = max(0, min((calls.firstIndex(of: index) ?? 0) - 1, calls.count - capacity))
        visible = Array(calls.dropFirst(offset).prefix(capacity))
    }
}

private struct JobanActivityBoard: View {
    let attributes: TrainJourneyAttributes
    let state: TrainJourneyAttributes.ContentState
    let isStale: Bool
    let island: Bool

    private var leg: TrainJourneyAttributes.LegLine? {
        attributes.currentLeg(nextIndex: state.currentStationIndex ?? state.nextStationIndex)
    }

    private var transfer: TrainJourneyAttributes.LegLine? {
        attributes.upcomingTransfer(nextIndex: state.currentStationIndex ?? state.nextStationIndex)
    }

    private var actionStation: String {
        if let transfer, attributes.stationNames.indices.contains(transfer.stationIndex) {
            return attributes.stationNames[transfer.stationIndex]
        }
        return attributes.destinationName
    }

    var body: some View {
        let stops = ActivityStops(attributes: attributes, state: state, capacity: island ? 4 : 5)
        VStack(spacing: 0) {
            header(stops)
                .padding(.horizontal, island ? 26 : 16)
                .frame(height: island ? 40 : 74)
                .background(.black)
            VStack(spacing: island ? 4 : 3) {
                route(stops)
                connection
            }
            .opacity(isStale ? 0.4 : 1)
            .padding(.horizontal, island ? 18 : 10)
            .frame(height: island ? 51 : 73)
            .foregroundStyle(island ? Color.white : .black)
            .background(island ? Color.black : .white)
        }
        .padding(.bottom, island ? 13 : 0)
        .environment(\.layoutDirection, .leftToRight)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
        .animation(nil, value: state)
    }

    private func plateInk(_ color: Color) -> Color {
        let rgb = color.resolve(in: EnvironmentValues())
        let luminance = 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
        guard luminance > 0.18 else { return color }
        let scale = 0.18 / luminance
        return Color(.sRGBLinear, red: Double(rgb.linearRed * scale),
                     green: Double(rgb.linearGreen * scale), blue: Double(rgb.linearBlue * scale))
    }

    private func header(_ stops: ActivityStops) -> some View {
        let i = stops.focus
        let name = attributes.stationName(at: i, fallback: state.nextStationName)
        let english = attributes.stationNamesEn.indices.contains(i) ? attributes.stationNamesEn[i] : ""
        let symbol = leg?.lineSymbol ?? attributes.lineSymbol
        let tint = Color(hex: symbol == "JL" ? "#008C87" : leg?.lineColorHex ?? attributes.lineColorHex)
        let service = leg?.trainType ?? ((leg?.stationIndex ?? 0) == 0 ? attributes.trainType : "")
        return HStack(spacing: 9) {
            VStack(spacing: 2) {
                if !service.isEmpty {
                    ActivityLabel(text: service, font: .system(size: island ? 14 : 16, weight: .heavy),
                                  color: plateInk(tint))
                        .padding(.horizontal, 3)
                        .frame(maxWidth: .infinity)
                        .background(.white, in: RoundedRectangle(cornerRadius: 1))
                } else if !symbol.isEmpty {
                    LCDLineSymbolBadge(symbol: symbol, color: tint).sized(island ? 17 : 22)
                }
                ActivityLabel(text: actionStation, font: .system(size: island ? 13 : 15, weight: .bold), color: .white)
            }
            .frame(width: island ? 69 : 78)
            .opacity(isStale ? 0.4 : 1)

            let layout = island ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 1))
            layout {
                HStack(spacing: 4) {
                    Text(isStale ? "LiveActivity.UpdatesPaused" : stops.standing ? "Label.NowAt" : "Label.Next")
                        .font(.system(size: 11, weight: .bold))
                        .layoutPriority(1)
                    if !island { Spacer(minLength: 0) }
                    if !isStale, !island {
                        if state.status == .notStarted || transfer != nil {
                            IslandCornerTime(attributes: attributes, state: state, side: .leading, inline: true)
                        }
                        IslandCornerTime(attributes: attributes, state: state, side: .trailing, inline: true)
                    }
                }
                HStack(spacing: 6) {
                    if attributes.stationCodes.indices.contains(i), !attributes.stationCodes[i].isEmpty {
                        LCDStationNumberBadge(code: attributes.stationCodes[i],
                                              color: Color(hex: attributes.stationColorHex(at: i)),
                                              dimension: 27)
                    }
                    ActivityLabel(text: name, font: .system(size: island ? 32 : 36, weight: .bold),
                                  color: .white, tracking: name.count <= 3 ? 3 : 0)
                }
                .frame(maxWidth: .infinity)
                .opacity(isStale ? 0.4 : 1)
                if island, !isStale, !stops.standing, let hint = state.platformHint {
                    Text(hint).font(.system(size: 10, weight: .medium))
                }
                if !island && !isStale {
                    HStack(spacing: 5) {
                        if !english.isEmpty, english != name {
                            ActivityLabel(text: english, font: .system(size: 10, weight: .medium), color: .white)
                        }
                        if !stops.standing, let hint = state.platformHint { Text(hint).layoutPriority(1) }
                    }
                    .font(.system(size: 10, weight: .medium))
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func routeColor(at index: Int) -> Color {
        // The JL station tiles are gray, but the service stripe is teal.
        if attributes.stationCodes.indices.contains(index), attributes.stationCodes[index].hasPrefix("JL") {
            return Color(hex: "#008C87")
        }
        return Color(hex: attributes.stationColorHex(at: index))
    }

    private func routeInk(passed: Bool, active: Bool) -> Color {
        guard island else { return passed ? .gray : .black }
        if passed { return Color(white: 0.68) }
        return active ? Color(hex: "#FFCA39") : .white
    }

    private func route(_ stops: ActivityStops) -> some View {
        HStack(spacing: 0) {
            ForEach(stops.visible, id: \.self) { i in
                let active = i == stops.focus
                let passed = i < stops.focus
                VStack(spacing: 2) {
                    ActivityLabel(text: attributes.stationNames[i], font: .system(size: 13, weight: active ? .heavy : .bold),
                                  color: routeInk(passed: passed, active: active))
                        .frame(height: 17)
                        .padding(.horizontal, 2)
                    ZStack {
                        Rectangle()
                            .fill(passed ? Color(hex: "#747884") : routeColor(at: i))
                            .frame(height: island ? 9 : 12)
                        let diameter: CGFloat = active ? 14 : 7
                        Circle()
                            .fill(active ? Color(hex: "#FFCA39") : .white)
                            .overlay(Circle().strokeBorder(.black.opacity(active ? 0.35 : 0.3), lineWidth: 1))
                            .frame(width: diameter, height: diameter)
                    }
                    .frame(height: island ? 11 : 13)
                    .overlay(alignment: .leading) {
                        if active && !stops.standing {
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: 0))
                                path.addLine(to: CGPoint(x: 10, y: 0))
                                path.addLine(to: CGPoint(x: 16, y: 7))
                                path.addLine(to: CGPoint(x: 10, y: 14))
                                path.addLine(to: CGPoint(x: 0, y: 14))
                                path.addLine(to: CGPoint(x: 5, y: 7))
                                path.closeSubpath()
                            }
                            .fill(Color(hex: "#D7000F"))
                            .stroke(.white, lineWidth: 1)
                            .frame(width: 16, height: 14)
                            .offset(x: -8)
                        }
                    }
                    if !island {
                        Text(passed ? "" : attributes.stationTime(at: i, delayMinutes: state.delayMinutes)?.lcdTime ?? "")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .frame(height: 12)
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
    }

    private var connection: some View {
        let font = Font.system(size: 11, weight: .bold)
        let ink = island ? Color.white : .black
        return HStack(spacing: 4) {
            let symbol = leg?.lineSymbol ?? attributes.lineSymbol
            if !symbol.isEmpty {
                LCDLineSymbolBadge(symbol: symbol, color: Color(hex: leg?.lineColorHex ?? attributes.lineColorHex))
                    .sized(15)
            }
            ActivityLabel(text: leg?.lineName ?? attributes.lineName, font: font, color: ink)
            if state.isDelayed {
                Text("LiveActivity.Delay.Minutes \(state.delayMinutes)").foregroundStyle(Color(hex: island ? "#FF6961" : "#B0000B"))
            }
            Spacer(minLength: 2)
            if let transfer {
                Text("Label.Transfer")
                if !transfer.lineSymbol.isEmpty {
                    LCDLineSymbolBadge(symbol: transfer.lineSymbol, color: Color(hex: transfer.lineColorHex)).sized(15)
                }
                ActivityLabel(text: transfer.lineName, font: font, color: ink)
            } else {
                Text("Label.GetOffAt")
            }
            ActivityLabel(text: actionStation, font: font, color: ink)
        }
        .font(font)
        .padding(.horizontal, island ? 20 : 6)
    }
}
