import Foundation

public struct TrainService: Identifiable, Codable {
    public let id: String              // Train number / service ID
    public let lineId: String
    public let trainType: TrainType
    /// On a through train, timetable indices where the departure type changes.
    public private(set) var typeChanges: [Int: TrainType]?
    public let direction: Direction
    public let timetable: [TimetableEntry]
    public let destinationStationId: String
    // 当駅始発; false for through-runs entering from a connecting line.
    public let originatesAtStart: Bool
    // Off-line terminus for through-runs continuing past the line's end,
    // in every language the data carries it in.
    public var throughDestination: LocalizedText? = nil
    // The line the train is branded for when it is not the track it runs on.
    public var serviceLineId: String? = nil

    public var throughDestinationName: String? { throughDestination?.ja }
    public var throughDestinationNameEn: String? {
        throughDestination.map { $0.en.isEmpty ? $0.ja : $0.en }
    }

    public init(
        id: String,
        lineId: String,
        trainType: TrainType,
        direction: Direction,
        timetable: [TimetableEntry],
        destinationStationId: String,
        originatesAtStart: Bool = true,
        throughDestination: LocalizedText? = nil,
        serviceLineId: String? = nil
    ) {
        self.id = id
        self.lineId = lineId
        self.trainType = trainType
        self.direction = direction
        self.timetable = timetable
        self.destinationStationId = destinationStationId
        self.originatesAtStart = originatesAtStart
        self.throughDestination = throughDestination
        self.serviceLineId = serviceLineId
    }

    /// One train across consecutive runs: a loop's next circuit, or the
    /// partner line's run it carries on as. The joining stop keeps the
    /// first run's station ID, as composite lines do.
    public static func joining(_ services: [TrainService], lineId: String,
                               direction: Direction) -> TrainService? {
        guard let first = services.first, let last = services.last,
              services.allSatisfy({ !$0.timetable.isEmpty }) else { return nil }
        var entries: [TimetableEntry] = []
        var changes: [Int: TrainType] = [:]
        var previous = first.trainType
        for service in services {
            var timetable = service.timetable[...]
            if let last = entries.last, let joining = timetable.first {
                if service.trainType != previous {
                    changes[entries.count - 1] = service.trainType
                    previous = service.trainType
                }
                entries[entries.count - 1] = TimetableEntry(
                    id: last.id,
                    stationId: last.stationId,
                    arrivalTime: last.arrivalTime ?? last.departureTime,
                    departureTime: joining.departureTime ?? joining.arrivalTime,
                    arrivalDoorSide: last.arrivalDoorSide,
                    departureCarCount: joining.departureCarCount
                )
                timetable = timetable.dropFirst()
            }
            entries.append(contentsOf: timetable)
        }
        var train = TrainService(
            id: services.map(\.id).joined(separator: "+"),
            lineId: lineId,
            trainType: first.trainType,
            direction: direction,
            timetable: entries,
            destinationStationId: entries.last?.stationId ?? last.destinationStationId,
            originatesAtStart: first.originatesAtStart,
            throughDestination: last.throughDestination,
            serviceLineId: services.lazy.compactMap(\.serviceLineId).first
        )
        if !changes.isEmpty { train.typeChanges = changes }
        return train
    }

    /// The Negishi section records a Yokohama Line handoff at Higashi-Kanagawa.
    /// A train starting or terminating locally there is not a through service.
    public var isYokohamaThroughService: Bool {
        let junction = "Station:JR-East.KeihinTohoku.HigashiKanagawa"
        guard lineId == "Railway:JR-East.KeihinTohoku", timetable.count > 1 else { return false }
        return (timetable.last?.stationId == junction && (throughDestination != nil || timetable.last?.departureTime != nil))
            || (timetable.first?.stationId == junction && !originatesAtStart)
    }

    /// The early local shuttle starts at Higashi-Kanagawa with an eight-car set.
    public var usesYokohamaFormation: Bool {
        isYokohamaThroughService || (lineId == "Railway:JR-East.KeihinTohoku"
            && timetable.first?.stationId == "Station:JR-East.KeihinTohoku.HigashiKanagawa"
            && timetable.last?.stationId == "Station:JR-East.KeihinTohoku.Sakuragicho")
    }

    /// Odakyu locals also run in shorter formations. The ten-car commuter
    /// diagram applies to Chiyoda through services, including a single-line
    /// timetable that records the handoff only at Yoyogi-Uehara.
    public var isOdakyuChiyodaCommuter: Bool {
        let junction = "Station:Odakyu.Odawara.YoyogiUehara"
        guard timetable.count > 1 else { return false }
        func commuter(_ type: TrainType) -> Bool {
            switch type {
            case .local, .semiExpress, .commuterSemiExpress, .express, .rapidExpress: true
            default: false
            }
        }
        guard commuter(trainType), typeChanges?.values.allSatisfy(commuter) != false else { return false }
        if timetable.first?.stationId == junction && !originatesAtStart { return true }
        if timetable.last?.stationId == junction && throughDestination != nil { return true }

        // A joined timetable keeps the junction ID of the incoming line.
        return zip(timetable, timetable.dropFirst()).contains { a, b in
            (a.stationId == "Station:TokyoMetro.Chiyoda.YoyogiUehara" &&
             b.stationId.hasPrefix("Station:Odakyu.Odawara.")) ||
            (a.stationId == junction && b.stationId.hasPrefix("Station:TokyoMetro.Chiyoda."))
        }
    }

    public enum TrainType: String, Codable, Sendable, CaseIterable {
        case local = "Local"
        case semiExpress = "SemiExpress"
        case sectionSemiExpress = "SectionSemiExpress"
        case rapid = "Rapid"
        case sectionRapid = "SectionRapid"
        case commuterRapid = "CommuterRapid"
        case specialRapid = "SpecialRapid"
        case express = "Express"
        case sectionExpress = "SectionExpress"
        case rapidExpress = "RapidExpress"
        case commuterExpress = "CommuterExpress"
        case commuterSemiExpress = "CommuterSemiExpress"
        case liner = "Liner"
        case rapidLimitedExpress = "RapidLimitedExpress"
        case semiLimitedExpress = "SemiLimitedExpress"
        case limitedExpress = "LimitedExpress"
        case commuterLimitedExpress = "CommuterLimitedExpress"
        case other = "Other"

        // A type added to the data after this build must not fail the whole line.
        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = TrainType(rawValue: raw) ?? .other
        }

        /// The Sky Access feed uses both limited-express codes for the
        /// orange service. The same codes on the Main Line have other names.
        public func isAccessExpress(on lineId: String) -> Bool {
            guard self == .limitedExpress || self == .rapidLimitedExpress else { return false }
            return lineId.split(separator: "+").contains("Railway:Keisei.NaritaSkyAccess")
        }

        /// The raw name with its words spaced, e.g. "Commuter Rapid".
        public var spacedName: String {
            rawValue.reduce(into: "") { result, char in
                if char.isUppercase && !result.isEmpty { result.append(" ") }
                result.append(char)
            }
        }

        public var displayNameJa: String {
            switch self {
            case .local: return "各停"
            case .semiExpress: return "準急"
            case .sectionSemiExpress: return "区間準急"
            case .rapid: return "快速"
            case .sectionRapid: return "区間快速"
            case .commuterRapid: return "通勤快速"
            case .specialRapid: return "特別快速"
            case .express: return "急行"
            case .sectionExpress: return "区間急行"
            case .rapidExpress: return "快速急行"
            case .commuterExpress: return "通勤急行"
            case .commuterSemiExpress: return "通勤準急"
            case .liner: return "ライナー"
            case .rapidLimitedExpress: return "快特"
            case .semiLimitedExpress: return "準特急"
            case .limitedExpress: return "特急"
            case .commuterLimitedExpress: return "通勤特急"
            case .other: return "列車"
            }
        }

        public var displayNameEn: String {
            switch self {
            case .local: return "Local"
            case .semiExpress: return "Semi Express"
            case .sectionSemiExpress: return "Section Semi Exp."
            case .rapid: return "Rapid"
            case .sectionRapid: return "Section Rapid"
            case .commuterRapid: return "Commuter Rapid"
            case .specialRapid: return "Special Rapid"
            case .express: return "Express"
            case .sectionExpress: return "Section Express"
            case .rapidExpress: return "Rapid Express"
            case .commuterExpress: return "Commuter Exp."
            case .commuterSemiExpress: return "Commuter Semi Exp."
            case .liner: return "Liner"
            case .rapidLimitedExpress: return "Rapid Ltd. Exp."
            case .semiLimitedExpress: return "Semi-Ltd. Exp."
            case .limitedExpress: return "Limited Express"
            case .commuterLimitedExpress: return "Commuter Ltd. Exp."
            case .other: return "Train"
            }
        }

        public var displayNameKo: String {
            switch self {
            case .local: return "각역정차"
            case .semiExpress: return "준급"
            case .sectionSemiExpress: return "구간준급"
            case .rapid: return "쾌속"
            case .sectionRapid: return "구간쾌속"
            case .commuterRapid: return "통근쾌속"
            case .specialRapid: return "특별쾌속"
            case .express: return "급행"
            case .sectionExpress: return "구간급행"
            case .rapidExpress: return "쾌속급행"
            case .commuterExpress: return "통근급행"
            case .commuterSemiExpress: return "통근준급"
            case .liner: return "라이너"
            case .rapidLimitedExpress: return "쾌특"
            case .semiLimitedExpress: return "준특급"
            case .limitedExpress: return "특급"
            case .commuterLimitedExpress: return "통근특급"
            case .other: return "열차"
            }
        }

        public var displayNameZhHans: String {
            switch self {
            case .local: return "各站停车"
            case .semiExpress: return "准急"
            case .sectionSemiExpress: return "区间准急"
            case .rapid: return "快速"
            case .sectionRapid: return "区间快速"
            case .commuterRapid: return "通勤快速"
            case .specialRapid: return "特别快速"
            case .express: return "急行"
            case .sectionExpress: return "区间急行"
            case .rapidExpress: return "快速急行"
            case .commuterExpress: return "通勤急行"
            case .commuterSemiExpress: return "通勤准急"
            case .liner: return "Liner"
            case .rapidLimitedExpress: return "快特"
            case .semiLimitedExpress: return "准特急"
            case .limitedExpress: return "特急"
            case .commuterLimitedExpress: return "通勤特急"
            case .other: return "列车"
            }
        }

        public var displayNameZhHant: String {
            switch self {
            case .local: return "各站停車"
            case .semiExpress: return "準急"
            case .sectionSemiExpress: return "區間準急"
            case .rapid: return "快速"
            case .sectionRapid: return "區間快速"
            case .commuterRapid: return "通勤快速"
            case .specialRapid: return "特別快速"
            case .express: return "急行"
            case .sectionExpress: return "區間急行"
            case .rapidExpress: return "快速急行"
            case .commuterExpress: return "通勤急行"
            case .commuterSemiExpress: return "通勤準急"
            case .liner: return "Liner"
            case .rapidLimitedExpress: return "快特"
            case .semiLimitedExpress: return "準特急"
            case .limitedExpress: return "特急"
            case .commuterLimitedExpress: return "通勤特急"
            case .other: return "列車"
            }
        }

        public var localizedDisplayName: String {
            let language = Locale.current.language
            switch language.languageCode?.identifier {
            case "en": return displayNameEn
            case "ko": return displayNameKo
            case "zh":
                let traditional = language.script?.identifier == "Hant"
                    || ["TW", "HK", "MO"].contains(language.region?.identifier ?? "")
                return traditional ? displayNameZhHant : displayNameZhHans
            default: return displayNameJa
            }
        }

        public var skipsStations: Bool { self != .local }
    }

    public enum Direction: String, Codable {
        case inbound = "Inbound"
        case outbound = "Outbound"
    }
}
