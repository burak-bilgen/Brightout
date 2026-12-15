@testable import Brightout
import Foundation
import Testing

/// Picking, deleting and switching places on the home page.
@MainActor
struct HomeViewModelLocationTests {
    private let yakutskPlace = SavedLocation(id: "yak", name: "Yakutsk", latitude: 62.0355, longitude: 129.6755)
    private let istanbulPlace = SavedLocation(id: "ist", name: "Istanbul", latitude: 41.0082, longitude: 28.9784)

    @Test func pickingACityShowsThatCitysForecast() async throws {
        let (viewModel, _) = makeViewModel()
        await viewModel.changeLocation(to: yakutskPlace)

        #expect(viewModel.displayedLocationName == "Yakutsk")
        #expect(loadedLocation(viewModel)?.isNear(LocationScopedWeatherTests.yakutsk) == true)
    }

    @Test func switchingBackAndForthNeverMixesCities() async throws {
        let (viewModel, _) = makeViewModel()
        await viewModel.changeLocation(to: yakutskPlace)
        await viewModel.refresh()
        await viewModel.changeLocation(to: istanbulPlace)
        await viewModel.refresh()

        #expect(viewModel.displayedLocationName == "Istanbul")
        #expect(loadedLocation(viewModel)?.isNear(LocationScopedWeatherTests.istanbul) == true)
    }

    @Test func aSlowAnswerForThePreviousCityIsDiscarded() async throws {
        let (viewModel, weather) = makeViewModel()
        weather.delayByCell[LocationScopedWeatherTests.yakutsk.cellKey] = .milliseconds(400)

        let slow = Task { await viewModel.changeLocation(to: yakutskPlace) }
        try await Task.sleep(for: .milliseconds(50))
        await viewModel.changeLocation(to: istanbulPlace)
        await slow.value

        #expect(viewModel.displayedLocationName == "Istanbul")
        #expect(loadedLocation(viewModel)?.isNear(LocationScopedWeatherTests.istanbul) == true)
    }

    @Test func deletingTheCityOnScreenFallsBackToMyLocation() async throws {
        let (viewModel, _) = makeViewModel()
        await viewModel.changeLocation(to: yakutskPlace)
        await viewModel.savedLocationsDidChange([.currentLocation, istanbulPlace])

        #expect(viewModel.displayedLocationName == L10n.text("home_current_location"))
        #expect(loadedLocation(viewModel)?.isNear(LocationScopedWeatherTests.yakutsk) == false)
    }

    @Test func deletingAnotherCityKeepsTheCityOnScreen() async throws {
        let (viewModel, weather) = makeViewModel()
        await viewModel.changeLocation(to: yakutskPlace)
        let requests = weather.inner.requested.count
        await viewModel.savedLocationsDidChange([.currentLocation, yakutskPlace])

        #expect(viewModel.displayedLocationName == "Yakutsk")
        #expect(weather.inner.requested.count == requests)
    }

    @Test func aForecastForAnotherPlaceIsNeverShownUnderThisName() async throws {
        let viewModel = HomeViewModel(
            loadHomeRecommendationUseCase: WrongPlaceUseCase(),
            scheduleSmartNotificationsUseCase: NoNotifications(),
            preferencesRepository: StaticPreferences(),
            homeViewStateFactory: HomeViewStateFactory()
        )
        await viewModel.changeLocation(to: yakutskPlace)
        guard case .failed = viewModel.state else {
            Issue.record("Expected an error instead of Istanbul's forecast labelled Yakutsk")
            return
        }
    }

    @Test func comingBackToTheAppReusesAFreshForecast() async throws {
        let (viewModel, weather) = makeViewModel()
        viewModel.onAppear()
        try await Task.sleep(for: .milliseconds(200))
        let requests = weather.inner.requested.count
        await viewModel.refreshWhenAppBecomesActive()
        #expect(weather.inner.requested.count == requests)
    }

    private func loadedLocation(_ viewModel: HomeViewModel) -> LocationCoordinate? {
        guard case .loaded(let state) = viewModel.state else { return nil }
        return state.location
    }

    private func makeViewModel() -> (HomeViewModel, DelayedWeather) {
        let weather = DelayedWeather()
        let useCase = DefaultLoadHomeRecommendationUseCase(
            locationRepository: FixedLocation(),
            weatherRepository: weather,
            weatherCacheRepository: MemoryCache(),
            preferencesRepository: StaticPreferences(),
            weatherDecisionEngine: DefaultWeatherDecisionEngine(),
            dateProvider: SystemDateProvider()
        )
        let viewModel = HomeViewModel(
            loadHomeRecommendationUseCase: useCase,
            scheduleSmartNotificationsUseCase: NoNotifications(),
            preferencesRepository: StaticPreferences(),
            homeViewStateFactory: HomeViewStateFactory()
        )
        return (viewModel, weather)
    }
}

final class DelayedWeather: WeatherRepository, @unchecked Sendable {
    let inner = ScriptedWeather()
    var delayByCell: [String: Duration] = [:]

    func fetchWeather(for location: LocationCoordinate) async throws -> WeatherSnapshot {
        if let delay = delayByCell[location.cellKey] { try await Task.sleep(for: delay) }
        return try await inner.fetchWeather(for: location)
    }
}

private final class NoNotifications: ScheduleSmartNotificationsUseCase {
    func execute(
        recommendation: DailyRecommendation,
        profile: UserComfortProfile,
        hourlyPoints: [HourlyWeatherPoint],
        timeZone: TimeZone
    ) async throws -> [NotificationPlan] { [] }
}

private final class WrongPlaceUseCase: LoadHomeRecommendationUseCase {
    func execute(forceRefresh: Bool, targetLocation: LocationCoordinate?) async throws -> HomeRecommendationResult {
        let snapshot = try await MockWeatherRepository(delay: .zero)
            .fetchWeather(for: LocationScopedWeatherTests.istanbul)
        return HomeRecommendationResult(
            recommendation: .placeholder, currentWeather: snapshot.current, minutePoints: [],
            hourlyPoints: snapshot.hourly, dailyPoints: snapshot.daily, alerts: [], availability: nil,
            isUsingCachedWeather: true, usedLocation: snapshot.location, warningMessage: nil,
            weatherFetchedAt: snapshot.fetchedAt, attribution: nil, rankedCandidates: []
        )
    }
}
