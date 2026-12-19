import SwiftUI
import Backbone

// MARK: - Replan Sheet

/// Mid-journey course change: pick a stop still ahead, then a new train or destination.
struct ReplanSheet: View {
    @ObservedObject var viewModel: JourneyViewModel
    @ObservedObject var session: JourneySession
    /// Stop the rider tapped on the route strip; falls back to the next one.
    var initialAnchorIndex: Int?
    var initialMode: Mode = .train

    @AppStorage("journey.walkingSpeed") private var walkingSpeedRaw = WalkingSpeed.normal.rawValue
    @AppStorage(RoutePriority.storageKey) private var routePriorityRaw = RoutePriority.balanced.rawValue
    @Environment(\.dismiss) private var dismiss

    @State private var anchorIndex: Int?
    @State private var candidates: [TrainCandidate] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var selection: Selection?
    @State private var searchingStation = false
    /// Set when the destination tab searched for a station off the current route.
    @State private var offRouteDestination: Station?

    enum Mode: Hashable {
        case train
        case destination
    }

    /// Chosen in the alert that opens this sheet; nothing switches it here.
    private var mode: Mode { initialMode }

    private enum Selection: Equatable {
        case candidate(String)
        case stop(Int)
    }

    private var anchors: [JourneyViewModel.ReplanAnchor] { session.replanAnchors }

    /// The default: stops behind the train are offered but never preselected.
    private var nextAnchor: JourneyViewModel.ReplanAnchor? {
        anchors.first { !$0.isPast } ?? anchors.first
    }

    private var anchor: JourneyViewModel.ReplanAnchor? {
        guard let anchorIndex else { return nextAnchor }
        return anchors.first { $0.stationIndex == anchorIndex } ?? nextAnchor
    }

    private var walkingSpeed: WalkingSpeed {
        WalkingSpeed(rawValue: walkingSpeedRaw) ?? .normal
    }

    private var destination: Station? {
        session.journey.journeyStations.last
    }

    /// The arrival the change is measured against.
    private var currentArrival: Date? {
        session.positionState?.estimatedArrival
    }

    var body: some View {
        NavigationStack {
            Group {
                if anchors.isEmpty {
                    unavailableState
                } else {
                    content
                }
            }
            .navigationTitle("Replan.Title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
            .navigationDestination(isPresented: $searchingStation) {
                StationSearchSelectionView(
                    lines: viewModel.availableLines,
                    title: "StationSearch.Title.To",
                    mergesStations: true
                ) { hit in
                    searchingStation = false
                    offRouteDestination = hit.station
                    selection = nil
                    search(destination: hit.station)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            anchorIndex = initialAnchorIndex ?? nextAnchor?.stationIndex
            searchIfNeeded()
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        List {
            Section {
                anchorRow
            } header: {
                Text("Replan.Anchor.Header")
            }

            switch mode {
            case .train: trainSection
            case .destination: destinationSection
            }
        }
        .listStyle(.insetGrouped)
        .safeAreaInset(edge: .bottom) {
            if let applyAction {
                confirmBar(applyAction)
            }
        }
        .onChange(of: anchorIndex) { _, _ in
            selection = nil
            searchIfNeeded()
        }
    }

    // MARK: - Anchor Picker

    @ViewBuilder
    private var anchorRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(anchors) { candidate in
                    let isSelected = candidate.stationIndex == anchor?.stationIndex
                    Button {
                        anchorIndex = candidate.stationIndex
                    } label: {
                        HStack(spacing: 8) {
                            if !candidate.station.stationCode.isEmpty {
                                StationNumberBadge(
                                    code: candidate.station.stationCode,
                                    color: session.currentLineColor,
                                    size: .regular,
                                    stationName: candidate.station.name,
                                    styleOverride: session.journey.line.badgeStyleId
                                )
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(candidate.station.localizedName)
                                    .scaledFont(size: 15, weight: .bold)
                                    .lineLimit(1)
                                Group {
                                    if candidate.isPast {
                                        Text("Replan.PassedStop")
                                    } else if candidate.stationIndex == nextAnchor?.stationIndex {
                                        Text("Replan.NextStop")
                                    } else {
                                        Text(verbatim: timeString(candidate.time))
                                    }
                                }
                                .scaledFont(size: 11, weight: .semibold)
                                .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
                            }
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .opacity(candidate.isPast && !isSelected ? 0.6 : 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .listRowInsets(EdgeInsets())
    }

    // MARK: - Alternative Trains

    @ViewBuilder
    private var trainSection: some View {
        Section {
            if isSearching {
                HStack {
                    ProgressView()
                    Text("Replan.Searching")
                        .scaledFont(size: 13)
                        .foregroundStyle(.secondary)
                }
            } else if candidates.isEmpty {
                Text("Replan.NoAlternatives")
                    .scaledFont(size: 13)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(candidates) { candidate in
                    candidateRow(candidate)
                }
            }
        } header: {
            if let anchor, let destination {
                Text("Replan.Trains.Header \(anchor.station.localizedName) \(destination.localizedName)")
            }
        }
    }

    @ViewBuilder
    private func candidateRow(_ candidate: TrainCandidate) -> some View {
        let isSelected = selection == .candidate(candidate.id)
        Button {
            selection = .candidate(candidate.id)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    WrappingRow(spacing: 8) {
                        Text("\(displayTime(candidate.departureTime)) → \(displayTime(candidate.arrivalTime))")
                            .scaledFont(size: 16, weight: .bold, design: .rounded)
                        deltaPill(for: candidate.arrivalDate)
                    }

                    WrappingRow(spacing: 6) {
                        if let leg = candidate.legs.first {
                            Text(leg.service.trainType.localizedDisplayName)
                                .scaledFont(size: 10, weight: .bold)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(JourneyViewModel.serviceLine(leg).color)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .fixedSize()
                        }
                        Group {
                            Text("Candidate.Duration \(candidate.durationMinutes)")
                            if candidate.transferCount > 0 {
                                Text("Candidate.Transfers \(candidate.transferCount)")
                            }
                        }
                        .scaledFont(size: 11)
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .scaledFont(size: 24)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Change Destination

    @ViewBuilder
    private var destinationSection: some View {
        if let anchor {
            let onward = session.onwardStops(from: anchor)

            if !onward.isEmpty {
                Section {
                    ForEach(onward) { stop in
                        stopRow(stop)
                    }
                } header: {
                    Text("Replan.Onward.Header")
                } footer: {
                    Text("Replan.Onward.Footer")
                }
            }

            Section {
                Button {
                    searchingStation = true
                } label: {
                    Label("Replan.SearchOtherStation", systemImage: "magnifyingglass")
                }

                if let offRouteDestination {
                    if isSearching {
                        HStack {
                            ProgressView()
                            Text("Replan.Searching")
                                .scaledFont(size: 13)
                                .foregroundStyle(.secondary)
                        }
                    } else if candidates.isEmpty {
                        Text("Replan.NoRoute \(offRouteDestination.localizedName)")
                            .scaledFont(size: 13)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(candidates) { candidate in
                            candidateRow(candidate)
                        }
                    }
                }
            } header: {
                if let offRouteDestination {
                    Text(verbatim: offRouteDestination.localizedName)
                }
            }
        }
    }

    @ViewBuilder
    private func stopRow(_ stop: JourneyViewModel.ReplanAnchor) -> some View {
        let isSelected = selection == .stop(stop.stationIndex)
        Button {
            selection = .stop(stop.stationIndex)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    WrappingRow(spacing: 8) {
                        Text(stop.station.localizedName)
                            .scaledFont(size: 16, weight: .semibold)
                        deltaPill(for: stop.time)
                    }
                    Text(verbatim: timeString(stop.time))
                        .scaledFont(size: 11, design: .rounded)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .scaledFont(size: 24)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Confirm Bar

    /// Nil until something is picked; the row already shows its time and delta.
    private var applyAction: (() -> Void)? {
        guard let anchor, let selection else { return nil }
        switch selection {
        case .candidate(let id):
            guard let candidate = candidates.first(where: { $0.id == id }) else { return nil }
            return { viewModel.replan(session, from: anchor, to: candidate) }
        case .stop(let index):
            guard let stop = session.onwardStops(from: anchor).first(where: { $0.stationIndex == index })
            else { return nil }
            return { session.changeDestination(to: stop) }
        }
    }

    @ViewBuilder
    private func confirmBar(_ apply: @escaping () -> Void) -> some View {
        Button {
            apply()
            dismiss()
        } label: {
            Text("Replan.Apply")
                .scaledFont(size: 16, weight: .bold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    // MARK: - Empty State

    @ViewBuilder
    private var unavailableState: some View {
        ContentUnavailableView {
            Label("Replan.Unavailable.Title", systemImage: "arrow.triangle.branch")
        } description: {
            Text("Replan.Unavailable.Description")
        }
    }

    // MARK: - Search

    private func searchIfNeeded() {
        searchTask?.cancel()
        searchTask = nil
        isSearching = false
        switch mode {
        case .train:
            guard let destination else { return }
            search(destination: destination)
        case .destination:
            if let offRouteDestination {
                search(destination: offRouteDestination)
            } else {
                candidates = []
            }
        }
    }

    private func search(destination: Station) {
        searchTask?.cancel()
        guard let anchor else { return }
        candidates = []
        isSearching = true
        searchTask = Task {
            let found = await viewModel.replanCandidates(
                from: anchor,
                to: destination,
                transferMinutes: walkingSpeed.transferMinutes,
                walkPace: walkingSpeed.paceMultiplier,
                priority: RoutePriority(rawValue: routePriorityRaw) ?? .balanced
            )
            #if DEBUG
            await ScreenshotStaging.holdSearchResults("replan")
            #endif
            guard !Task.isCancelled else { return }
            candidates = found
            isSearching = false
        }
    }

    // MARK: - Formatting

    private func deltaMinutes(to arrival: Date) -> Int {
        guard let currentArrival else { return 0 }
        return Int((arrival.timeIntervalSince(currentArrival) / 60).rounded())
    }

    @ViewBuilder
    private func deltaPill(for arrival: Date) -> some View {
        let delta = deltaMinutes(to: arrival)
        Group {
            if delta > 0 {
                Text("Replan.Delta.Later \(delta)")
            } else if delta < 0 {
                Text("Replan.Delta.Earlier \(-delta)")
            } else {
                Text("Replan.Delta.Same")
            }
        }
        .scaledFont(size: 11, weight: .bold, design: .rounded)
        .foregroundStyle(deltaColor(delta))
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(deltaColor(delta).opacity(0.15), in: Capsule())
        .fixedSize()
    }

    private func deltaColor(_ minutes: Int) -> Color {
        minutes == 0 ? .secondary : (minutes > 0 ? .red : .green)
    }

    /// Rail times can read 24:xx; show them on a 24-hour clock as-is.
    private func displayTime(_ railTime: String) -> String {
        guard let secs = TimetableEntry.parseRailTime(railTime) else { return railTime }
        let normalized = secs % (24 * 3600)
        return String(format: "%02d:%02d", normalized / 3600, (normalized % 3600) / 60)
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo")
        return formatter.string(from: date)
    }
}
