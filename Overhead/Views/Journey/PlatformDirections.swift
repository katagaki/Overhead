import SwiftUI
import Backbone

extension PlatformArrival {
    var doorLabel: String? {
        guard let side else { return nil }
        return side == .left ? String(localized: "Platform.Left") : String(localized: "Platform.Right")
    }

    var trackAndCars: String {
        var parts: [String] = []
        if let track { parts.append(String(localized: "Journey.Platform \(track)")) }
        if let scheduledCars { parts.append(String(localized: "Platform.Cars \(scheduledCars)")) }
        return parts.joined(separator: " · ")
    }

    var arrivalLabel: String {
        [trackAndCars, doorLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Reserve room for a paired stairs and escalator pictogram on every boarding row.
struct PlatformInfoRow<Icon: View, Detail: View>: View {
    var compact = false
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let detail: () -> Detail
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 16

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            icon()
                .frame(width: compact ? nil : 2 * iconSize + 2, alignment: .trailing)
                .alignmentGuide(.firstTextBaseline) { $0.height * 0.8 }
            detail()
        }
    }
}

struct PlatformDirections: View {
    let arrival: PlatformArrival
    var car: Int?
    var compact = false
    enum Presentation { case planner, boarding, arrival }
    var presentation: Presentation = .planner
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 16

    var body: some View {
        let access = presentation == .arrival ? [] : facilities
        VStack(alignment: .leading, spacing: 4) {
            let summary = presentation == .planner ? arrival.trackAndCars : ""
            if presentation != .boarding, !summary.isEmpty || arrival.side != nil {
                HStack(spacing: 4) {
                    if !summary.isEmpty {
                        Text(verbatim: summary)
                        if arrival.side != nil { Text(verbatim: "·") }
                    }
                    if let side = arrival.side {
                        PlatformDoorIcon()
                        Text(side == .left ? "Platform.SideLeft" : "Platform.SideRight" as LocalizedStringKey)
                    }
                }
                .fontWeight(.medium)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: [summary, arrival.doorLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")))
            }
            ForEach(access.prefix(compact ? 1 : access.count), id: \.facility) { point in
                let gates = compact || presentation != .planner ? [] : arrival.guide?.gates(for: point).map(gateName) ?? []
                let details = ([near(point.position)] + gates).joined(separator: " · ")
                PlatformInfoRow(compact: compact) {
                    HStack(spacing: 2) {
                        if point.facility == .stairsAndEscalator {
                            pictogram(.stairs)
                            pictogram(.escalator)
                        } else {
                            pictogram(point.facility)
                        }
                    }
                } detail: {
                    if presentation == .boarding {
                        boardingLocation(point)
                    } else {
                        location(point.position, gates: gates)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: facility(point.facility) + ", " + (presentation == .boarding ? boardingDescription(point) : details)))
            }
            if presentation == .planner, let guide = arrival.guide, !compact || access.isEmpty {
                let direct = guide.gates.filter { $0.position != nil }
                ForEach(direct.prefix(compact ? 1 : direct.count), id: \.self) { gate in
                    if let position = gate.position {
                        location(position, gates: [gateName(gate)])
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: gateName(gate) + ", " + near(position)))
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func boardingLabels(_ point: PlatformGuide.Access) -> [(value: String, format: String)] {
        let number = Int(point.position) + 1
        let marker = PlatformNumberLabel.marker
        if number > 1, point.position == point.position.rounded(), point.door == nil {
            return [(carNumbers(point.position), String(localized: "Platform.BoardingCarRange \(marker)"))]
        }
        var labels = [(String(number), String(localized: "Platform.BoardingCar \(marker)"))]
        if let door = point.door, door > 0 {
            labels.append((String(door), String(localized: "Platform.BoardingDoor \(marker)")))
        }
        return labels
    }

    private func boardingDescription(_ point: PlatformGuide.Access) -> String {
        boardingLabels(point).map { $0.format.replacingOccurrences(of: PlatformNumberLabel.marker, with: $0.value) }
            .joined(separator: ", ")
    }

    private func boardingLocation(_ point: PlatformGuide.Access) -> some View {
        let labels = boardingLabels(point)
        return ForEach(labels.indices, id: \.self) { index in
            PlatformNumberLabel(value: labels[index].value, format: labels[index].format)
        }
    }

    // Show one position per facility, keeping the verified boarding door first.
    private var facilities: [PlatformGuide.Access] {
        guard let guide = arrival.guide else { return [] }
        let nearby = guide.nearbyAccess(car: car)
        guard !compact, let point = guide.recommendedAccess(car: car), point.door != nil else { return nearby }
        return [point] + nearby.filter { $0.facility != point.facility }
    }

    private func pictogram(_ kind: PlatformGuide.Facility) -> some View {
        LCDPassengerPictogram(facility: kind, color: .primary, surface: Color(uiColor: .systemBackground))
            .scaleEffect(iconSize / 14)
            .frame(width: iconSize, height: iconSize)
    }

    private func location(_ position: Double, gates: [String]) -> some View {
        let marker = PlatformNumberLabel.marker
        return PlatformNumberLabel(value: carNumbers(position), format: String(localized: "Platform.Near \(marker)"), details: gates)
    }

    private func near(_ position: Double) -> String {
        String(localized: "Platform.Near \(carNumbers(position))")
    }

    private func carNumbers(_ position: Double) -> String {
        let number = Int(position) + 1
        return position == Double(number - 1) && number > 1
            ? "\(number - 1)–\(number)" : String(number)
    }

    private func gateName(_ gate: PlatformGuide.Gate) -> String {
        Locale.current.language.languageCode?.identifier == "ja" || gate.en.isEmpty ? gate.ja : gate.en
    }

    private func facility(_ kind: PlatformGuide.Facility) -> String {
        switch kind {
        case .stairs: return String(localized: "Platform.Stairs")
        case .escalator: return String(localized: "Platform.Escalator")
        case .stairsAndEscalator: return String(localized: "Platform.Both")
        case .elevator: return String(localized: "Platform.Elevator")
        @unknown default: return kind.rawValue
        }
    }
}

struct PlatformNumberLabel: View {
    static let marker = "{number}"
    let value: String
    let format: String
    var details: [String] = []
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 16

    var body: some View {
        let parts = format.components(separatedBy: Self.marker)
        let prefix = parts[0].trimmingCharacters(in: .whitespaces)
        let suffix = parts.dropFirst().joined().trimmingCharacters(in: .whitespaces)
        let detail = ([suffix] + details).filter { !$0.isEmpty }.joined(separator: " · ")
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !prefix.isEmpty { Text(verbatim: prefix) }
            Text(verbatim: value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: size * 1.5, minHeight: size * 1.2)
                .background(Color(white: 0.34), in: RoundedRectangle(cornerRadius: 4))
                .fixedSize()
            if !detail.isEmpty { Text(verbatim: detail) }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: ([format.replacingOccurrences(of: Self.marker, with: value)] + details).joined(separator: ", ")))
    }
}

struct PlatformDoorIcon: View {
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 16

    var body: some View {
        Path { path in
            let width = (iconSize - 1) / 2
            for x in [CGFloat.zero, width + 1] {
                path.addRoundedRect(in: CGRect(x: x, y: 0, width: width, height: iconSize * 0.9),
                                    cornerSize: CGSize(width: 1.5, height: 1.5))
                path.addRoundedRect(in: CGRect(x: x + 1.5, y: 1.5, width: width - 3, height: iconSize * 0.58 - 3),
                                    cornerSize: CGSize(width: 1, height: 1))
            }
        }
        .fill(Color.primary, style: FillStyle(eoFill: true))
        .frame(width: iconSize, height: iconSize * 0.9)
        .accessibilityHidden(true)
    }
}
