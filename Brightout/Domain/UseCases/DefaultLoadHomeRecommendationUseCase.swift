import Foundation
import os

final class DefaultLoadHomeRecommendationUseCase: LoadHomeRecommendationUseCase {
    private let locationRepository: LocationRepository
    private let weatherRepository: WeatherRepository
    private let weatherCacheRepository: WeatherCacheRepository
    private let preferencesRepository: PreferencesRepository
    private let weatherDecisionEngine: WeatherDecisionEngine
    private let candidateProvider: RecommendationCandidateProvider
    private let ranker: RecommendationRanker
    private let explainer: RecommendationExplainer
    private let store: RecommendationStore
    private let dateProvider: DateProvider
    private let cachePolicy: WeatherCachePolicy
    private let presentationMapper: WeatherPresentationMapper
    private let liveFetchAttempts = 3

    init(
        locationRepository: LocationRepository,
        weatherRepository: WeatherRepository,
        weatherCacheRepository: WeatherCacheRepository,
        preferencesRepository: PreferencesRepository,
        weatherDecisionEngine: WeatherDecisionEngine,
        candidateProvider: RecommendationCandidateProvider = DefaultRecommendationCandidateProvider(),
        ranker: RecommendationRanker = ContextualRecommendationRanker(),
        explainer: RecommendationExplainer = DefaultRecommendationExplainer(),
        store: RecommendationStore = DefaultRecommendationStore(),
        dateProvider: DateProvider,
        cachePolicy: WeatherCachePolicy = WeatherCachePolicy(),
        presentationMapper: WeatherPresentationMapper = WeatherPresentationMapper()
    ) {
        self.locationRepository = locationRepository
        self.weatherRepository = weatherRepository
        self.weatherCacheRepository = weatherCacheRepository
        self.preferencesRepository = preferencesRepository
        self.weatherDecisionEngine = weatherDecisionEngine
        self.candidateProvider = candidateProvider
        self.ranker = ranker
        self.explainer = explainer
        self.store = store
        self.dateProvider = dateProvider
        self.cachePolicy = cachePolicy
        self.presentationMapper = presentationMapper
    }

    func execute(
        forceRefresh: Bool,
        targetLocation: LocationCoordinate? = nil
    ) async throws -> HomeRecommendationResult {
        let now = dateProvider.now
        let profile = try await preferencesRepository.loadProfile()

        // The place comes first. Every forecast below, live or cached, is for this place only:
        // showing another city's weather under this one's name is worse than showing an error.
        let location: LocationCoordinate
        do {
            location = try await resolveLocation(target: targetLocation, profile: profile)
        } catch {
            throw normalized(error)
        }

        if forceRefresh == false,
           let cached = try? await weatherCacheRepository.load(for: location),
           freshness(of: cached, now: now) == .fresh {
            return await makeResult(
                snapshot: cached,
                profile: profile,
                now: now,
                isCached: true,
                usedLocation: location
            )
        }

        do {
            let snapshot = try await fetchLiveWeather(for: location)
            do {
                try await weatherCacheRepository.save(snapshot)
            } catch {
                // A forecast we could not store is still a good forecast to show.
                AppLogger.persistence.error("Failed to cache forecast: \(error.localizedDescription, privacy: .public)")
            }
            return await makeResult(
                snapshot: snapshot,
                profile: profile,
                now: now,
                isCached: false,
                usedLocation: location
            )
        } catch {
            guard let cached = try? await weatherCacheRepository.load(for: location),
                  freshness(of: cached, now: now) != .expired else {
                throw normalized(error)
            }
            return await makeResult(
                snapshot: cached,
                profile: profile,
                now: now,
                isCached: true,
                usedLocation: location,
                warningMessage: L10n.text("error_live_forecast")
            )
        }
    }

    private func resolveLocation(
        target: LocationCoordinate?,
        profile: UserComfortProfile
    ) async throws -> LocationCoordinate {
        if let target {
            guard target.isUsable else { throw AppError.locationUnavailable }
            return target
        }
        do {
            let here = try await locationRepository.getCurrentLocation()
            guard here.isUsable else { throw AppError.locationUnavailable }
            return here
        } catch {
            // Fall back to a city the user saved. The "My Location" entry has no coordinates
            // of its own (0,0), so it must never be used here: its forecast is the ocean.
            let saved = profile.savedLocations
                .filter { $0.id != SavedLocation.currentLocation.id }
                .map { (id: $0.id, coordinate: LocationCoordinate(latitude: $0.latitude, longitude: $0.longitude)) }
                .filter { $0.coordinate.isUsable }
            guard let fallback = saved.first(where: { $0.id == profile.selectedLocationID }) ?? saved.first else {
                throw error
            }
            return fallback.coordinate
        }
    }

    private func freshness(of snapshot: WeatherSnapshot, now: Date) -> WeatherCacheFreshness {
        let temps = snapshot.hourly.map(\.temperatureCelsius)
        let range = temps.min().flatMap { low in temps.max().map { $0 - low } }
        return cachePolicy.freshness(for: snapshot.fetchedAt, now: now, hourlyTempRange: range)
    }

    private func fetchLiveWeather(for location: LocationCoordinate) async throws -> WeatherSnapshot {
        var lastError: (any Error)?

        for attempt in 1...liveFetchAttempts {
            do {
                return try await weatherRepository.fetchWeather(for: location)
            } catch {
                lastError = error
                guard attempt < liveFetchAttempts, Self.isWorthRetrying(error) else { break }

                let baseDelayMs = Double(1 << attempt) * 300.0
                let jitterMs = Double.random(in: 0...150.0)
                let delayNanoseconds = UInt64((baseDelayMs + jitterMs) * 1_000_000.0)

                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
        }

        throw lastError ?? AppError.weatherUnavailable
    }

    private static func isWorthRetrying(_ error: any Error) -> Bool {
        if let appError = error as? AppError, appError == .weatherKitPermissionMissing { return false }
        return !(error is CancellationError)
    }

    private func makeResult(
        snapshot: WeatherSnapshot,
        profile: UserComfortProfile,
        now: Date,
        isCached: Bool,
        usedLocation: LocationCoordinate?,
        warningMessage: String? = nil
    ) async -> HomeRecommendationResult {
        let calendar = snapshot.calendar
        let recommendation = weatherDecisionEngine.makeDailyRecommendation(
            snapshot: snapshot,
            profile: profile,
            now: now,
            calendar: calendar
        )

        let context = RecommendationContext(
            timeOfDay: RecommendationContext.TimeOfDay(date: now, calendar: calendar),
            dayOfWeek: RecommendationContext.DayOfWeek(date: now, calendar: calendar),
            recentFeedback: store.recentFeedback(),
            lastShownTypes: store.lastShownTypes(),
            isOffline: isCached
        )

        let candidates = candidateProvider.candidates(
            from: snapshot,
            profile: profile,
            now: now,
            calendar: calendar
        )

        let rankedCandidates = ranker.rank(candidates, context: context)
        store.saveCandidates(rankedCandidates)


        return HomeRecommendationResult(
            recommendation: recommendation,
            currentWeather: snapshot.current,
            minutePoints: snapshot.minute ?? [],
            hourlyPoints: snapshot.hourly,
            dailyPoints: snapshot.daily,
            alerts: snapshot.alerts ?? [],
            availability: snapshot.availability,
            isUsingCachedWeather: isCached,
            usedLocation: usedLocation,
            warningMessage: warningMessage,
            weatherFetchedAt: snapshot.fetchedAt,
            attribution: snapshot.attribution,
            rankedCandidates: rankedCandidates,
            timeZone: snapshot.timeZone
        )
    }

    private func normalized(_ error: any Error) -> AppError {
        ErrorHandler.normalized(error)
    }
}
