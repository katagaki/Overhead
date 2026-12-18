import SwiftUI
import Backbone

extension PlatformArrival {
    var doorLabel: String? {
        guard let side else { return nil }
        return side == .left ? String(localized: "Platform.Left") : String(localized: "Platform.Right")
    }

    var arrivalLabel: String {
        var parts: [String] = []
        if let track { parts.append(String(localized: "Journey.Platform \(track)")) }
        if let scheduledCars { parts.append(String(localized: "Platform.Cars \(scheduledCars)")) }
        if let doorLabel { parts.append(doorLabel) }
        return parts.joined(separator: " · ")
    }
}

struct PlatformDirections: View {
    let arrival: PlatformArrival
    var car: Int?
    var compact = false

    var body: some View {
        let access = arrival.guide?.nearbyAccess(car: car) ?? []
        VStack(alignment: .leading, spacing: 4) {
            if !arrival.arrivalLabel.isEmpty {
                Text(verbatim: arrival.arrivalLabel).fontWeight(.medium)
            }
            ForEach(access.prefix(compact ? 1 : access.count), id: \.facility) { point in
                let gates = compact ? [] : arrival.guide?.gates(for: point).map(gateName) ?? []
                let title = ([facility(point.facility), near(point.position)] + gates).joined(separator: " · ")
                Text(verbatim: title)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let guide = arrival.guide, !compact || access.isEmpty {
                let direct = guide.gates.filter { $0.position != nil }
                ForEach(direct.prefix(compact ? 1 : direct.count), id: \.self) { gate in
                    if let position = gate.position {
                        Text(verbatim: gateName(gate) + " · " + near(position))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func near(_ position: Double) -> String {
        let number = Int(position) + 1
        let cars = position == Double(number - 1) && number > 1
            ? "\(number - 1)–\(number)" : String(number)
        return String(localized: "Platform.Near \(cars)")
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
