import Foundation
import Testing
@testable import Brightout

struct NowcastTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func minutes(wet: Range<Int>, type: String = "rain") -> [MinuteWeatherPoint] {
        (0..<60).map { offset in
            let isWet = wet.contains(offset)
            return MinuteWeatherPoint(
                date: now.addingTimeInterval(Double(offset) * 60),
                precipitationChance: isWet ? 0.8 : 0.05,
                precipitationIntensityMmPerHour: isWet ? 1 : 0,
                precipitationType: isWet ? type : "clear"
            )
        }
    }

    @Test func dryHourSaysNothing() {
        #expect(Nowcast.make(minutes: minutes(wet: 0..<0), now: now) == nil)
    }

    @Test func noMinuteDataSaysNothing() {
        #expect(Nowcast.make(minutes: [], now: now) == nil)
    }

    @Test func rainStartingSoon() {
        #expect(Nowcast.make(minutes: minutes(wet: 14..<41), now: now) == .starts(minutes: 14, lasts: 27, isSnow: false))
    }

    @Test func rainStartingAndNotStoppingWithinTheHour() {
        #expect(Nowcast.make(minutes: minutes(wet: 40..<60), now: now) == .starts(minutes: 40, lasts: nil, isSnow: false))
    }

    @Test func rainStopping() {
        #expect(Nowcast.make(minutes: minutes(wet: 0..<22), now: now) == .stops(minutes: 22, isSnow: false))
    }

    @Test func shortGapIsNotTheRainStopping() {
        var points = minutes(wet: 0..<60)
        points[10] = MinuteWeatherPoint(date: points[10].date, precipitationChance: 0.1, precipitationIntensityMmPerHour: 0, precipitationType: "clear")
        #expect(Nowcast.make(minutes: points, now: now) == .continues(isSnow: false))
    }

    @Test func oneDampMinuteIsIgnored() {
        #expect(Nowcast.make(minutes: minutes(wet: 20..<21), now: now) == nil)
    }

    @Test func snowIsCalledSnow() {
        #expect(Nowcast.make(minutes: minutes(wet: 5..<30, type: "snow"), now: now) == .starts(minutes: 5, lasts: 25, isSnow: true))
    }
}

struct YesterdayComparisonTests {
    private func makeStore() -> (YesterdayComparison, UserDefaults) {
        let defaults = UserDefaults(suiteName: "YesterdayComparisonTests-\(UUID().uuidString)")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return (YesterdayComparison(defaults: defaults, calendar: calendar), defaults)
    }

    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func firstDayHasNothingToCompare() {
        let (store, _) = makeStore()
        #expect(store.record(todayHigh: 20, latitude: 41, longitude: 29, now: day) == nil)
    }

    @Test func comparesWithYesterdayAtTheSamePlace() {
        let (store, _) = makeStore()
        _ = store.record(todayHigh: 20, latitude: 41, longitude: 29, now: day)
        #expect(store.record(todayHigh: 15.6, latitude: 41.01, longitude: 29.02, now: day.addingTimeInterval(86_400)) == -4)
    }

    @Test func anotherCityIsNotYesterday() {
        let (store, _) = makeStore()
        _ = store.record(todayHigh: 20, latitude: 41, longitude: 29, now: day)
        #expect(store.record(todayHigh: 10, latitude: 39.9, longitude: 32.8, now: day.addingTimeInterval(86_400)) == nil)
    }

    @Test func smallDifferencesStayQuiet() {
        #expect(YesterdayComparison.text(for: 2) == nil)
        #expect(YesterdayComparison.text(for: nil) == nil)
        #expect(YesterdayComparison.text(for: -5) != nil)
    }
}
