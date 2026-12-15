import Foundation
import Testing
import WizPathKit
@testable import Brightout

/// Routes whose length depends on the mode, and whose answer can be slowed down.
private struct FakeRouting: JourneyRouting {
    let carDelay: Duration

    func routes(from origin: JourneyCoordinate, to destination: JourneyCoordinate, mode: TravelMode, departure: Date) async throws -> [JourneyRoute] {
        if mode == .car { try await Task.sleep(for: carDelay) }
        let minutes: Double = mode == .car ? 10 : 40
        return [JourneyRoute(id: 1, name: mode.rawValue, distanceMeters: 3000, expectedTravelTime: minutes * 60, coordinates: [origin, destination])]
    }
}

/// A storm for the next two hours, dry after: the advice is to leave later, whatever the minute now.
private struct ClearingWeather: JourneyWeatherSource {
    func hourlyForecast(at coordinate: JourneyCoordinate) async throws -> [JourneyHour] {
        let now = Date.now
        let start = Calendar.current.dateInterval(of: .hour, for: now)!.start
        return (0..<12).map { i in
            let date = start.addingTimeInterval(Double(i) * 3600)
            let wet = date < now.addingTimeInterval(2 * 3600)
            return JourneyHour(
                date: date,
                temperatureCelsius: 18, apparentTemperatureCelsius: 18,
                precipitationChance: wet ? 0.95 : 0, precipitationMillimetersPerHour: wet ? 9 : 0,
                windSpeedKph: wet ? 55 : 5, windGustKph: wet ? 80 : nil, visibilityKm: 10,
                conditionCode: wet ? "heavyRain" : "clear", symbolName: "sun.max", isDaylight: true
            )
        }
    }
}

@MainActor
struct JourneyViewModelTests {
    private let place = SavedLocation(id: "p", name: "Kadıköy", latitude: 40.99, longitude: 29.03)

    private func model(carDelay: Duration = .zero) -> JourneyViewModel {
        JourneyViewModel(
            planner: JourneyPlanner(routing: FakeRouting(carDelay: carDelay), weather: ClearingWeather()),
            mode: .car,
            quickPlaces: [place],
            currentLocation: { LocationCoordinate(latitude: 41.04, longitude: 29.0) }
        )
    }

    @Test("Switching mode while a plan loads shows the new mode's routes")
    func modeSwitchRace() async {
        let model = model(carDelay: .milliseconds(400))
        let carPlan = Task { await model.choose(place) }
        try? await Task.sleep(for: .milliseconds(50))
        await model.setMode(.walking)
        await carPlan.value
        #expect(model.plan?.mode == .walking)
        #expect(model.phase == .planned)
    }

    @Test("Without Plus the advice never moves the departure off 'now'")
    func freeUsersLeaveNow() async {
        let model = model()
        model.allowsLaterDepartures = false
        await model.choose(place)
        #expect(model.selectedDeparture == 0)
        guard case .leaveAt = model.selectedRoute?.advice else {
            Issue.record("the weather should make waiting the advice")
            return
        }
    }

    @Test("With Plus a clearly better later slot is preselected")
    func plusUsersGetTheAdvice() async {
        let model = model()
        model.allowsLaterDepartures = true
        await model.choose(place)
        guard case .leaveAt = model.selectedRoute?.advice else {
            Issue.record("expected the advice to wait for the rain to pass, got \(String(describing: model.selectedRoute?.advice))")
            return
        }
        #expect(model.selectedDeparture > 0)
    }
}
