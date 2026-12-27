import Foundation
import CoreLocation
import Backbone

// MARK: - Walk Place

/// Where a trip starts or ends when that isn't a station.
nonisolated struct WalkPlace {
    /// Nil for the rider's own location.
    let name: String?
    let point: WalkPoint

    init(name: String?, location: CLLocation) {
        self.name = name
        point = WalkPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    var localizedName: String {
        name ?? String(localized: "StationSearch.CurrentLocation")
    }
}

// MARK: - Journey Walk

/// The walk from a place to the first station, or from the last station to a place.
nonisolated struct JourneyWalk {
    enum Kind {
        case toStation, fromStation
    }

    let kind: Kind
    let place: WalkPlace
    let station: Station
    let stationPoint: WalkPoint
    /// The search's estimate, station access included.
    let seconds: Int
    /// Scales a map route's walking time to the rider's pace.
    let paceMultiplier: Double

    init?(_ kind: Kind, place: WalkPlace?, station: Station, access: PlaceAccess?, speed: WalkingSpeed) {
        guard let place, let access,
              let latitude = station.latitude ?? access.station.latitude,
              let longitude = station.longitude ?? access.station.longitude
        else { return nil }
        self.kind = kind
        self.place = place
        self.station = station
        stationPoint = WalkPoint(latitude: latitude, longitude: longitude)
        seconds = access.seconds
        paceMultiplier = speed == .none ? 1 : speed.paceMultiplier
    }

    var origin: WalkPoint { kind == .toStation ? place.point : stationPoint }
    var destination: WalkPoint { kind == .toStation ? stationPoint : place.point }
}
