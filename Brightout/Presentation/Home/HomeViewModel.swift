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

        await load(forceRefresh: true, showsLoading: false, retryCachedResult: true)
    }

    func changeLocation(to location: SavedLocation) async {
        selectedLocation = location
        selectedLocationName = location.name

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
        let previousState = state
        if showsLoading {
            state = .loading
        }

        do {
            let targetLocation: LocationCoordinate?
            if let selectedLocation,
               selectedLocation.id != "current-location" {
                targetLocation = LocationCoordinate(
                    latitude: selectedLocation.latitude,
                    longitude: selectedLocation.longitude
                )
            } else {
                targetLocation = nil
            }

            let result = try await loadHomeRecommendationUseCase
                .execute(forceRefresh: forceRefresh, targetLocation: targetLocation)
            let profile = try await preferencesRepository.loadProfile()
            self.cachedResult = result
            self.cachedProfile = profile
            self.particleIntensity = profile.weatherParticleIntensity
            self.temperatureOffset = profile.temperatureOffset
            self.favoriteActivities = profile.favoriteActivities
            self.hasGivenFeelFeedbackToday = Self.feltToday()

            let viewState = homeViewStateFactory.makeViewState(
                from: result,
                profile: profile
            )
            state = .loaded(viewState)
            WidgetHoursStore.write(viewState.hourlyScores, locationName: selectedLocationName)

            if result.isUsingCachedWeather, retryCachedResult {
                scheduleLiveRetry()
            } else if result.isUsingCachedWeather == false {
                liveRetryTask?.cancel()
            }

            if selectedLocation == nil || selectedLocation?.id == "current-location",
               let location = result.usedLocation {
                resolveLocationName(for: location)
            }

            do {
                _ = try await scheduleSmartNotificationsUseCase.execute(
                    recommendation: result.recommendation,
                    profile: profile,
                    hourlyPoints: result.hourlyPoints
                )
            } catch {
                AppLogger.notifications.error("Failed to schedule notifications: \(error.localizedDescription)")
            }
        } catch {
            if showsLoading {
                failedOnLocation = (error as? AppError).map { $0 == .locationPermissionDenied || $0 == .locationUnavailable } ?? false
                state = .failed(message(for: error))
            } else {
                state = previousState
            }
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

    private func resolveLocationName(for location: LocationCoordinate) {
        let clLocation = CLLocation(latitude: location.latitude, longitude: location.longitude)
        Task {
            do {
                let placemark = try await CLGeocoder().reverseGeocodeLocation(clLocation).first
                // Over open water the placemark's name is the sea itself; "My Location" reads better.
                let landName = placemark?.ocean == nil ? placemark?.name : nil
                let locationName = placemark?.locality ??
                    placemark?.subAdministrativeArea ??
                    placemark?.administrativeArea ??
                    landName ??
                    L10n.text("home_current_location")

                self.selectedLocationName = locationName
                if case .loaded(let loaded) = self.state {
                    WidgetHoursStore.write(loaded.hourlyScores, locationName: locationName)
                }
            } catch {
                AppLogger.app.error("Reverse geocoding failed: \(error.localizedDescription)")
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
