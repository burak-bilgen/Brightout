import Foundation

struct LocationCoordinate: Codable, Equatable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double
}

extension LocationCoordinate {
    /// False for out-of-range values and for 0,0. Nobody checks the weather from the Gulf of Guinea:
    /// 0,0 is what an unresolved location looks like, and asking for its forecast shows an ocean.
    var isUsable: Bool {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { return false }
        return !(abs(latitude) < 0.0001 && abs(longitude) < 0.0001)
    }

    /// Roughly the same place: within `kilometers` of each other. Used to match a cached forecast
    /// to the place being asked for, so one city's weather is never shown under another's name.
    func isNear(_ other: LocationCoordinate, kilometers: Double = 3) -> Bool {
        let kmPerDegree = 111.0
        let dLat = (latitude - other.latitude) * kmPerDegree
        var dLonDegrees = abs(longitude - other.longitude)
        if dLonDegrees > 180 { dLonDegrees = 360 - dLonDegrees }
        let dLon = dLonDegrees * kmPerDegree * cos((latitude + other.latitude) / 2 * .pi / 180)
        return (dLat * dLat + dLon * dLon).squareRoot() <= kilometers
    }

    /// A ~1 km grid cell, the key for per-place caches and request coalescing.
    var cellKey: String {
        String(format: "%.2f,%.2f", latitude, longitude)
    }
}
