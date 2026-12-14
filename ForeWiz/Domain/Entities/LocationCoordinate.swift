import Foundation

struct LocationCoordinate: Codable, Equatable, Sendable {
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
}
