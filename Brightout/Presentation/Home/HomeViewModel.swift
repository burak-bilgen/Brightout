import CoreLocation
import Foundation
import OSLog
import WizPathKit

@MainActor
@Observable
final class HomeViewModel {
    private(set) var state: LoadableState<HomeViewState> = .idle
    private(set) var selectedLocationName: String = L10n.text("home_current_location")
    /// The last load failed because the device location could not be used, so the error page offers
    /// a city or the Settings app instead of only "Try again".
    private(set) var failedOnLocation = false

    /// The location name in the current language. The "My Location" placeholder is stored as text,
    /// so after a language switch it would otherwise keep showing the old language until geocoding finishes.
    var displayedLocationName: String {
        let placeholders = ["en", "tr"].map { L10n.text("home_current_location", lang: $0) }
        return placeholders.contains(selectedLocationName) ? L10n.text("home_current_location") : selectedLocationName
    }
    private(set) var particleIntensity: Double = 0.15
    /// Personal temperature correction learned from "how did it feel" answers, in °C.
    private(set) var temperatureOffset: Double = 0
    private(set) var favoriteActivities: [ActivityType] = UserComfortProfile.defaultFavoriteActivities
    @ObservationIgnored private var activitiesSaveTask: Task<Void, Never>?
    private(set) var hasGivenFeelFeedbackToday: Bool = HomeViewModel.feltToday()

    private static let feltKey = "felt_feedback_day"

    private static func dayStamp(_ date: Date = .now) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func feltToday() -> Bool {
        UserDefaults.standard.string(forKey: feltKey) == dayStamp()
    }

    private let loadHomeRecommendationUseCase: LoadHomeRecommendationUseCase
    private let scheduleSmartNotificationsUseCase: ScheduleSmartNotificationsUseCase
    private let preferencesRepository: PreferencesRepository
    private let homeViewStateFactory: HomeViewStateFactory
    private var didLoad = false
    @ObservationIgnored private var liveRetryTask: Task<Void, Never>?

    private var selectedLocation: SavedLocation?
    /// Bumped by every load. A load that finishes after a newer one started is thrown away, so a slow
    /// answer for the previous city can never replace the city the user just picked.
    @ObservationIgnored private var loadGeneration = 0
    private var cachedResult: HomeRecommendationResult?
    private var cachedProfile: UserComfortProfile?

    init(
        loadHomeRecommendationUseCase: LoadHomeRecommendationUseCase,
        scheduleSmartNotificationsUseCase: ScheduleSmartNotificationsUseCase,
        preferencesRepository: PreferencesRepository,
        homeViewStateFactory: HomeViewStateFactory,
        selectedLocationName: String = L10n.text("home_current_location"),
        selectedLocation: SavedLocation? = nil
    ) {
        self.loadHomeRecommendationUseCase = loadHomeRecommendationUseCase
        self.scheduleSmartNotificationsUseCase = scheduleSmartNotificationsUseCase
        self.preferencesRepository = preferencesRepository
        self.homeViewStateFactory = homeViewStateFactory
        self.selectedLocationName = selectedLocationName
        self.selectedLocation = selectedLocation
    }

    deinit {
        liveRetryTask?.cancel()
    }

    func onAppear() {
        guard didLoad == false else {
            return
        }

        didLoad = true
        Task {
            await load(forceRefresh: true, retryCachedResult: true)
        }
    }

    func reloadForLanguageChange() async {
        if selectedLocation == nil || selectedLocation?.id == "current-location" {
            selectedLocationName = L10n.text("home_current_location")
        }
        didLoad = false
        await load(forceRefresh: true, retryCachedResult: true)
        didLoad = true
    }

    func refresh() async {
        liveRetryTask?.cancel()
        await load(forceRefresh: true, retryCachedResult: true)
    }

    func refreshWhenAppBecomesActive() async {
        guard didLoad else {
            return
        }

        // Coming back from Control Center or a notification should not cost a WeatherKit request:
        // a forecast younger than the cache's fresh interval is reused, for this place only.
        await load(forceRefresh: false, showsLoading: false, retryCachedResult: true)
    }

    /// The saved places changed. If the place on screen was deleted, fall back to "My Location".
    func savedLocationsDidChange(_ locations: [SavedLocation]) async {
        guard let selectedLocation, selectedLocation.id != SavedLocation.currentLocation.id,
              locations.contains(where: { $0.id == selectedLocation.id }) == false else { return }
        await changeLocation(to: .currentLocation)
    }

    func changeLocation(to location: SavedLocation) async {
        liveRetryTask?.cancel()
        selectedLocation = location
        selectedLocationName = location.id == SavedLocation.currentLocation.id
            ? L10n.text("home_current_location")
            : location.name

        do {
            var updatedProfile = try await preferencesRepository.loadProfile()
            updatedProfile.selectedLocationID = location.id
            try await preferencesRepository.saveProfile(updatedProfile)
        } catch {
            AppLogger.app.error("Failed to update location preference: \(error.localizedDescription)")
        }

        didLoad = false
        await load(forceRefresh: true, retryCachedResult: true)
    }

    private func load(
        forceRefresh: Bool,
        showsLoading: Bool = true,
        retryCachedResult: Bool = false
    ) async {
        loadGeneration += 1
        let generation = loadGeneration
        let previousState = state
        if showsLoading {
            state = .loading
        }

        do {
            let targetLocation = selectedTarget
            let result = try await loadHomeRecommendationUseCase
                .execute(forceRefresh: forceRefresh, targetLocation: targetLocation)
            let profile = try await preferencesRepository.loadProfile()
            guard generation == loadGeneration else { return }
            // Never show a forecast under a name it doesn't belong to.
            if let targetLocation {
                guard let used = result.usedLocation, used.isNear(targetLocation) else {
                    throw AppError.weatherUnavailable
                }
            }
            show(result, profile: profile, generation: generation, retryCachedResult: retryCachedResult)
            await scheduleNotifications(for: result, profile: profile)
        } catch {
            guard generation == loadGeneration else { return }
            if showsLoading {
                failedOnLocation = (error as? AppError)
                    .map { $0 == .locationPermissionDenied || $0 == .locationUnavailable } ?? false
                state = .failed(message(for: error))
            } else {
                state = previousState
            }
        }
    }

    /// The saved place to load; nil means "wherever the phone is".
    private var selectedTarget: LocationCoordinate? {
        guard let selectedLocation, !isCurrentLocationSelected else { return nil }
        return LocationCoordinate(latitude: selectedLocation.latitude, longitude: selectedLocation.longitude)
    }

    private var isCurrentLocationSelected: Bool {
        selectedLocation == nil || selectedLocation?.id == SavedLocation.currentLocation.id
    }

    private func show(
        _ result: HomeRecommendationResult,
        profile: UserComfortProfile,
        generation: Int,
        retryCachedResult: Bool
    ) {
        cachedResult = result
        cachedProfile = profile
        particleIntensity = profile.weatherParticleIntensity
        temperatureOffset = profile.temperatureOffset
        favoriteActivities = profile.favoriteActivities
        hasGivenFeelFeedbackToday = Self.feltToday()

        let viewState = homeViewStateFactory.makeViewState(from: result, profile: profile)
        state = .loaded(viewState)
        let isLive = result.isUsingCachedWeather == false
        // For the current location the widget gets the place's name once geocoding answers, below.
        if isLive {
            let name = isCurrentLocationSelected ? displayedLocationName : selectedLocationName
            WidgetWeatherStore.write(result: result, hourlyScores: viewState.hourlyScores, locationName: name)
        }

        if !isLive, retryCachedResult {
            scheduleLiveRetry()
        } else if isLive {
            liveRetryTask?.cancel()
        }

        if isCurrentLocationSelected, let location = result.usedLocation {
            resolveLocationName(for: location, generation: generation, writeWidget: isLive)
        }
    }

    private func scheduleNotifications(for result: HomeRecommendationResult, profile: UserComfortProfile) async {
        do {
            _ = try await scheduleSmartNotificationsUseCase.execute(
                recommendation: result.recommendation,
                profile: profile,
                hourlyPoints: result.hourlyPoints,
                timeZone: result.timeZone
            )
        } catch {
            AppLogger.notifications.error("Failed to schedule notifications: \(error.localizedDescription)")
        }
    }

    private func scheduleLiveRetry() {
        liveRetryTask?.cancel()
        liveRetryTask = Task { [weak self] in

            let baseDelays = [6, 18, 45]
            for base in baseDelays {
                let jitter = Double.random(in: -0.25...0.25)
                let delay = Double(base) * (1.0 + jitter)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard Task.isCancelled == false else { return }
                guard await self?.retryLiveWeatherOnce() == true else {
                    return
                }
            }
        }
    }

    private func retryLiveWeatherOnce() async -> Bool {
        await load(forceRefresh: true, showsLoading: false, retryCachedResult: false)

        guard case .loaded(let state) = state else {
            return false
        }

        return state.isUsingCachedWeather
    }
    private func message(for error: any Error) -> String {
        if let appError = error as? AppError {
            return appError.userMessage
        }

        return AppError.unknown.userMessage
    }

    private func resolveLocationName(for location: LocationCoordinate, generation: Int, writeWidget: Bool) {
        let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
        Task {
            @MainActor func stillCurrent() -> Bool {
                generation == self.loadGeneration
                    && (self.selectedLocation == nil || self.selectedLocation?.id == SavedLocation.currentLocation.id)
            }
            do {
                let placemark = try await CLGeocoder().reverseGeocodeLocation(clLocation).first
                // Over open water the placemark's name is the sea itself; "My Location" reads better.
                let landName = placemark?.ocean == nil ? placemark?.name : nil
                let locationName = placemark?.locality ??
                    placemark?.subAdministrativeArea ??
                    placemark?.administrativeArea ??
                    landName ??
                    L10n.text("home_current_location")

                // The user may have picked a city while this was in flight: don't rename it.
                guard stillCurrent() else { return }
                self.selectedLocationName = locationName
                if writeWidget, let result = self.cachedResult, case .loaded(let loaded) = self.state {
                    WidgetWeatherStore.write(
                        result: result,
                        hourlyScores: loaded.hourlyScores,
                        locationName: locationName
                    )
                }
            } catch {
                AppLogger.app.error("Reverse geocoding failed: \(error.localizedDescription)")
                guard stillCurrent() else { return }
                self.selectedLocationName = L10n.text("home_current_location")
            }
        }
    }

    func recordFeedback(_ feedback: UserWeatherFeedback) async {
        do {
            var profile = try await preferencesRepository.loadProfile()
            profile.recordFeedback(feedback)
            try await preferencesRepository.saveProfile(profile)
            UserDefaults.standard.set(Self.dayStamp(), forKey: Self.feltKey)
            AppLogger.app.info("Feedback recorded: \(feedback). Temp offset now: \(profile.temperatureOffset)")
            try? await Task.sleep(for: .seconds(1.2))
            await load(forceRefresh: false, showsLoading: false)
        } catch {
            AppLogger.app.error("Failed to save feedback: \(error.localizedDescription)")
        }
    }

    /// Debounced so tapping several activities in a row saves and reloads once.
    func scheduleFavoriteActivitiesUpdate(_ activities: [ActivityType]) {
        favoriteActivities = activities
        activitiesSaveTask?.cancel()
        activitiesSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            do {
                var profile = try await self.preferencesRepository.loadProfile()
                profile.favoriteActivities = activities
                try await self.preferencesRepository.saveProfile(profile)
                await self.load(forceRefresh: false, showsLoading: false)
            } catch {
                AppLogger.app.error("Failed to save activities: \(error.localizedDescription)")
            }
        }
    }

    func resetLearning() async {
        do {
            var profile = try await preferencesRepository.loadProfile()
            profile.resetLearning()
            try await preferencesRepository.saveProfile(profile)
            UserDefaults.standard.removeObject(forKey: Self.feltKey)
            AppLogger.app.info("Learning data reset")
            await load(forceRefresh: false, showsLoading: false)
        } catch {
            AppLogger.app.error("Failed to reset learning: \(error.localizedDescription)")
        }
    }

}
