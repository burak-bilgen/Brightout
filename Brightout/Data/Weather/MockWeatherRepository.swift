import Foundation

/// Simulator stand-in for WeatherKit.
///
/// The forecast depends on the place: colder towards the poles, and in the place's own time zone
/// (estimated from the longitude). Before, every place got the same forecast, so picking another city
/// in the simulator looked exactly like a bug that kept the previous city's weather.
final class MockWeatherRepository: WeatherRepository {
    private let dateProvider: DateProvider
    private let delay: Duration

    init(dateProvider: DateProvider = SystemDateProvider(), delay: Duration = .milliseconds(600)) {
        self.dateProvider = dateProvider
        self.delay = delay
    }

    func fetchWeather(for location: LocationCoordinate) async throws -> WeatherSnapshot {
        if delay > .zero { try await Task.sleep(for: delay) }
        let now = dateProvider.now
        let zone = Self.zone(for: location)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone

        // Istanbul (41°N) is the baseline; every degree further from the equator is a little colder.
        let shift = (41 - abs(location.latitude)) * 0.8
        // Stable per place, so a city doesn't change weather on every refresh.
        var generator = SeededGenerator(seed: UInt64(bitPattern: location.cellKey.hashStable))

        let hourly = Self.hourly(now: now, shift: shift, calendar: calendar, generator: &generator)
        let daily = Self.daily(now: now, shift: shift, calendar: calendar, generator: &generator)

        return WeatherSnapshot(
            location: location,
            current: Self.current(now: now, shift: shift, nowHour: hourly.first),
            // Rain from minute 14 to minute 41, so the next-hour line has something to say.
            minute: (0..<60).map { offset in
                let wet = (14..<41).contains(offset)
                return MinuteWeatherPoint(
                    date: now.addingTimeInterval(Double(offset) * 60),
                    precipitationChance: wet ? 0.8 : 0.05,
                    precipitationIntensityMmPerHour: wet ? 1.2 : 0,
                    precipitationType: wet ? "rain" : "clear"
                )
            },
            hourly: hourly,
            daily: daily,
            fetchedAt: now,
            attribution: WeatherAttributionInfo(
                serviceName: "Mock Weather",
                legalPageURLString: nil,
                legalAttributionText: "Simulator mock data - not real weather"
            ),
            timeZoneIdentifier: zone.identifier
        )
    }

    private static func hourly(
        now: Date, shift: Double, calendar: Calendar, generator: inout SeededGenerator
    ) -> [HourlyWeatherPoint] {
        let startOfHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        return (0..<48).map { offset in
            let date = startOfHour.addingTimeInterval(Double(offset) * 3600)
            let hour = calendar.component(.hour, from: date)
            let isDaylight = (6...20).contains(hour)
            let curve: Double = isDaylight ? 22 + 6 * sin(Double(hour - 6) * .pi / 14) : 16
            let temperature = curve + shift + Double.random(in: -1...1, using: &generator)
            let precipChance: Double = (10...14).contains(hour) ? 0.6 : 0.05
            return HourlyWeatherPoint(
                date: date,
                temperatureCelsius: temperature,
                apparentTemperatureCelsius: temperature - 1.5,
                humidity: 0.55 + Double.random(in: -0.1...0.1, using: &generator),
                windSpeedKph: 14 + Double.random(in: -4...4, using: &generator),
                precipitationChance: precipChance,
                precipitationAmountMm: precipChance > 0.4 ? 1.2 : 0,
                uvIndex: isDaylight ? (hour >= 10 && hour <= 16 ? 5 : 2) : 0,
                conditionCode: precipChance > 0.4 ? "Rain" : "Clear",
                isDaylight: isDaylight,
                severeWeatherRisk: nil
            )
        }
    }

    private static func daily(
        now: Date, shift: Double, calendar: Calendar, generator: inout SeededGenerator
    ) -> [DailyWeatherPoint] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let isRainy = offset == 2 || offset == 5
            return DailyWeatherPoint(
                date: date,
                highTemperatureCelsius: 24 + shift + Double.random(in: -3...3, using: &generator),
                lowTemperatureCelsius: 14 + shift + Double.random(in: -2...2, using: &generator),
                precipitationChance: isRainy ? 0.75 : 0.1,
                uvIndex: 5,
                conditionCode: isRainy ? "Rain" : "Clear",
                sunrise: calendar.date(bySettingHour: 6, minute: 30, second: 0, of: date),
                sunset: calendar.date(bySettingHour: 19, minute: 30, second: 0, of: date),
                moonPhase: MoonPhaseKind.allCases[offset % MoonPhaseKind.allCases.count],
                precipitationAmountMm: isRainy ? 6.5 : 0,
                maxWindGustKph: 28
            )
        }
    }

    private static func current(now: Date, shift: Double, nowHour: HourlyWeatherPoint?) -> CurrentWeatherPoint {
        let currentTemperature = nowHour?.temperatureCelsius ?? 21.4 + shift
        return CurrentWeatherPoint(
            date: now,
            temperatureCelsius: currentTemperature,
            apparentTemperatureCelsius: currentTemperature - 1.3,
            humidity: 0.58,
            windSpeedKph: 16.2,
            precipitationChance: nil,
            precipitationAmountMm: 0,
            uvIndex: nowHour?.uvIndex ?? 4,
            conditionCode: "PartlyCloudy",
            isDaylight: nowHour?.isDaylight ?? true,
            severeWeatherRisk: nil,
            dewPointCelsius: currentTemperature - 8.6,
            pressureHectopascals: 1014.2,
            pressureTrend: .falling,
            visibilityKm: 18,
            cloudCover: 0.46,
            windGustKph: 27,
            windDirectionDegrees: 225
        )
    }

    /// The device's zone for places near it, otherwise a whole-hour zone from the longitude.
    static func zone(for location: LocationCoordinate) -> TimeZone {
        let hours = Int((location.longitude / 15).rounded())
        let seconds = hours * 3600
        if abs(seconds - TimeZone.current.secondsFromGMT()) <= 3600 { return .current }
        return TimeZone(secondsFromGMT: seconds) ?? .current
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

private extension String {
    /// FNV-1a: stable across launches, unlike `hashValue`.
    var hashStable: Int64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return Int64(bitPattern: hash)
    }
}
