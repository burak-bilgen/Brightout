@testable import Brightout
import Foundation
import Testing

/// The day's verdict at the times and seasons the original tests never tried:
/// evenings, afternoons, December, a hot summer night, a place in another time zone.
struct DecisionEngineRegressionTests {
    private let calendar = WeatherTestFixtures.calendar
    private let engine = DefaultWeatherDecisionEngine()

    private func recommend(
        now: Date,
        calendar: Calendar? = nil,
        temperature: @escaping (Int) -> Double,
        precipitationChance: @escaping (Int) -> Double? = { _ in 0.05 },
        precipitationAmount: @escaping (Int) -> Double? = { _ in 0 },
        days: Int = 2
    ) -> DailyRecommendation {
        let snapshot = WeatherTestFixtures.snapshot(
            now: now,
            temperature: temperature,
            apparentTemperature: temperature,
            precipitationChance: precipitationChance,
            precipitationAmount: precipitationAmount,
            days: days,
            calendar: calendar ?? self.calendar
        )
        return engine.makeDailyRecommendation(
            snapshot: snapshot,
            profile: WeatherTestFixtures.profile(),
            now: now,
            calendar: calendar ?? self.calendar
        )
    }

    @Test("After the outdoor hours end, the advice is about tomorrow, not 'limited data'")
    func eveningMovesToTomorrow() {
        let now = WeatherTestFixtures.date(month: 5, day: 10, hour: 20, minute: 30)
        let rec = recommend(now: now) { _ in 20 }
        #expect(rec.isTomorrowsRecommendation)
        #expect(rec.outdoorScore.rawValue >= 80, "score \(rec.outdoorScore.rawValue)")
        #expect(rec.outdoorScore.label != L10n.text("weather_limited_data"))
        #expect(rec.bestOutdoorWindow.map { calendar.isDate($0.start, inSameDayAs: now) } == false)
    }

    @Test("A good afternoon still has a best window ahead")
    func bestWindowIsAhead() throws {
        let now = WeatherTestFixtures.date(month: 5, day: 10, hour: 14)
        let rec = recommend(now: now) { _ in 20 }
        let window = try #require(rec.bestOutdoorWindow)
        #expect(window.end > now)
        #expect(window.start >= now.addingTimeInterval(-3600))
    }

    @Test("The hour you're in counts")
    func currentHourCounts() throws {
        let now = WeatherTestFixtures.date(month: 5, day: 10, hour: 14, minute: 40)
        let snapshot = WeatherTestFixtures.snapshot(
            now: now,
            temperature: { _ in 20 },
            apparentTemperature: { _ in 20 }
        )
        let thisHour = snapshot.hourly.filter { calendar.component(.hour, from: $0.date) == 14 }
        let window = DefaultActivityWindowScoringEngine().bestWindow(
            for: .walking, hourly: thisHour, profile: WeatherTestFixtures.profile(), now: now, calendar: calendar
        )
        #expect(window != nil)
    }

    @Test("A cold night does not make a mild December day dangerous")
    func coldNightIsNotADanger() {
        let now = WeatherTestFixtures.date(month: 12, day: 15, hour: 9)
        let rec = recommend(now: now) { $0 >= 21 || $0 < 7 ? -1 : 12 }
        #expect(rec.risks.contains { $0.severity >= .high } == false)
        #expect(rec.outdoorScore.rawValue >= 65)
    }

    @Test("A warm 25°C summer evening is not a heat risk")
    func warmEveningIsFine() {
        let now = WeatherTestFixtures.date(month: 7, day: 10, hour: 17)
        let rec = recommend(now: now) { _ in 25 }
        #expect(rec.risks.contains { $0.type == .heat && $0.severity >= .medium } == false)
    }

    @Test("Deep cold is a real risk and scores badly")
    func deepCold() {
        let now = WeatherTestFixtures.date(month: 1, day: 10, hour: 9)
        let rec = recommend(now: now) { _ in -15 }
        #expect(rec.outdoorScore.rawValue < 60)
        #expect(rec.risks.contains { $0.type == .cold && $0.severity >= .high })
    }

    @Test("Temperature bands have no gaps and cold climbs like heat", arguments: [
        (26.0, 0), (26.005, 15), (29.005, 35), (32.005, 50), (35.005, 65), (38.5, 85),
        (11.99, 10), (5.9, 22), (-1.0, 35), (-6.0, 50), (-12.0, 65), (-25.0, 80)
    ])
    func temperaturePenalty(temperature: Double, penalty: Int) {
        #expect(DefaultActivityWindowScoringEngine.goingOutTemperaturePenalty(temperature) == penalty)
    }

    @Test("Separate rain spells are not reported as one long spell")
    func rainSpells() throws {
        let now = WeatherTestFixtures.date(month: 4, day: 10, hour: 8)
        let rec = recommend(
            now: now,
            temperature: { _ in 15 },
            precipitationChance: { $0 == 9 || $0 == 18 ? 0.8 : 0.05 },
            precipitationAmount: { $0 == 9 || $0 == 18 ? 2.5 : 0 }
        )
        let rain = try #require(rec.risks.first { $0.type == .rain })
        #expect(rain.message.contains("09:00"))
        #expect(rain.message.contains("10:00"))
        #expect(rain.message.contains("19:00") == false)
    }

    @Test("Official alerts are read by whole words", arguments: [
        ("Wind Chill Warning", WeatherRiskType.cold),
        ("Special Weather Notice", .storm),
        ("Flood Watch", .rain),
        ("High Wind Warning", .wind),
        ("Excessive Heat Warning", .heat),
        ("Kuvvetli kar yağışı", .cold),
        ("Kuvvetli rüzgar ve fırtına", .storm),
        ("Kuvvetli sağanak yağış", .rain),
        ("Karadeniz için sıcak hava dalgası", .heat)
    ])
    func alertWords(summary: String, expected: WeatherRiskType) {
        #expect(DefaultWeatherDecisionEngine.riskType(for: summary) == expected)
    }

    @Test("A place in another time zone is judged on its own clock")
    func otherTimeZone() throws {
        // 03:00 in Istanbul (UTC+3) is 09:00 in Yakutsk (UTC+9): a morning there, not a night.
        var yakutsk = Calendar(identifier: .gregorian)
        yakutsk.timeZone = try #require(TimeZone(identifier: "Asia/Yakutsk"))
        var components = DateComponents(year: 2026, month: 5, day: 10, hour: 9)
        components.timeZone = yakutsk.timeZone
        let now = try #require(yakutsk.date(from: components))
        let rec = recommend(now: now, calendar: yakutsk) { _ in 20 }
        #expect(rec.isTomorrowsRecommendation == false)
        let window = try #require(rec.bestOutdoorWindow)
        #expect(window.timeZone.identifier == "Asia/Yakutsk")
        #expect(window.shortDisplayText.hasPrefix("09:00") || window.shortDisplayText.hasPrefix("10:00"))
    }

    @Test("The nearby-rain warning counts minutes to when it starts, not to its peak")
    func nearbyRainMinutes() throws {
        let now = WeatherTestFixtures.date(month: 4, day: 10, hour: 10)
        let base = WeatherTestFixtures.snapshot(now: now, temperature: { _ in 15 }, apparentTemperature: { _ in 15 })
        let minutes: [MinuteWeatherPoint] = (0..<60).map { (offset: Int) -> MinuteWeatherPoint in
            let wet = offset >= 10
            let heavy = offset >= 40
            let chance: Double = wet ? (heavy ? 0.95 : 0.6) : 0
            let intensity: Double = wet ? (heavy ? 4 : 0.5) : 0
            return MinuteWeatherPoint(
                date: now.addingTimeInterval(Double(offset) * 60),
                precipitationChance: chance,
                precipitationIntensityMmPerHour: intensity,
                precipitationType: wet ? "rain" : "clear"
            )
        }
        let snapshot = WeatherSnapshot(
            location: base.location,
            current: base.current,
            minute: minutes,
            hourly: base.hourly,
            daily: base.daily,
            fetchedAt: now,
            attribution: nil
        )
        let rec = engine.makeDailyRecommendation(
            snapshot: snapshot,
            profile: WeatherTestFixtures.profile(),
            now: now,
            calendar: calendar
        )
        let title = L10n.text("risk_nearby_rain")
        let nearby = try #require(rec.risks.first { $0.title == title })
        #expect(nearby.message.contains(" 10 "), "\(nearby.message)")
    }
}
