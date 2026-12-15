import Foundation

@MainActor
protocol WeatherCacheRepository {
    /// The most recently fetched forecast, for any place.
    func loadLatest() async throws -> WeatherSnapshot?
    /// The most recent forecast for this place, or nil. Never another place's forecast.
    func load(for location: LocationCoordinate) async throws -> WeatherSnapshot?
    func save(_ snapshot: WeatherSnapshot) async throws
    func deleteAll() async throws
}

extension WeatherCacheRepository {
    func load(for location: LocationCoordinate) async throws -> WeatherSnapshot? {
        guard let latest = try await loadLatest(), latest.location.isNear(location) else { return nil }
        return latest
    }
}
