@testable import Brightout
import Foundation
import SwiftData
import Testing

/// Every forecast on screen belongs to the place on screen.
///
/// The bug these pin down: add Yakutsk, pick it, the forecast "loads" but is Istanbul's; go back to
/// Istanbul and it shows Yakutsk's. Causes were one cache slot for all places and a 30-second request
/// limit shared by all places, whose failures fell back to whatever was cached.
@MainActor
struct LocationScopedWeatherTests {
    static let istanbul = LocationCoordinate(latitude: 41.0082, longitude: 28.9784)
    static let yakutsk = LocationCoordinate(latitude: 62.0355, longitude: 129.6755)

    // MARK: Use case

    @Test func freshCacheOfAnotherCityIsNotShown() async throws {
        let weather = ScriptedWeather()
        let cache = MemoryCache()
        try await cache.save(try await weather.fetchWeather(for: Self.istanbul))
        weather.requested = []

        let result = try await makeUseCase(weather: weather, cache: cache)
            .execute(forceRefresh: false, targetLocation: Self.yakutsk)

        #expect(result.usedLocation == Self.yakutsk)
        #expect(weather.requested == [Self.yakutsk])
        #expect(result.isUsingCachedWeather == false)
    }

    @Test func freshCacheOfTheSameCityIsReused() async throws {
        let weather = ScriptedWeather()
        let cache = MemoryCache()
        try await cache.save(try await weather.fetchWeather(for: Self.yakutsk))
        weather.requested = []

        let result = try await makeUseCase(weather: weather, cache: cache)
            .execute(forceRefresh: false, targetLocation: Self.yakutsk)

        #expect(result.isUsingCachedWeather)
        #expect(weather.requested.isEmpty)
    }

    @Test func failedFetchNeverFallsBackToAnotherCity() async throws {
        let weather = ScriptedWeather()
        let cache = MemoryCache()
        try await cache.save(try await weather.fetchWeather(for: Self.yakutsk))
        weather.failing = true

        await #expect(throws: AppError.self) {
            _ = try await makeUseCase(weather: weather, cache: cache)
                .execute(forceRefresh: true, targetLocation: Self.istanbul)
        }
    }

    @Test func failedFetchFallsBackToTheSameCityWithAWarning() async throws {
        let weather = ScriptedWeather()
        let cache = MemoryCache()
        try await cache.save(try await weather.fetchWeather(for: Self.istanbul))
        weather.failing = true

        let result = try await makeUseCase(weather: weather, cache: cache)
            .execute(forceRefresh: true, targetLocation: Self.istanbul)

        #expect(result.usedLocation == Self.istanbul)
        #expect(result.isUsingCachedWeather)
        #expect(result.warningMessage != nil)
    }

    @Test func permissionErrorsAreNotRetried() async {
        let weather = ScriptedWeather()
        weather.failure = AppError.weatherKitPermissionMissing
        weather.failing = true

        _ = try? await makeUseCase(weather: weather, cache: MemoryCache())
            .execute(forceRefresh: true, targetLocation: Self.istanbul)

        #expect(weather.requested.count == 1)
    }

    @Test func resultCarriesThePlacesTimeZone() async throws {
        let result = try await makeUseCase(weather: ScriptedWeather(), cache: MemoryCache())
            .execute(forceRefresh: true, targetLocation: Self.yakutsk)
        #expect(result.timeZone.secondsFromGMT() == 9 * 3600)
    }

    // MARK: Request coalescing (replaces the app-wide 30 s limit)

    @Test func differentCitiesAreNeverHeldBack() async throws {
        let coalescer = WeatherRequestCoalescer()
        let weather = ScriptedWeather()
        let now = Date()
        _ = try await coalescer.snapshot(
            for: Self.istanbul,
            now: now
        ) { try await weather.fetchWeather(for: Self.istanbul) }
        let second = try await coalescer.snapshot(for: Self.yakutsk, now: now.addingTimeInterval(1)) {
            try await weather.fetchWeather(for: Self.yakutsk)
        }
        #expect(second.location == Self.yakutsk)
        #expect(weather.requested == [Self.istanbul, Self.yakutsk])
    }

    @Test func sameCityWithinAMinuteIsAnsweredFromMemory() async throws {
        let coalescer = WeatherRequestCoalescer()
        let weather = ScriptedWeather()
        let now = Date()
        _ = try await coalescer.snapshot(
            for: Self.istanbul,
            now: now
        ) { try await weather.fetchWeather(for: Self.istanbul) }
        _ = try await coalescer.snapshot(
            for: Self.istanbul,
            now: now.addingTimeInterval(20)
        ) { try await weather.fetchWeather(for: Self.istanbul) }
        _ = try await coalescer.snapshot(
            for: Self.istanbul,
            now: now.addingTimeInterval(90)
        ) { try await weather.fetchWeather(for: Self.istanbul) }
        #expect(weather.requested.count == 2)
    }

    @Test func concurrentRequestsForOneCityShareOneFetch() async throws {
        let coalescer = WeatherRequestCoalescer()
        let weather = ScriptedWeather()
        weather.delay = .milliseconds(100)
        let now = Date()
        async let first = coalescer.snapshot(for: Self.istanbul, now: now) {
            try await weather.fetchWeather(for: Self.istanbul)
        }
        async let second = coalescer.snapshot(for: Self.istanbul, now: now) {
            try await weather.fetchWeather(for: Self.istanbul)
        }
        _ = try await (first, second)
        #expect(weather.requested.count == 1)
    }

    @Test func failuresAreNotRemembered() async throws {
        let coalescer = WeatherRequestCoalescer()
        let weather = ScriptedWeather()
        weather.failing = true
        let now = Date()
        _ = try? await coalescer.snapshot(
            for: Self.istanbul,
            now: now
        ) { try await weather.fetchWeather(for: Self.istanbul) }
        weather.failing = false
        let ok = try await coalescer.snapshot(for: Self.istanbul, now: now.addingTimeInterval(1)) {
            try await weather.fetchWeather(for: Self.istanbul)
        }
        #expect(ok.location == Self.istanbul)
    }

    // MARK: SwiftData cache

    @Test func swiftDataCacheKeepsOneForecastPerCity() async throws {
        let container = try ModelContainer(
            for: WeatherSnapshotModel.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let cache = SwiftDataWeatherCacheRepository(modelContext: ModelContext(container))
        let weather = ScriptedWeather()

        try await cache.save(try await weather.fetchWeather(for: Self.istanbul))
        try await cache.save(try await weather.fetchWeather(for: Self.yakutsk))
        try await cache.save(try await weather.fetchWeather(for: Self.istanbul))

        #expect(try await cache.load(for: Self.istanbul)?.location == Self.istanbul)
        #expect(try await cache.load(for: Self.yakutsk)?.location == Self.yakutsk)
        #expect(try await cache.load(for: LocationCoordinate(latitude: 39.9, longitude: 32.8)) == nil)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WeatherSnapshotModel>()) <= 2)
    }

    @Test("Saves and loads from many background tasks at once leave one record per city")
    func swiftDataCacheIsSafeUnderConcurrentUse() async throws {
        let container = try ModelContainer(
            for: WeatherSnapshotModel.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let cache = SwiftDataWeatherCacheRepository(modelContext: ModelContext(container))
        let weather = ScriptedWeather()
        let places = (0..<5).map { LocationCoordinate(latitude: 30 + Double($0) * 5, longitude: 20 + Double($0) * 10) }
        var fetched: [WeatherSnapshot] = []
        for place in places { fetched.append(try await weather.fetchWeather(for: place)) }
        let snapshots = fetched

        // The callers are off the main actor, like the background refresh and the Siri intents.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for round in 0..<8 {
                for snapshot in snapshots {
                    group.addTask {
                        try await cache.save(snapshot)
                        _ = try await cache.load(for: snapshots[round % snapshots.count].location)
                    }
                }
            }
            try await group.waitForAll()
        }

        for place in places {
            #expect(try await cache.load(for: place)?.location == place)
        }
        let stored = try ModelContext(container).fetch(FetchDescriptor<WeatherSnapshotModel>())
        #expect(stored.count == places.count)
    }

    @Test func swiftDataCacheKeepsStaleForecastsUpToTheLongestUsableAge() async throws {
        let container = try ModelContainer(
            for: WeatherSnapshotModel.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let cache = SwiftDataWeatherCacheRepository(modelContext: ModelContext(container))
        let eightHoursAgo = Date().addingTimeInterval(-8 * 3600)
        let old = try await ScriptedWeather(fetchedAt: eightHoursAgo).fetchWeather(for: Self.istanbul)
        try await cache.save(old)
        // 8 hours is past the base 6 h but inside the 12 h a steady forecast may still be used.
        #expect(try await cache.load(for: Self.istanbul) != nil)
    }

    @Test func nearbyPointsCountAsTheSamePlace() {
        #expect(Self.istanbul.isNear(LocationCoordinate(latitude: 41.01, longitude: 28.98)))
        #expect(!Self.istanbul.isNear(Self.yakutsk))
        #expect(LocationCoordinate(
            latitude: 0.5,
            longitude: 179.99
        ).isNear(LocationCoordinate(latitude: 0.5, longitude: -179.99)))
    }

    @Test func timeZoneFromLocalMidnight() {
        // Midnight in Yakutsk (UTC+9) is 15:00 UTC the day before.
        let utcMidnight = 1_797_000_000 - 1_797_000_000 % 86_400
        let midnight = Date(timeIntervalSince1970: TimeInterval(utcMidnight - 9 * 3600))
        #expect(WeatherSnapshot.zone(fromLocalMidnight: midnight)?.secondsFromGMT(for: midnight) == 9 * 3600)
    }

    private func makeUseCase(weather: ScriptedWeather, cache: MemoryCache) -> DefaultLoadHomeRecommendationUseCase {
        DefaultLoadHomeRecommendationUseCase(
            locationRepository: FixedLocation(),
            weatherRepository: weather,
            weatherCacheRepository: cache,
            preferencesRepository: StaticPreferences(),
            weatherDecisionEngine: DefaultWeatherDecisionEngine(),
            dateProvider: SystemDateProvider()
        )
    }
}

/// Mock weather that records requests and can fail on demand.
final class ScriptedWeather: WeatherRepository, @unchecked Sendable {
    var requested: [LocationCoordinate] = []
    var failing = false
    var failure: any Error = AppError.weatherKitFailed("offline")
    var delay: Duration = .zero
    private let fetchedAt: Date?

    init(fetchedAt: Date? = nil) {
        self.fetchedAt = fetchedAt
    }

    func fetchWeather(for location: LocationCoordinate) async throws -> WeatherSnapshot {
        requested.append(location)
        if delay > .zero { try await Task.sleep(for: delay) }
        if failing { throw failure }
        let date = fetchedAt ?? Date()
        return try await MockWeatherRepository(
            dateProvider: FixedDate(now: date),
            delay: .zero
        ).fetchWeather(for: location)
    }
}

struct FixedDate: DateProvider {
    let now: Date
}

@MainActor
final class MemoryCache: WeatherCacheRepository {
    private var byCell: [String: WeatherSnapshot] = [:]
    func loadLatest() async throws -> WeatherSnapshot? { byCell.values.max { $0.fetchedAt < $1.fetchedAt } }
    func load(for location: LocationCoordinate) async throws -> WeatherSnapshot? {
        byCell.values.first { $0.location.isNear(location) }
    }
    func save(_ snapshot: WeatherSnapshot) async throws { byCell[snapshot.location.cellKey] = snapshot }
    func deleteAll() async throws { byCell = [:] }
}

@MainActor
final class FixedLocation: LocationRepository {
    func requestAuthorization() async -> LocationAuthorizationStatus { .authorized }
    func getCurrentLocation() async throws -> LocationCoordinate { LocationScopedWeatherTests.istanbul }
}

@MainActor
final class StaticPreferences: PreferencesRepository {
    var profile = UserComfortProfile.default
    func loadProfile() async throws -> UserComfortProfile { profile }
    func saveProfile(_ profile: UserComfortProfile) async throws { self.profile = profile }
    func isOnboardingCompleted() async throws -> Bool { true }
    func setOnboardingCompleted(_ completed: Bool) async throws {}
    func deleteAll() async throws {}
}
