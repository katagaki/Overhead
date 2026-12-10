import Foundation
import AppIntents
import CoreSpotlight
import Backbone

// MARK: - Station

@available(iOS 27.3, *)
struct StationEntity: IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Intent.Station.Type")
    static let defaultQuery = StationEntityQuery()

    let id: String

    @Property(title: "Intent.Station.Name", description: "Intent.Station.Name.Description",
              indexingKey: \.displayName)
    var name: String

    @Property(title: "Intent.Station.OtherNames", description: "Intent.Station.OtherNames.Description",
              indexingKey: \.alternateNames)
    var otherNames: [String]

    @Property(title: "Intent.Station.Lines", description: "Intent.Station.Lines.Description",
              indexingKey: \.keywords)
    var lines: [String]

    @Property(title: "Intent.Station.Numbers", description: "Intent.Station.Numbers.Description")
    var stationNumbers: [String]

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(lines.prefix(3).joined(separator: "・"))")
    }

    init(record: SiriCatalog.StationRecord) {
        id = record.id
        let names = record.names
        name = names.localized
        let plain = SiriCatalog.withoutLongVowelMarks(names.en)
        var others: [String] = []
        for candidate in [names.ja, names.en, plain, names.ja + "駅",
                          names.en.isEmpty ? "" : names.en + " Station",
                          plain.isEmpty ? "" : plain + " Station"]
        where !candidate.isEmpty && candidate != names.localized && !others.contains(candidate) {
            others.append(candidate)
        }
        otherNames = others
        lines = record.lineNames.map(\.localized)
        stationNumbers = record.codes
    }

    var record: SiriCatalog.StationRecord? {
        SiriCatalog.snapshot.station(for: id)
    }
}

@available(iOS 27.3, *)
struct StationEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        let snapshot = SiriCatalog.snapshot
        return identifiers.compactMap { snapshot.station(for: $0).map(StationEntity.init(record:)) }
    }

    /// For Shortcuts' picker; Siri finds stations through Spotlight.
    func entities(matching string: String) async throws -> [StationEntity] {
        let query = string.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let key = JapaneseSearch.searchKey(query)
        let ranked = SiriCatalog.snapshot.stations.compactMap { record -> (Int, SiriCatalog.StationRecord)? in
            let names = [record.names.ja, record.names.en, record.names.localized]
            if names.contains(query) || names.contains(where: { JapaneseSearch.equals($0, key: key) }) {
                return (0, record)
            }
            if names.contains(where: { $0.hasPrefix(query) || JapaneseSearch.hasPrefix($0, key: key) }) {
                return (1, record)
            }
            if names.contains(where: { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }) {
                return (2, record)
            }
            return nil
        }
        return ranked.sorted { $0.0 < $1.0 }.prefix(30).map { StationEntity(record: $0.1) }
    }
}

// MARK: - Line

@available(iOS 27.3, *)
struct LineEntity: IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Intent.Line.Type")
    static let defaultQuery = LineEntityQuery()

    let id: String

    @Property(title: "Intent.Line.Name", description: "Intent.Line.Name.Description",
              indexingKey: \.displayName)
    var name: String

    @Property(title: "Intent.Line.OtherNames", description: "Intent.Line.OtherNames.Description",
              indexingKey: \.alternateNames)
    var otherNames: [String]

    @Property(title: "Intent.Line.Ends", description: "Intent.Line.Ends.Description")
    var ends: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(ends)")
    }

    init(record: SiriCatalog.LineRecord) {
        id = record.id
        let names = record.names
        name = names.localized
        var others: [String] = []
        for candidate in [names.ja, names.en, SiriCatalog.withoutLongVowelMarks(names.en)]
        where !candidate.isEmpty && candidate != names.localized && !others.contains(candidate) {
            others.append(candidate)
        }
        otherNames = others
        ends = "\(record.firstStation.localized) – \(record.lastStation.localized)"
    }
}

@available(iOS 27.3, *)
struct LineEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [LineEntity] {
        let snapshot = SiriCatalog.snapshot
        return identifiers.compactMap { snapshot.line(for: $0).map(LineEntity.init(record:)) }
    }

    func entities(matching string: String) async throws -> [LineEntity] {
        let query = string.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let key = JapaneseSearch.searchKey(query)
        return SiriCatalog.snapshot.lines.filter { record in
            [record.names.ja, record.names.en, record.names.localized].contains {
                $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    || JapaneseSearch.matches($0, key: key)
            }
        }
        .prefix(30)
        .map(LineEntity.init(record:))
    }
}

// MARK: - Favorite

@available(iOS 27.3, *)
struct FavoriteRouteEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Intent.Favorite.Type")
    static let defaultQuery = FavoriteRouteQuery()
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    let id: UUID

    @Property(title: "Intent.Favorite.Name", description: "Intent.Favorite.Name.Description")
    var name: String

    @Property(title: "Intent.Favorite.From", description: "Intent.Favorite.From.Description")
    var from: String

    @Property(title: "Intent.Favorite.To", description: "Intent.Favorite.To.Description")
    var to: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(from) → \(to)")
    }

    init(id: UUID, name: String, from: String, to: String) {
        self.id = id
        self.name = name
        self.from = from
        self.to = to
    }

    @MainActor
    static func all() -> [FavoriteRouteEntity] {
        let snapshot = SiriCatalog.snapshot
        // マイ路線 stations aren't in the catalog.
        lazy var allStations: [String: Station] = Dictionary(
            StaticTrainData.trainLines().flatMap(\.stations).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        func stationName(_ id: String) -> String {
            snapshot.station(for: id)?.names.localized ?? allStations[id]?.localizedName ?? ""
        }
        return SavedPlaceStore.load().map { place in
            let name = place.customName.isEmpty
                ? String(localized: String.LocalizationValue(place.kind.localizationKey))
                : place.customName
            return FavoriteRouteEntity(
                id: place.id,
                name: name,
                from: stationName(place.fromStationId),
                to: stationName(place.toStationId)
            )
        }
    }
}

/// A person has a handful of favorites, so they are listed rather than indexed.
@available(iOS 27.3, *)
struct FavoriteRouteQuery: EnumerableEntityQuery {
    func allEntities() async throws -> [FavoriteRouteEntity] {
        await FavoriteRouteEntity.all()
    }

    func entities(for identifiers: [UUID]) async throws -> [FavoriteRouteEntity] {
        let all = await FavoriteRouteEntity.all()
        return identifiers.compactMap { id in all.first { $0.id == id } }
    }
}

// MARK: - Journey status (returned)

@available(iOS 27.3, *)
struct JourneyStatusEntity: TransientAppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Intent.Status.Type")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Property(title: "Intent.Status.Line", description: "Intent.Status.Line.Description")
    var line: String

    @Property(title: "Intent.Status.Destination", description: "Intent.Status.Destination.Description")
    var destination: String

    @Property(title: "Intent.Status.Arrival", description: "Intent.Status.Arrival.Description")
    var arrival: Date?

    @Property(title: "Intent.Status.Delay", description: "Intent.Status.Delay.Description")
    var delayMinutes: Int

    @Property(title: "Intent.Status.DelayMeasured", description: "Intent.Status.DelayMeasured.Description")
    var delayMeasured: Bool

    @Property(title: "Intent.Status.Arrived", description: "Intent.Status.Arrived.Description")
    var hasArrived: Bool

    @Property(title: "Intent.Status.NextStation", description: "Intent.Status.NextStation.Description")
    var nextStation: String

    @Property(title: "Intent.Status.NextStationTime", description: "Intent.Status.NextStationTime.Description")
    var nextStationArrival: Date?

    @Property(title: "Intent.Status.TransferStation", description: "Intent.Status.TransferStation.Description")
    var transferStation: String?

    @Property(title: "Intent.Status.TransferLine", description: "Intent.Status.TransferLine.Description")
    var transferLine: String?

    @Property(title: "Intent.Status.TransferTime", description: "Intent.Status.TransferTime.Description")
    var transferTime: Date?

    @Property(title: "Intent.Status.Platform", description: "Intent.Status.Platform.Description")
    var boardingPlatform: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(destination)",
            subtitle: "\(arrival?.formatted(date: .omitted, time: .shortened) ?? "")"
        )
    }

    init() {
        line = ""
        destination = ""
        delayMinutes = 0
        delayMeasured = false
        hasArrived = false
        nextStation = ""
    }
}

// MARK: - Departure (returned)

@available(iOS 27.3, *)
struct DepartureEntity: TransientAppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Intent.Departure.Type")

    @Property(title: "Intent.Departure.Time", description: "Intent.Departure.Time.Description")
    var departure: Date

    @Property(title: "Intent.Departure.Minutes", description: "Intent.Departure.Minutes.Description")
    var minutesUntil: Int

    @Property(title: "Intent.Departure.Station", description: "Intent.Departure.Station.Description")
    var station: String

    @Property(title: "Intent.Departure.Line", description: "Intent.Departure.Line.Description")
    var line: String

    @Property(title: "Intent.Departure.Direction", description: "Intent.Departure.Direction.Description")
    var direction: String

    @Property(title: "Intent.Departure.TrainType", description: "Intent.Departure.TrainType.Description")
    var trainType: String

    @Property(title: "Intent.Departure.Destination", description: "Intent.Departure.Destination.Description")
    var destination: String

    @Property(title: "Intent.Departure.Platform", description: "Intent.Departure.Platform.Description")
    var platform: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(departure.formatted(date: .omitted, time: .shortened)) \(trainType) \(destination)",
            subtitle: "\(line)"
        )
    }

    init() {
        departure = .now
        minutesUntil = 0
        station = ""
        line = ""
        direction = ""
        trainType = ""
        destination = ""
    }
}
