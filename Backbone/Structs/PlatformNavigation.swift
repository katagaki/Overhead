import Foundation

/// The arriving train's call, independent of the display style or simulated formation.
public struct PlatformArrival {
    public let track: String?
    public let side: PlatformGuide.DoorSide?
    public let guide: PlatformGuide?
    public let scheduledCars: Int?

    public static func resolve(stationID: String, boardingID: String, service: TrainService,
                               day: ServiceDay) -> Self? {
        guard let line = StaticTrainData.line(containingStationId: stationID, on: day.midday) else { return nil }
        return line.arrival(stationID: stationID, boardingID: boardingID, service: service, calendar: day.scheduleCalendar)
    }
}

extension StaticTrainLine {
    func arrival(stationID: String, boardingID: String, service: TrainService,
                 calendar: ScheduleCalendar) -> PlatformArrival? {
        let calls = service.timetable
        guard let origin = calls.firstIndex(where: { $0.stationId == boardingID }),
              let i = calls[(origin + 1)...].firstIndex(where: { $0.stationId == stationID }) else { return nil }
        let call = calls[i]
        let arrivingCars = calls[i - 1].departureCarCount
        // A departure board describes the arrival only for a continuing train.
        guard let direction = ascends(from: calls[i - 1].stationId, to: stationID),
              i + 1 < calls.count, let time = call.departureTime,
              ascends(from: stationID, to: calls[i + 1].stationId) == direction else {
            guard arrivingCars != nil || call.arrivalDoorSide != nil else { return nil }
            return PlatformArrival(track: nil, side: call.arrivalDoorSide, guide: nil, scheduledCars: arrivingCars)
        }
        let number = platform(atStationId: stationID, ascending: direction, departure: time, calendar: calendar)
        let track = number.flatMap { !$0.isEmpty && $0.allSatisfy(\.isNumber) ? $0 : nil }
        let side = doorSide(for: call, ascending: direction, calendar: calendar, service: service)
        let cars: Int?
        switch id {
        case "Railway:JR-East.Yamanote": cars = 11
        case "Railway:JR-East.KeihinTohoku": cars = service.usesYokohamaFormation ? 8 : 10
        case "Railway:TokyoMetro.Ginza", "Railway:MIR.TsukubaExpress", "Railway:Keisei.Matsudo": cars = 6
        case "Railway:JR-East.JobanLocal", "Railway:TokyoMetro.Chiyoda", "Railway:TWR.Rinkai": cars = 10
        case "Railway:Odakyu.Odawara": cars = service.isOdakyuChiyodaCommuter ? 10 : nil
        default: cars = nil
        }
        let guide = (arrivingCars ?? cars).flatMap {
            platformGuide(atStationId: stationID, ascending: direction, cars: $0,
                          departure: time, calendar: calendar, service: service)
        }
        guard arrivingCars != nil || track != nil || side != nil || guide?.access.isEmpty == false ||
              guide?.gates.contains(where: { $0.position != nil }) == true else { return nil }
        return PlatformArrival(track: track, side: side, guide: guide, scheduledCars: arrivingCars)
    }
}

public extension PlatformGuide {
    func gates(for point: Access) -> [Gate] {
        if point.toConnectingGate == true { return connectingGate.map { [$0] } ?? [] }
        let indices = point.sharedGateIndices ?? point.gateIndex.map { [$0] } ?? []
        return indices.compactMap { gates.indices.contains($0) ? gates[$0] : nil }
    }

    /// Prefer the selected car. Without a selection, suggest access near the train's center.
    func nearbyAccess(car: Int?) -> [Access] {
        let center = car.flatMap { (1...cars).contains($0) ? Double($0) - 0.5 : nil } ?? Double(cars) / 2
        var kinds = Set<Facility>()
        return access.sorted { abs($0.position - center) < abs($1.position - center) }.filter {
            kinds.insert($0.facility).inserted
        }
    }
}

public extension Journey {
    /// Merged calls keep the arriving station ID and the departing train's time.
    /// Always pair the original train with its own boarding ID.
    private func platformLeg(_ leg: Int) -> (String, TrainService)? {
        guard hasSchedule, !line.isCustom, leg >= 0 else { return nil }
        let run: TrainService
        if let services = legServices, services.indices.contains(leg) {
            run = services[leg]
        } else if transferStationIds.isEmpty && leg == 0 {
            run = service
        } else { return nil }
        if leg == 0 { return (boardingStationId, run) }
        guard let departures = transferDepartures, departures.indices.contains(leg - 1) else { return nil }
        return (departures[leg - 1].station.id, run)
    }

    func platformArrival(at stationID: String, leg: Int) -> PlatformArrival? {
        guard let (origin, run) = platformLeg(leg) else { return nil }
        return .resolve(stationID: stationID, boardingID: origin, service: run, day: serviceDay)
    }

    func boardingTrack(leg: Int) -> String? {
        guard let (stationID, run) = platformLeg(leg) else { return nil }
        guard let line = StaticTrainData.line(containingStationId: stationID, on: serviceDay.midday),
              let i = run.timetable.firstIndex(where: { $0.stationId == stationID }),
              i + 1 < run.timetable.count, let time = run.timetable[i].departureTime else { return nil }
        return line.boardingPlatform(atStationId: stationID, nextStationId: run.timetable[i + 1].stationId,
                                     departure: time, calendar: serviceDay.scheduleCalendar)
    }
}
