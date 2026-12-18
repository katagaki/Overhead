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

struct PlatformDirections: View {
    let arrival: PlatformArrival
    var car: Int?
    var compact = false
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 16

    var body: some View {
        let access = arrival.guide?.nearbyAccess(car: car) ?? []
        VStack(alignment: .leading, spacing: 4) {
            if !arrival.arrivalLabel.isEmpty {
                HStack(spacing: 4) {
                    if !arrival.trackAndCars.isEmpty {
                        Text(verbatim: arrival.trackAndCars)
                        if arrival.side != nil { Text(verbatim: "·") }
                    }
                    if let side = arrival.side {
                        HStack(spacing: 1) {
                            ForEach(0..<2, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 1.5)
                                    .overlay(alignment: .top) {
                                        RoundedRectangle(cornerRadius: 1)
                                            .padding(1.5)
                                            .frame(height: iconSize * 0.58)
                                            .blendMode(.destinationOut)
                                    }
                            }
                        }
                        .frame(width: iconSize, height: iconSize * 0.9)
                        .compositingGroup()
                        .foregroundStyle(.primary)
                        Text(side == .left ? "Platform.SideLeft" : "Platform.SideRight" as LocalizedStringKey)
                    }
                }
                .fontWeight(.medium)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: arrival.arrivalLabel))
            }
            ForEach(access.prefix(compact ? 1 : access.count), id: \.facility) { point in
                let gates = compact ? [] : arrival.guide?.gates(for: point).map(gateName) ?? []
                let details = ([near(point.position)] + gates).joined(separator: " · ")
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    HStack(spacing: 2) {
                        if point.facility == .stairsAndEscalator {
                            pictogram(.stairs)
                            pictogram(.escalator)
                        } else {
                            pictogram(point.facility)
                        }
                    }
                    .frame(width: compact ? nil : 2 * iconSize + 2)
                    .alignmentGuide(.firstTextBaseline) { $0.height * 0.8 }
                    location(point.position, gates: gates)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: facility(point.facility) + ", " + details))
            }
            if let guide = arrival.guide, !compact || access.isEmpty {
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

    private func pictogram(_ kind: PlatformGuide.Facility) -> some View {
        LCDPassengerPictogram(facility: kind, color: .primary, surface: Color(uiColor: .systemBackground))
            .scaleEffect(iconSize / 14)
            .frame(width: iconSize, height: iconSize)
    }

    private func location(_ position: Double, gates: [String]) -> some View {
        // Keep the localized car qualifier on the correct side of the badge.
        let marker = "{car}"
        let parts = String(localized: "Platform.Near \(marker)").components(separatedBy: marker)
        let prefix = parts[0].trimmingCharacters(in: .whitespaces)
        let suffix = parts.dropFirst().joined().trimmingCharacters(in: .whitespaces)
        let detail = ([suffix] + gates).filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !prefix.isEmpty { Text(verbatim: prefix) }
            Text(verbatim: carNumbers(position))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: iconSize * 1.5, minHeight: iconSize * 1.2)
                .background(Color(white: 0.34), in: RoundedRectangle(cornerRadius: 4))
                .fixedSize()
            if !detail.isEmpty { Text(verbatim: detail) }
        }
        .fixedSize(horizontal: false, vertical: true)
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
