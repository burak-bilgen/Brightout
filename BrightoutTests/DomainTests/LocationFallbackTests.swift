import Foundation
import Testing
@testable import Brightout

/// When the device location cannot be read, the home page must never ask for the forecast at 0,0
/// (the "My Location" placeholder): that shows the middle of the Atlantic.
@MainActor
struct LocationFallbackTests {
    @Test func zeroCoordinateIsNotUsable() {
        #expect(!LocationCoordinate(latitude: 0, longitude: 0).isUsable)
        #expect(!LocationCoordinate(latitude: 95, longitude: 10).isUsable)
        #expect(!LocationCoordinate(latitude: .nan, longitude: 10).isUsable)
        #expect(LocationCoordinate(latitude: 60.17, longitude: 24.94).isUsable)
        #expect(LocationCoordinate(latitude: 0.5, longitude: -0.1).isUsable)
    }

    @Test func noLocationAndNoSavedCityFailsInsteadOfShowingTheOcean() async {
        let weather = RecordingWeatherRepository()
        let useCase = makeUseCase(weather: weather, profile: .default)

        await #expect(throws: AppError.self) {
            _ = try await useCase.execute(forceRefresh: true, targetLocation: nil)
        }
        #expect(weather.requested.isEmpty)
    }

    @Test func noLocationFallsBackToASavedCity() async throws {
        var profile = UserComfortProfile.default
        let helsinki = SavedLocation(id: "hel", name: "Helsinki", latitude: 60.17, longitude: 24.94)
        profile.savedLocations = [.currentLocation, helsinki]
        profile.selectedLocationID = SavedLocation.currentLocation.id
        let weather = RecordingWeatherRepository()
        let useCase = makeUseCase(weather: weather, profile: profile)

        _ = try await useCase.execute(forceRefresh: true, targetLocation: nil)

        #expect(weather.requested == [LocationCoordinate(latitude: 60.17, longitude: 24.94)])
    }

    @Test func cachedOceanForecastIsNotReused() async {
        let weather = RecordingWeatherRepository()
        let ocean = try? await MockWeatherRepository().fetchWeather(for: LocationCoordinate(latitude: 0, longitude: 0))
        let cache = InMemoryCache(snapshot: ocean)
        let useCase = makeUseCase(weather: weather, profile: .default, cache: cache)

        await #expect(throws: AppError.self) {
            _ = try await useCase.execute(forceRefresh: false, targetLocation: nil)
        }
    }

    private func makeUseCase(
        weather: RecordingWeatherRepository,
        profile: UserComfortProfile,
        cache: InMemoryCache? = nil
    ) -> DefaultLoadHomeRecommendationUseCase {
        let cache = cache ?? InMemoryCache(snapshot: nil)
        return DefaultLoadHomeRecommendationUseCase(
            locationRepository: DeniedLocationRepository(),
            weatherRepository: weather,
            weatherCacheRepository: cache,
            preferencesRepository: FixedPreferences(profile: profile),
            weatherDecisionEngine: DefaultWeatherDecisionEngine(
                activityWindowScoringEngine: DefaultActivityWindowScoringEngine(),
                outfitDecisionEngine: DefaultOutfitDecisionEngine()
            ),
            dateProvider: SystemDateProvider()
        )
    }
}

private final class DeniedLocationRepository: LocationRepository {
    func requestAuthorization() async -> LocationAuthorizationStatus { .denied }
    func getCurrentLocation() async throws -> LocationCoordinate { throw AppError.locationPermissionDenied }
}

private final class RecordingWeatherRepository: WeatherRepository, @unchecked Sendable {
    private(set) var requested: [LocationCoordinate] = []
    private let inner = MockWeatherRepository()

    func fetchWeather(for location: LocationCoordinate) async throws -> WeatherSnapshot {
        requested.append(location)
        return try await inner.fetchWeather(for: location)
    }
}

private final class InMemoryCache: WeatherCacheRepository {
    private var snapshot: WeatherSnapshot?
    init(snapshot: WeatherSnapshot?) { self.snapshot = snapshot }
    func loadLatest() async throws -> WeatherSnapshot? { snapshot }
    func save(_ snapshot: WeatherSnapshot) async throws { self.snapshot = snapshot }
    func deleteAll() async throws { snapshot = nil }
}

private final class FixedPreferences: PreferencesRepository {
    private var profile: UserComfortProfile
    init(profile: UserComfortProfile) { self.profile = profile }
    func loadProfile() async throws -> UserComfortProfile { profile }
    func saveProfile(_ profile: UserComfortProfile) async throws { self.profile = profile }
    func isOnboardingCompleted() async throws -> Bool { true }
    func setOnboardingCompleted(_ completed: Bool) async throws {}
    func deleteAll() async throws {}
}
