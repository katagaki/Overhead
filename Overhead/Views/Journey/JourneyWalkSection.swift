import SwiftUI
import Backbone

// MARK: - Journey Walk Section

/// The walk before the first station or after the last one, on the same rail as the stops.
struct JourneyWalkSection: View {
    @ObservedObject var guide: WalkGuide
    let kind: JourneyWalk.Kind
    let journey: Journey
    let canSwitch: Bool
    let onShowWalk: () -> Void
    let onShowTrain: () -> Void

    @State private var isExpanded = false

    // Same columns as VerticalLCDLine.
    private let timeColumnWidth: CGFloat = 44
    private let markerColumnWidth: CGFloat = 40
    private let markerHeight: CGFloat = 28

    private var walk: JourneyWalk? { kind == .toStation ? guide.toStation : guide.fromStation }
    private var isCurrent: Bool { guide.currentWalk?.kind == kind }

    var body: some View {
        if let walk {
            VStack(spacing: 0) {
                if kind == .toStation { placeRow(walk) }
                directions(walk)
                if kind == .fromStation { placeRow(walk) }
            }
        }
    }

    // MARK: - Place

    private func placeRow(_ walk: JourneyWalk) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: time(walk) ?? "")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(width: timeColumnWidth)
            Image(systemName: kind == .toStation ? "circle.circle.fill" : "mappin.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
                .background(Color(.systemBackground), in: .circle)
                .frame(width: markerColumnWidth)
            Text(walk.place.localizedName)
                .font(.system(size: 18, weight: .bold))
                .padding(.leading, 8)
            Spacer(minLength: 0)
        }
        .frame(minHeight: markerHeight)
    }

    /// When to set off, or when the walk should end.
    private func time(_ walk: JourneyWalk) -> String? {
        guard journey.hasSchedule else { return nil }
        let times = journey.scheduledTimes
        let date = kind == .toStation
            ? times.departure?.addingTimeInterval(-TimeInterval(guide.plannedSeconds(walk)))
            : times.arrival?.addingTimeInterval(TimeInterval(guide.plannedSeconds(walk)))
        return date.map(LCDClock.formatter.string)
    }

    // MARK: - Directions

    private func directions(_ walk: JourneyWalk) -> some View {
        let route = guide.route(for: kind)
        let steps = route.map { $0.isEstimate ? [] : $0.path.steps.filter { !$0.instruction.isEmpty } } ?? []
        return VStack(alignment: .leading, spacing: 8) {
            if steps.isEmpty {
                summary(walk, route: route)
            } else {
                Button {
                    withAnimation(.snappy) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        summary(walk, route: route)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .frame(width: 20, height: 20)
                            .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? Text("Journey.StopsExpanded") : Text("Journey.StopsCollapsed"))
            }
            if route?.isEstimate == true {
                Text("Walk.NoDirections")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if isExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(steps, id: \.start) { step in
                        stepRow(step, isLast: step == steps.last,
                                isNow: isCurrent && steps.last { $0.start <= guide.progress.along + 0.5 } == step)
                    }
                }
            }
            if canSwitch { switchButton }
        }
        .padding(.vertical, 12)
        .padding(.leading, timeColumnWidth + markerColumnWidth + 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            WalkRail()
                .stroke(Color(.systemGray3), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 8]))
                .frame(width: 3)
                .padding(.leading, timeColumnWidth + markerColumnWidth / 2 - 1.5)
        }
    }

    private func summary(_ walk: JourneyWalk, route: WalkGuide.Route?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "figure.walk")
            Text("Candidate.Walk \(guide.plannedSeconds(walk) / 60)")
            if let route {
                Text(verbatim: "· " + WalkDistance.text(route.path.length))
            }
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func stepRow(_ step: WalkPath.Step, isLast: Bool, isNow: Bool) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 8) {
            Image(systemName: isLast ? "flag.checkered" : step.turn.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: WalkDistance.text(step.length))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(step.instruction)
                    .font(.subheadline.weight(isNow ? .semibold : .regular))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isNow ? .isSelected : [])
    }

    private var switchButton: some View {
        Button(action: isCurrent ? onShowTrain : onShowWalk) {
            Label(isCurrent ? "Walk.ShowTrain" : "Walk.ShowDirections",
                  systemImage: isCurrent ? "tram.fill" : "figure.walk")
                .font(.system(size: 13, weight: .semibold))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
    }
}

private struct WalkRail: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}
