import Foundation

// The journey engine: plan a route, sample it by distance, read the forecast where and when
// you will actually be at each point, and say whether (and when) to leave.
// Everything here is plain data so it can be tested without MapKit or WeatherKit.

public enum TravelMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case car
    case walking
    case cycling

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .car: "car.fill"
        case .walking: "figure.walk"
        case .cycling: "bicycle"
        }
    }

    /// Distance between weather samples. Slow modes see more change per kilometre.
    var sampleSpacingMeters: Double {
        switch self {
        case .car: 12_000
        case .walking: 1_200
        case .cycling: 2_500
        }
    }

    /// People on foot or on a bike feel the weather; people in a car mostly see it.
    public var isExposed: Bool { self != .car }
}

public struct JourneyCoordinate: Hashable, Codable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Great-circle distance in metres.
    public func distance(to other: JourneyCoordinate) -> Double {
        let r = 6_371_000.0
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// A ~11 km grid cell. Points in the same cell share one forecast request.
    var weatherCell: JourneyCoordinate {
        JourneyCoordinate(latitude: (latitude * 10).rounded() / 10, longitude: (longitude * 10).rounded() / 10)
    }
}

/// One hour of forecast at one place.
public struct JourneyHour: Equatable, Sendable {
    public let date: Date
    public let temperatureCelsius: Double
    public let apparentTemperatureCelsius: Double
    public let precipitationChance: Double
    public let precipitationMillimetersPerHour: Double
    public let windSpeedKph: Double
    public let windGustKph: Double?
    public let visibilityKm: Double?
    public let conditionCode: String
    public let symbolName: String
    public let isDaylight: Bool

    public init(
        date: Date,
        temperatureCelsius: Double,
        apparentTemperatureCelsius: Double,
        precipitationChance: Double,
        precipitationMillimetersPerHour: Double,
        windSpeedKph: Double,
        windGustKph: Double?,
        visibilityKm: Double?,
        conditionCode: String,
        symbolName: String,
        isDaylight: Bool
    ) {
        self.date = date
        self.temperatureCelsius = temperatureCelsius
        self.apparentTemperatureCelsius = apparentTemperatureCelsius
        self.precipitationChance = precipitationChance
        self.precipitationMillimetersPerHour = precipitationMillimetersPerHour
        self.windSpeedKph = windSpeedKph
        self.windGustKph = windGustKph
        self.visibilityKm = visibilityKm
        self.conditionCode = conditionCode
        self.symbolName = symbolName
        self.isDaylight = isDaylight
    }
}

/// A route as the router returns it: geometry and Apple Maps' travel time, nothing invented.
public struct JourneyRoute: Identifiable, Equatable, Sendable {
    public let id: Int
    public let name: String
    public let distanceMeters: Double
    public let expectedTravelTime: TimeInterval
    public let coordinates: [JourneyCoordinate]

    public init(id: Int, name: String, distanceMeters: Double, expectedTravelTime: TimeInterval, coordinates: [JourneyCoordinate]) {
        self.id = id
        self.name = name
        self.distanceMeters = distanceMeters
        self.expectedTravelTime = expectedTravelTime
        self.coordinates = coordinates
    }
}

/// A point along the route where we read the weather.
public struct JourneySample: Equatable, Sendable {
    public let coordinate: JourneyCoordinate
    public let distanceFromStart: Double
    /// Seconds after departure that you reach this point.
    public let offset: TimeInterval

    public init(coordinate: JourneyCoordinate, distanceFromStart: Double, offset: TimeInterval) {
        self.coordinate = coordinate
        self.distanceFromStart = distanceFromStart
        self.offset = offset
    }
}

public enum HazardKind: String, CaseIterable, Codable, Sendable {
    case storm
    case ice
    case snow
    case heavyRain
    case rain
    case wind
    case fog
    case heat
    case cold
    case dark
}

public enum HazardLevel: Int, Comparable, Codable, Sendable {
    case caution = 1
    case danger = 2

    public static func < (lhs: HazardLevel, rhs: HazardLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct JourneyHazard: Hashable, Codable, Sendable {
    public let kind: HazardKind
    public let level: HazardLevel

    public init(kind: HazardKind, level: HazardLevel) {
        self.kind = kind
        self.level = level
    }
}

/// What it will be like at one sample, at the time you get there.
public struct SampleOutlook: Equatable, Sendable {
    public let sample: JourneySample
    public let arrival: Date
    /// Nil when no forecast could be read for this point. Never filled with a guess.
    public let hour: JourneyHour?
    public let hazards: [JourneyHazard]
    public let score: Int?
}

/// The whole route for one departure time.
public struct JourneyAssessment: Equatable, Sendable {
    public let departure: Date
    public let arrival: Date
    public let outlooks: [SampleOutlook]
    /// 0–100, or nil when not a single point had a forecast.
    public let score: Int?

    /// Every hazard on the way, worst level per kind, most serious first.
    public var hazards: [JourneyHazard] {
        var worst: [HazardKind: HazardLevel] = [:]
        for hazard in outlooks.flatMap(\.hazards) {
            worst[hazard.kind] = max(worst[hazard.kind] ?? hazard.level, hazard.level)
        }
        let order = Dictionary(uniqueKeysWithValues: HazardKind.allCases.enumerated().map { ($1, $0) })
        return worst.map { JourneyHazard(kind: $0.key, level: $0.value) }
            .sorted { lhs, rhs in
                lhs.level != rhs.level ? lhs.level > rhs.level : order[lhs.kind, default: 0] < order[rhs.kind, default: 0]
            }
    }

    /// The first point where something worth knowing happens.
    public var firstHazardOutlook: SampleOutlook? {
        outlooks.first { !$0.hazards.isEmpty }
    }

    /// Share of points with a real forecast, 0–1.
    public var coverage: Double {
        guard !outlooks.isEmpty else { return 0 }
        return Double(outlooks.filter { $0.hour != nil }.count) / Double(outlooks.count)
    }
}

/// The answer the screen leads with.
public enum JourneyAdvice: Equatable, Sendable {
    /// Conditions are fine (or as good as they get) right now.
    case goNow
    /// Waiting buys a clearly better trip.
    case leaveAt(Date, gain: Int)
    /// Rough now and no better window ahead; go prepared or don't go.
    case rough
    /// We could not read the weather along the way.
    case unknown
}
