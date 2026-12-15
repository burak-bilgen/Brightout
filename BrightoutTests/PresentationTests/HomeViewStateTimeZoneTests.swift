@testable import Brightout
import Foundation
import Testing

/// With Yakutsk selected on a phone in Istanbul, every clock on the page is Yakutsk's.
@MainActor
struct HomeViewStateTimeZoneTests {
    @Test("Hours, the place and its time zone come from the forecast's place")
    func yakutskHours() throws {
        let yakutskZone = try #require(TimeZone(identifier: "Asia/Yakutsk"))
        var yakutsk = Calendar(identifier: .gregorian)
        yakutsk.timeZone = yakutskZone
        let now = try #require(yakutsk.date(from: DateComponents(
            timeZone: yakutskZone,
            year: 2026,
            month: 5,
            day: 10,
            hour: 9,
            minute: 20
        )))
        let snapshot = WeatherTestFixtures.snapshot(
            now: now,
            temperature: { _ in 15 },
            apparentTemperature: { _ in 15 },
            calendar: yakutsk
        )
        let place = LocationCoordinate(latitude: 62.03, longitude: 129.73)
        let result = HomeRecommendationResult(
            recommendation: DefaultWeatherDecisionEngine().makeDailyRecommendation(
                snapshot: snapshot,
                profile: WeatherTestFixtures.profile(),
                now: now,
                calendar: yakutsk
            ),
            currentWeather: snapshot.current,
            minutePoints: [],
            hourlyPoints: snapshot.hourly,
            dailyPoints: snapshot.daily,
            alerts: [],
            availability: nil,
            isUsingCachedWeather: false,
            usedLocation: place,
            warningMessage: nil,
            weatherFetchedAt: now,
            attribution: nil,
            rankedCandidates: [],
            timeZone: yakutskZone
        )
        let factory = HomeViewStateFactory(dateProvider: FixedNow(now: now))
        let state = factory.makeViewState(from: result, profile: WeatherTestFixtures.profile())

        #expect(state.location == place)
        #expect(state.timeZone.identifier == "Asia/Yakutsk")
        // 09:20 in Yakutsk: the first hour is 09:00 there, not 03:00 Istanbul time.
        #expect(state.hourlyScores.first?.hour == 9)
    }
}

private struct FixedNow: DateProvider {
    let now: Date
}
