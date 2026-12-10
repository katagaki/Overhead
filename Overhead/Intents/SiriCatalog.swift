import Foundation
import CoreSpotlight
import AppIntents
import os
import Backbone

/// Stations grouped by physical place, and lines, flattened for Siri and Spotlight.
nonisolated enum SiriCatalog {

    struct StationRecord: Sendable {
        let id: String
        let memberIds: [String]
        let names: LocalizedText
        let codes: [String]
        let lineIds: [String]
        let lineNames: [LocalizedText]
    }

    struct LineRecord: Sendable {
        let id: String
        let names: LocalizedText
        let firstStation: LocalizedText
        let lastStation: LocalizedText
    }

    struct Snapshot: Sendable {
        let stations: [StationRecord]
        let lines: [LineRecord]
        fileprivate let stationByMember: [String: Int]
        fileprivate let lineById: [String: Int]

        func station(for id: String) -> StationRecord? {
            stationByMember[id].map { stations[$0] }
        }

        func line(for id: String) -> LineRecord? {
            lineById[id].map { lines[$0] }
        }

        /// Bumped when the entities' indexed fields change shape.
        static let schema = 2

        /// A stable digest of what is indexed, so unchanged data is not re-indexed.
        var signature: String {
            // FNV-1a: Hasher is seeded per launch, which would re-index every time.
            var hash: UInt64 = 0xcbf29ce484222325
            func mix(_ text: String) {
                for byte in text.utf8 {
                    hash = (hash ^ UInt64(byte)) &* 0x100000001b3
                }
            }
            func mix(_ names: LocalizedText) {
                [names.ja, names.en, names.ko, names.zhHans, names.zhHant].forEach(mix)
            }
            for station in stations {
                mix(station.id)
                mix(station.names)
                station.codes.forEach(mix)
                station.lineIds.forEach(mix)
                station.lineNames.forEach(mix)
            }
            for line in lines {
                mix(line.id)
                mix(line.names)
                mix(line.firstStation)
                mix(line.lastStation)
            }
            return "\(Self.schema).\(stations.count).\(lines.count).\(String(hash, radix: 16))"
        }
    }

    private struct Cache {
        var snapshot: Snapshot?
        var generation = 0
    }

    private static let cache = OSAllocatedUnfairLock(initialState: Cache())

    static var snapshot: Snapshot {
        let (cached, generation) = cache.withLock { ($0.snapshot, $0.generation) }
        if let cached { return cached }
        let built = build()
        // Data that changed during the build leaves the next caller to build again.
        cache.withLock { if $0.generation == generation { $0.snapshot = built } }
        return built
    }

    static func invalidate() {
        cache.withLock {
            $0.snapshot = nil
            $0.generation += 1
        }
    }

    /// Hepburn romaji as people type and speak it: "Higashi-fuchū" also as "Higashi-fuchu".
    static func withoutLongVowelMarks(_ text: String) -> String {
        text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
    }

    static func lineNames(_ line: TrainLine) -> LocalizedText {
        LocalizedText(ja: line.name, en: line.nameEn, ko: line.nameKo,
                      zhHans: line.nameZhHans, zhHant: line.nameZhHant)
    }

    /// Catalog lines only: マイ路線 stay private, and stitched 直通 lines repeat their parts.
    static func indexableLines() -> [TrainLine] {
        StaticTrainData.trainLines().filter { !$0.isCustom && !$0.id.contains("+") }
    }

    private static func build() -> Snapshot {
        let lines = indexableLines()

        struct Group {
            var representative: Station
            var members: [Station]
            var lines: [TrainLine]
        }
        var groups: [Group] = []
        var groupsByName: [String: [Int]] = [:]
        for line in lines {
            for station in line.stations {
                let candidates = groupsByName[station.name] ?? []
                if let index = candidates.first(where: {
                    StationLinks.isSamePlace(groups[$0].representative, station)
                }) {
                    groups[index].members.append(station)
                    if !groups[index].lines.contains(where: { $0.id == line.id }) {
                        groups[index].lines.append(line)
                    }
                } else {
                    groupsByName[station.name, default: []].append(groups.count)
                    groups.append(Group(representative: station, members: [station], lines: [line]))
                }
            }
        }

        var stationByMember: [String: Int] = [:]
        let stations = groups.enumerated().map { index, group -> StationRecord in
            let memberIds = Array(Set(group.members.map(\.id))).sorted()
            memberIds.forEach { stationByMember[$0] = index }
            var codes: [String] = []
            for code in group.members.map(\.stationCode) where !code.isEmpty && !codes.contains(code) {
                codes.append(code)
            }
            return StationRecord(
                // The smallest member id, so the entity keeps its id when line order changes.
                id: memberIds[0],
                memberIds: memberIds,
                names: group.representative.names,
                codes: codes,
                lineIds: group.lines.map(\.id),
                lineNames: group.lines.map(lineNames)
            )
        }

        var lineById: [String: Int] = [:]
        let lineRecords = lines.enumerated().compactMap { index, line -> LineRecord? in
            guard let first = line.stations.first, let last = line.stations.last else { return nil }
            return LineRecord(id: line.id, names: lineNames(line),
                              firstStation: first.names, lastStation: last.names)
        }
        for (index, record) in lineRecords.enumerated() { lineById[record.id] = index }

        return Snapshot(stations: stations, lines: lineRecords,
                        stationByMember: stationByMember, lineById: lineById)
    }
}

/// Keeps the Spotlight semantic index in step with the installed line data.
@available(iOS 27.3, *)
nonisolated enum SiriIndexer {

    private static let signatureKey = "siri.indexSignature"
    private static let observer = OSAllocatedUnfairLock<NSObjectProtocol?>(initialState: nil)

    static func start() {
        observer.withLock { token in
            guard token == nil else { return }
            token = NotificationCenter.default.addObserver(
                forName: StaticTrainData.didChangeNotification, object: nil, queue: nil
            ) { _ in
                SiriCatalog.invalidate()
                scheduleRefresh()
            }
        }
        scheduleRefresh()
    }

    private static let pending = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    /// Line updates arrive in bursts; only the last one in a quiet second indexes.
    private static func scheduleRefresh() {
        let task = Task.detached(priority: .background) {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await refresh()
        }
        pending.withLock { previous in
            previous?.cancel()
            previous = task
        }
    }

    private static func refresh() async {
        let snapshot = SiriCatalog.snapshot
        guard !snapshot.stations.isEmpty else { return }
        let signature = snapshot.signature + "|" + Locale.current.identifier
        guard UserDefaults.standard.string(forKey: signatureKey) != signature else { return }

        let index = CSSearchableIndex.default()
        do {
            try await index.deleteAppEntities(ofType: StationEntity.self)
            try await index.deleteAppEntities(ofType: LineEntity.self)
            try await index.indexAppEntities(snapshot.stations.map(StationEntity.init(record:)))
            try await index.indexAppEntities(snapshot.lines.map(LineEntity.init(record:)))
            UserDefaults.standard.set(signature, forKey: signatureKey)
        } catch {
            #if DEBUG
            NSLog("[OverheadSiri] indexing failed: %@", String(describing: error))
            #endif
        }
    }
}
