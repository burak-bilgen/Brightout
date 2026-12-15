@testable import Brightout
import Foundation
import Testing

struct DayVerdictTests {
    @Test(arguments: [
        ("07:00", "07:00'de"), ("08:00", "08:00'de"), ("12:00", "12:00'de"),
        ("03:00", "03:00'te"), ("15:00", "15:00'te"), ("14:00", "14:00'te"),
        ("06:00", "06:00'da"), ("09:00", "09:00'da"), ("10:00", "10:00'da"),
        ("20:00", "20:00'de"), ("07:30", "07:30'da"), ("07:40", "07:40'ta"),
        ("07:50", "07:50'de"), ("07:15", "07:15'te")
    ])
    func turkishTimeSuffixFollowsHowItIsRead(time: String, expected: String) {
        #expect(DayVerdict.atTime(time, languageCode: "tr") == expected)
    }

    @Test func englishTimeIsUntouched() {
        #expect(DayVerdict.atTime("07:00", languageCode: "en") == "07:00")
    }

    private func hour(_ offset: Int, score: Int, rain: Double = 0, temp: Double = 18, daylight: Bool = true) -> HourlyScoreItem {
        var item = HourlyScoreItem(
            date: Date(timeIntervalSince1970: 1_800_000_000 + Double(offset) * 3600),
            hour: offset, score: score, symbolName: "sun.max", temperatureText: "\(Int(temp))°", precipitationChance: rain
        )
        item.temperatureCelsius = temp
        item.isDaylight = daylight
        return item
    }

    @Test func waitingSaysWhatIsWrongNow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let night = DayVerdict.make(hours: [hour(0, score: 30, daylight: false), hour(1, score: 30, daylight: false), hour(2, score: 80), hour(3, score: 80)], now: now, hasSevereAlert: false)
        #expect(night.reason == .dark)
        let wet = DayVerdict.make(hours: [hour(0, score: 30, rain: 0.8), hour(1, score: 80)], now: now, hasSevereAlert: false)
        #expect(wet.reason == .rain)
        let alert = DayVerdict.make(hours: [hour(0, score: 90)], now: now, hasSevereAlert: true)
        #expect(alert.reason == .alert)
    }

    @Test("The reason quotes the temperature shown as 'now', not the hour's forecast")
    func reasonQuotesCurrentTemperature() {
        let now = Date(timeIntervalSince1970: 1_800_000_000 + 1800)
        let verdict = DayVerdict.make(
            hours: [hour(0, score: 20, temp: -28), hour(1, score: 20, temp: -28)],
            now: now,
            hasSevereAlert: false,
            currentTemperatureText: "-26°"
        )
        #expect(verdict.reason == .cold("-26°"))
    }
}
