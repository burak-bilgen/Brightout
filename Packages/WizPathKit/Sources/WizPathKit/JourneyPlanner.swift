import Foundation
@preconcurrency import MapKit

/// Where forecasts come from. The app supplies WeatherKit (or a mock in the simulator).
public protocol JourneyWeatherSource: Sendable {
    func hourlyForecast(at coordinate: JourneyCoordinate) async throws -> [JourneyHour]
}

/// Where routes come from. The default asks Apple Maps.
public protocol JourneyRouting: Sendable {
    func routes(from origin: JourneyCoordinate, to destination: JourneyCoordinate, mode: TravelMode, departure: Date) async throws -> [JourneyRoute]
}

public enum JourneyError: Error, Equatable, Sendable {
    case noRoute
    case tooFar
    case timedOut
}

/// A route with everything needed to judge any departure time.
public struct PlannedRoute: Identifiable, Equatable, Sendable {
    public var id: Int { route.id }
    public let route: JourneyRoute
    public let mode: TravelMode
    public let samples: [JourneySample]
    public let forecasts: [[JourneyHour]?]
    /// Index 0 is "leave now"; the rest are the next half-hour slots.
    public let options: [JourneyAssessment]

    public var now: JourneyAssessment { options[0] }
    public var advice: JourneyAdvice { JourneyAssessor.advice(for: options) }

    public func assessment(departingAt date: Date) -> JourneyAssessment {
        JourneyAssessor.assess(samples: samples, forecasts: forecasts, travelTime: route.expectedTravelTime, mode: mode, departure: date)
    }
}

public struct JourneyPlan: Equatable, Sendable {
    public let origin: JourneyCoordinate
    public let destination: JourneyCoordinate
    public let mode: TravelMode
    public let createdAt: Date
    /// Best route first, by the "leave now" score.
    public let routes: [PlannedRoute]
}

public final class JourneyPlanner: Sendable {
    private let routing: JourneyRouting
    private let weather: JourneyWeatherSource

    public init(routing: JourneyRouting = MapKitJourneyRouting(), weather: JourneyWeatherSource) {
        self.routing = routing
        self.weather = weather
    }

    public func plan(
        from origin: JourneyCoordinate,
        to destination: JourneyCoordinate,
        mode: TravelMode,
        now: Date = .now
    ) async throws -> JourneyPlan {
        let routes = try await routing.routes(from: origin, to: destination, mode: mode, departure: now)
        guard !routes.isEmpty else { throw JourneyError.noRoute }

        let sampled = routes.map { route in
            (route, RouteSampler.samples(along: route.coordinates, travelTime: route.expectedTravelTime, mode: mode))
        }

        // One request per grid cell, shared by every route that passes through it.
        let cells = Set(sampled.flatMap { $0.1.map(\.coordinate.weatherCell) })
        let forecastsByCell = await fetchForecasts(for: cells)

        let departures = JourneyAssessor.departureTimes(from: now)
        let planned = sampled.map { route, samples -> PlannedRoute in
            let forecasts = samples.map { forecastsByCell[$0.coordinate.weatherCell] }
            let options = departures.map {
                JourneyAssessor.assess(samples: samples, forecasts: forecasts, travelTime: route.expectedTravelTime, mode: mode, departure: $0)
            }
            return PlannedRoute(route: route, mode: mode, samples: samples, forecasts: forecasts, options: options)
        }

        let ranked = planned.sorted { lhs, rhs in
            let l = lhs.now.score ?? -1, r = rhs.now.score ?? -1
            return l != r ? l > r : lhs.route.expectedTravelTime < rhs.route.expectedTravelTime
        }
        return JourneyPlan(origin: origin, destination: destination, mode: mode, createdAt: now, routes: ranked)
    }

    private func fetchForecasts(for cells: Set<JourneyCoordinate>) async -> [JourneyCoordinate: [JourneyHour]] {
        await withTaskGroup(of: (JourneyCoordinate, [JourneyHour]?).self) { group in
            for cell in cells {
                group.addTask { [weather] in
                    (cell, try? await weather.hourlyForecast(at: cell))
                }
            }
            var result: [JourneyCoordinate: [JourneyHour]] = [:]
            for await (cell, hours) in group {
                if let hours, !hours.isEmpty { result[cell] = hours }
            }
            return result
        }
    }
}

/// Apple Maps routing with alternatives. Travel time is Apple's estimate for the departure time.
public struct MapKitJourneyRouting: JourneyRouting {
    public init() {}

    public func routes(from origin: JourneyCoordinate, to destination: JourneyCoordinate, mode: TravelMode, departure: Date) async throws -> [JourneyRoute] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: origin.latitude, longitude: origin.longitude)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: destination.latitude, longitude: destination.longitude)))
        request.transportType = switch mode {
        case .car: .automobile
        case .walking: .walking
        case .cycling: .cycling
        }
        request.departureDate = departure
        request.requestsAlternateRoutes = true

        let response: MKDirections.Response
        do {
            response = try await withTimeout(seconds: 30) {
                try await MKDirections(request: request).calculate()
            }
        } catch let error as JourneyError {
            throw error
        } catch {
            let code = (error as NSError).code
            throw code == Int(MKError.directionsNotFound.rawValue) ? JourneyError.tooFar : JourneyError.noRoute
        }

        return response.routes.prefix(3).enumerated().map { index, route in
            let polyline = route.polyline
            let points = polyline.points()
            let coordinates = (0..<polyline.pointCount).map { i -> JourneyCoordinate in
                let c = points[i].coordinate
                return JourneyCoordinate(latitude: c.latitude, longitude: c.longitude)
            }
            return JourneyRoute(
                id: index,
                name: route.name,
                distanceMeters: route.distance,
                expectedTravelTime: route.expectedTravelTime,
                coordinates: coordinates
            )
        }
    }

    private func withTimeout<T: Sendable>(seconds: Double, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw JourneyError.timedOut
            }
            guard let result = try await group.next() else { throw JourneyError.timedOut }
            group.cancelAll()
            return result
        }
    }
}
