import CoreLocation
import Foundation
import WeatherKit
import WizPathKit

/// Hourly forecast for one point on a route, straight from WeatherKit.
/// Asks only for the hourly set, so each request stays small.
struct WeatherKitJourneyWeatherSource: JourneyWeatherSource {
    func hourlyForecast(at coordinate: JourneyCoordinate) async throws -> [JourneyHour] {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let start = Date.now.addingTimeInterval(-3600)
        let end = start.addingTimeInterval(36 * 3600)
        let hourly = try await WeatherService.shared.weather(for: location, including: .hourly(startDate: start, endDate: end))
        return hourly.forecast.map { hour in
            JourneyHour(
                date: hour.date,
                temperatureCelsius: hour.temperature.converted(to: .celsius).value,
                apparentTemperatureCelsius: hour.apparentTemperature.converted(to: .celsius).value,
                precipitationChance: hour.precipitationChance,
                precipitationMillimetersPerHour: hour.precipitationAmount.converted(to: .millimeters).value,
                windSpeedKph: hour.wind.speed.converted(to: .kilometersPerHour).value,
                windGustKph: hour.wind.gust?.converted(to: .kilometersPerHour).value,
                visibilityKm: hour.visibility.converted(to: .kilometers).value,
                conditionCode: hour.condition.rawValue,
                symbolName: hour.symbolName,
                isDaylight: hour.isDaylight
            )
        }
    }
}

/// Simulator stand-in: a band of rain moves east over the afternoon, so the planner has
/// something real to dodge. Deterministic for a given place and hour.
struct MockJourneyWeatherSource: JourneyWeatherSource {
    func hourlyForecast(at coordinate: JourneyCoordinate) async throws -> [JourneyHour] {
        try await Task.sleep(nanoseconds: 250_000_000)
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .hour, for: .now)?.start ?? .now
        return (0..<36).map { index in
            let date = start.addingTimeInterval(Double(index) * 3600)
            let hour = calendar.component(.hour, from: date)
            let isDaylight = (7..<19).contains(hour)
            // The band arrives around 15:00 at longitude 0 and an hour later per degree east.
            let bandCenter = 15.0 + coordinate.longitude.truncatingRemainder(dividingBy: 4)
            let distance = abs(Double(hour) - bandCenter)
            let rain = max(0, 4.5 - distance * 1.8)
            let temperature = 14 + 7 * sin(Double(hour - 9) / 24 * 2 * .pi)
            return JourneyHour(
                date: date,
                temperatureCelsius: temperature,
                apparentTemperatureCelsius: temperature - (rain > 0 ? 2 : 0),
                precipitationChance: rain > 0 ? min(0.95, 0.4 + rain / 6) : 0.05,
                precipitationMillimetersPerHour: rain,
                windSpeedKph: 12 + rain * 4,
                windGustKph: 20 + rain * 9,
                visibilityKm: rain > 3 ? 4 : 16,
                conditionCode: rain >= 3 ? "HeavyRain" : (rain > 0.2 ? "Rain" : (isDaylight ? "PartlyCloudy" : "Clear")),
                symbolName: rain >= 3 ? "cloud.heavyrain.fill" : (rain > 0.2 ? "cloud.rain.fill" : (isDaylight ? "cloud.sun.fill" : "moon.stars.fill")),
                isDaylight: isDaylight
            )
        }
    }
}
