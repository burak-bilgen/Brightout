import CoreLocation
import Foundation
import OSLog
import WeatherKit

/// Shares WeatherKit requests per place instead of blocking them.
///
/// The old limiter allowed one request every 30 seconds for the whole app, so switching cities, pulling
/// to refresh or coming back from Control Center within that time failed and fell back to another
/// city's cached forecast. Now a request for a place that is already in flight is joined, and a place
/// fetched in the last minute is answered from memory. Other places are never held back.
actor WeatherRequestCoalescer {
    private struct Recent {
        let snapshot: WeatherSnapshot
        let at: Date
    }

    private var inFlight: [String: Task<WeatherSnapshot, any Error>] = [:]
    private var recent: [String: Recent] = [:]
    private let reuseInterval: TimeInterval

    init(reuseInterval: TimeInterval = 60) {
        self.reuseInterval = reuseInterval
    }

    func snapshot(
        for location: LocationCoordinate,
        now: Date,
        fetch: @escaping @Sendable () async throws -> WeatherSnapshot
    ) async throws -> WeatherSnapshot {
        let key = location.cellKey
        if let cached = recent[key], now.timeIntervalSince(cached.at) < reuseInterval, now >= cached.at {
            return cached.snapshot
        }
        if let running = inFlight[key] {
            return try await running.value
        }
        let task = Task { try await fetch() }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let snapshot = try await task.value
        recent[key] = Recent(snapshot: snapshot, at: now)
        return snapshot
    }
}

/// The IANA time zone of a place, looked up once per place.
actor TimeZoneResolver {
    static let shared = TimeZoneResolver()
    private var known: [String: String] = [:]

    func identifier(for location: LocationCoordinate) async -> String? {
        let key = location.cellKey
        if let known = known[key] { return known }
        let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
        guard let zone = try? await CLGeocoder().reverseGeocodeLocation(clLocation).first?.timeZone else {
            return nil
        }
        known[key] = zone.identifier
        return zone.identifier
    }
}

final class WeatherKitWeatherRepository: WeatherRepository {
    private let service: WeatherService
    private let dateProvider: DateProvider
    private let coalescer: WeatherRequestCoalescer
    private static let sharedCoalescer = WeatherRequestCoalescer()

    init(
        service: WeatherService = .shared,
        dateProvider: DateProvider = SystemDateProvider(),
        coalescer: WeatherRequestCoalescer? = nil
    ) {
        self.service = service
        self.dateProvider = dateProvider
        self.coalescer = coalescer ?? Self.sharedCoalescer
    }

    func fetchWeather(for location: LocationCoordinate) async throws -> WeatherSnapshot {
        let service = service
        let now = dateProvider.now
        return try await coalescer.snapshot(for: location, now: now) {
            try await Self.fetch(location: location, service: service, fetchedAt: now)
        }
    }

    private static func fetch(
        location: LocationCoordinate,
        service: WeatherService,
        fetchedAt: Date
    ) async throws -> WeatherSnapshot {
        do {
            let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
            AppLogger.weather.info("Fetching WeatherKit forecast")
            async let zone = TimeZoneResolver.shared.identifier(for: location)
            let weather = try await service.weather(for: clLocation)
            let attribution = try? await makeAttributionInfo(service: service)
            AppLogger.weather.info("WeatherKit forecast fetched successfully")

            return WeatherMapper.snapshot(
                from: weather,
                location: location,
                fetchedAt: fetchedAt,
                attribution: attribution
            ).with(timeZoneIdentifier: await zone)
        } catch WeatherError.permissionDenied {
            let bundleID = Bundle.main.bundleIdentifier ?? "unknown"
            let message = "WeatherKit permission denied for bundle: \(bundleID). " +
                "Check App ID WeatherKit capability and provisioning."
            AppLogger.weather.error("\(message)")
            throw AppError.weatherKitPermissionMissing
        } catch WeatherError.unknown {
            AppLogger.weather.error("WeatherKit failed with WeatherError.unknown")
            throw AppError.weatherKitFailed(L10n.text("error_weatherkit_unknown"))
        } catch {
            let diagnostic = Self.diagnosticDescription(for: error)
            AppLogger.weather.error("WeatherKit request failed: \(diagnostic, privacy: .private)")
            if Self.isAuthenticationFailure(diagnostic) {
                throw AppError.weatherKitPermissionMissing
            }
            throw AppError.weatherKitFailed(diagnostic)
        }
    }

    private static func makeAttributionInfo(service: WeatherService) async throws -> WeatherAttributionInfo {
        let attribution = try await service.attribution
        return WeatherAttributionInfo(
            serviceName: attribution.serviceName,
            legalPageURLString: attribution.legalPageURL.absoluteString,
            legalAttributionText: attribution.legalAttributionText
        )
    }

    private static func diagnosticDescription(for error: any Error) -> String {
        let localizedDescription = error.localizedDescription
        let reflectedDescription = String(reflecting: error)

        guard localizedDescription != reflectedDescription else {
            return localizedDescription
        }

        return "\(localizedDescription) (\(reflectedDescription))"
    }

    private static func isAuthenticationFailure(_ diagnostic: String) -> Bool {
        diagnostic.contains("WDSJWTAuthenticatorServiceListener.Errors")
        || diagnostic.contains("invalidAuthorization")
        || diagnostic.contains("401")
    }
}
