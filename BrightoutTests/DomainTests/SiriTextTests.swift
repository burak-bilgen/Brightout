@testable import Brightout
import Foundation
import Testing

struct SiriTextTests {
    private func current(_ celsius: Double, feels: Double) -> CurrentWeatherPoint {
        WeatherTestFixtures.snapshot(
            now: .now,
            temperature: { _ in celsius },
            apparentTemperature: { _ in feels }
        ).current
    }

    @Test("The score is text, so the %@ template doesn't crash, and it is out of 100")
    func scoreIsText() {
        _ = WeatherTestFixtures.profile()
        let text = L10n.formatted("siri_response_score_template", SiriText.score(WeatherScore(rawValue: 85)))
        #expect(text.contains("85"))
        #expect(text.contains("8.5") == false)
    }

    @Test("Temperatures are rounded and in the user's units")
    func temperature() {
        _ = WeatherTestFixtures.profile()
        let metric = SiriText.temperature(current: current(7.9, feels: 5.6), unitSystem: .metric)
        #expect(metric.contains("8"))
        #expect(metric.contains("6"))
        #expect(metric.contains("7") == false)
        let imperial = SiriText.temperature(current: current(20, feels: 20), unitSystem: .imperial)
        #expect(imperial.contains("68°F"))
    }

    @Test("Siri's clock times are the forecast place's")
    func timesInPlace() throws {
        let formatter = SiriText.timeFormatter(timeZone: try #require(TimeZone(identifier: "Asia/Yakutsk")))
        #expect(formatter.timeZone.identifier == "Asia/Yakutsk")
    }

    @Test("Background work and Siri use the selected saved place")
    func selectedPlace() {
        var profile = WeatherTestFixtures.profile()
        let yakutsk = SavedLocation(
            id: "yakutsk",
            name: "Yakutsk",
            latitude: 62.03,
            longitude: 129.73,
            address: "",
            isFavorite: false
        )
        profile.savedLocations = [yakutsk]
        profile.selectedLocationID = "yakutsk"
        #expect(SelectedPlaceForecast.selectedPlace(in: profile)?.name == "Yakutsk")
        profile.selectedLocationID = SavedLocation.currentLocation.id
        #expect(SelectedPlaceForecast.selectedPlace(in: profile) == nil)
    }
}

struct SavedLocationNameTests {
    @Test("'My location' is shown in the app's language, whatever language it was saved in")
    func currentLocationName() {
        _ = WeatherTestFixtures.profile()
        var stored = SavedLocation.currentLocation
        stored.name = "My location"
        #expect(stored.displayName == L10n.text("home_current_location"))
        let city = SavedLocation(id: "y", name: "Yakutsk", latitude: 62, longitude: 129)
        #expect(city.displayName == "Yakutsk")
    }
}
