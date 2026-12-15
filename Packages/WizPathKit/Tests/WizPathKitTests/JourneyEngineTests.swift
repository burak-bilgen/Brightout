import Foundation
import Testing
@testable import WizPathKit

private let base = Date(timeIntervalSince1970: 1_800_000_000)

private func hour(
    at date: Date = base,
    temp: Double = 18,
    feels: Double? = nil,
    rainChance: Double = 0,
    rainMM: Double = 0,
    wind: Double = 10,
    gust: Double? = 20,
    visibility: Double? = 20,
    code: String = "clear",
    daylight: Bool = true
) -> JourneyHour {
    JourneyHour(
        date: date,
        temperatureCelsius: temp,
        apparentTemperatureCelsius: feels ?? temp,
        precipitationChance: rainChance,
        precipitationMillimetersPerHour: rainMM,
        windSpeedKph: wind,
        windGustKph: gust,
        visibilityKm: visibility,
        conditionCode: code,
        symbolName: "sun.max.fill",
        isDaylight: daylight
    )
}

@Suite("Hazards")
struct HazardTests {
    @Test func clearDayHasNoHazards() {
        #expect(JourneyScoring.hazards(for: hour(), mode: .car).isEmpty)
        #expect(JourneyScoring.score(for: []) == 100)
    }

    @Test func thunderstormIsDangerForEveryMode() {
        for mode in TravelMode.allCases {
            let hazards = JourneyScoring.hazards(for: hour(code: "thunderstorms"), mode: mode)
            #expect(hazards.contains(JourneyHazard(kind: .storm, level: .danger)))
        }
    }

    @Test func rainNearFreezingBecomesIce() {
        let hazards = JourneyScoring.hazards(for: hour(temp: 0.5, rainMM: 1, code: "rain"), mode: .car)
        #expect(hazards.contains(JourneyHazard(kind: .ice, level: .danger)))
        #expect(!hazards.contains { $0.kind == .rain || $0.kind == .heavyRain })
    }

    @Test func lightRainOnlyMattersWhenExposed() {
        let drizzle = hour(rainChance: 0.7, rainMM: 0.5, code: "drizzle")
        #expect(JourneyScoring.hazards(for: drizzle, mode: .car).isEmpty)
        #expect(JourneyScoring.hazards(for: drizzle, mode: .walking).contains { $0.kind == .rain })
    }

    @Test func gustLimitsDependOnMode() {
        let gusty = hour(gust: 45)
        #expect(JourneyScoring.hazards(for: gusty, mode: .car).isEmpty)
        #expect(JourneyScoring.hazards(for: gusty, mode: .cycling) == [JourneyHazard(kind: .wind, level: .caution)])
        #expect(JourneyScoring.hazards(for: hour(gust: 95), mode: .car) == [JourneyHazard(kind: .wind, level: .danger)])
    }

    @Test func fogFollowsVisibility() {
        #expect(JourneyScoring.hazards(for: hour(visibility: 0.5), mode: .car) == [JourneyHazard(kind: .fog, level: .caution)])
        #expect(JourneyScoring.hazards(for: hour(visibility: 0.1), mode: .car) == [JourneyHazard(kind: .fog, level: .danger)])
    }

    @Test func heatAndDarkOnlyForExposedModes() {
        let hot = hour(temp: 36, feels: 40, daylight: false)
        #expect(JourneyScoring.hazards(for: hot, mode: .car).isEmpty)
        let walking = JourneyScoring.hazards(for: hot, mode: .walking)
        #expect(walking.contains(JourneyHazard(kind: .heat, level: .danger)))
        #expect(walking.contains { $0.kind == .dark })
    }

    @Test func dangerCostsMoreThanCaution() {
        let caution = JourneyScoring.score(for: [JourneyHazard(kind: .wind, level: .caution)])
        let danger = JourneyScoring.score(for: [JourneyHazard(kind: .wind, level: .danger)])
        #expect(danger < caution)
        #expect(JourneyScoring.score(for: [JourneyHazard(kind: .storm, level: .danger)]) <= 30)
    }

    @Test func routeScoreLeansOnTheWorstPoint() {
        #expect(JourneyScoring.routeScore([]) == nil)
        let score = JourneyScoring.routeScore([100, 100, 100, 20]) ?? 0
        #expect(score < 60)
    }
}

@Suite("Sampling")
struct SamplingTests {
    /// Roughly 1 km per 0.009° of latitude.
    private func line(km: Double) -> [JourneyCoordinate] {
        [JourneyCoordinate(latitude: 41, longitude: 29), JourneyCoordinate(latitude: 41 + km * 0.009, longitude: 29)]
    }

    @Test func shortWalkGetsFewSamples() {
        let samples = RouteSampler.samples(along: line(km: 2), travelTime: 1500, mode: .walking)
        #expect(samples.count >= 2)
        #expect(samples.count <= 4)
        #expect(samples.first?.offset == 0)
        #expect(abs((samples.last?.offset ?? 0) - 1500) < 1)
    }

    @Test func longDriveIsCappedAndSpreadByDistance() {
        let samples = RouteSampler.samples(along: line(km: 480), travelTime: 5 * 3600, mode: .car)
        #expect(samples.count <= 14)
        #expect(samples.count >= 10)
        let gaps = zip(samples.dropFirst(), samples).map { $0.distanceFromStart - $1.distanceFromStart }
        #expect(gaps.allSatisfy { $0 > 0 })
    }

    @Test func offsetsAssumeSteadyPace() {
        let samples = RouteSampler.samples(along: line(km: 100), travelTime: 3600, mode: .car)
        let total = samples.last?.distanceFromStart ?? 1
        for sample in samples {
            #expect(abs(sample.offset - 3600 * sample.distanceFromStart / total) < 1)
        }
    }

    @Test func singlePointRoute() {
        let samples = RouteSampler.samples(along: [JourneyCoordinate(latitude: 0, longitude: 0)], travelTime: 0, mode: .car)
        #expect(samples.count == 1)
    }
}

@Suite("Assessment and advice")
struct AdviceTests {
    private let samples = [
        JourneySample(coordinate: JourneyCoordinate(latitude: 41, longitude: 29), distanceFromStart: 0, offset: 0),
        JourneySample(
            coordinate: JourneyCoordinate(latitude: 41.1, longitude: 29),
            distanceFromStart: 11_000,
            offset: 900
        )
    ]

    @Test func missingForecastIsNeverInvented() {
        let assessment = JourneyAssessor.assess(samples: samples, forecasts: [nil, nil], travelTime: 900, mode: .car, departure: base)
        #expect(assessment.score == nil)
        #expect(assessment.coverage == 0)
        #expect(JourneyAssessor.advice(for: [assessment]) == .unknown)
    }

    @Test func forecastOutsideTheWindowIsIgnored() {
        let far = [hour(at: base.addingTimeInterval(4 * 3600))]
        let assessment = JourneyAssessor.assess(samples: samples, forecasts: [far, far], travelTime: 900, mode: .car, departure: base)
        #expect(assessment.score == nil)
    }

    private func assessment(at offset: TimeInterval, score: Int?) -> JourneyAssessment {
        let outlook = SampleOutlook(
            sample: samples[0],
            arrival: base.addingTimeInterval(offset),
            hour: score == nil ? nil : hour(),
            hazards: [],
            score: score
        )
        return JourneyAssessment(
            departure: base.addingTimeInterval(offset),
            arrival: base.addingTimeInterval(offset + 900),
            outlooks: [outlook],
            score: score
        )
    }

    @Test func goNowWhenNothingIsClearlyBetter() {
        let options = [assessment(at: 0, score: 80), assessment(at: 1800, score: 88)]
        #expect(JourneyAssessor.advice(for: options) == .goNow)
    }

    @Test func waitWhenLaterIsClearlyBetterAndPickTheEarliestGoodSlot() {
        let options = [
            assessment(at: 0, score: 40),
            assessment(at: 1800, score: 60),
            assessment(at: 3600, score: 88),
            assessment(at: 5400, score: 90)
        ]
        #expect(JourneyAssessor.advice(for: options) == .leaveAt(base.addingTimeInterval(3600), gain: 48))
    }

    @Test func roughWhenBadNowAndNoBetterLater() {
        let options = [assessment(at: 0, score: 30), assessment(at: 1800, score: 35)]
        #expect(JourneyAssessor.advice(for: options) == .rough)
    }

    @Test func departureSlotsLandOnTheHalfHour() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9, minute: 41))!
        let times = JourneyAssessor.departureTimes(from: now, calendar: calendar)
        #expect(times.count == 13)
        #expect(times[0] == now)
        #expect(calendar.component(.minute, from: times[1]) == 0)
        #expect(calendar.component(.hour, from: times[1]) == 10)
        #expect(calendar.component(.minute, from: times[2]) == 30)
    }

    @Test(arguments: [0, 30, 59])
    func departureSlotsAreExactWhenNowHasSeconds(seconds: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let parts = DateComponents(year: 2026, month: 12, day: 13, hour: 10, minute: 17, second: seconds)
        let now = try #require(calendar.date(from: parts))
        let times = JourneyAssessor.departureTimes(from: now, calendar: calendar)
        let slot = calendar.dateComponents([.hour, .minute, .second], from: times[1])
        #expect(slot.hour == 10 && slot.minute == 30 && slot.second == 0)
        #expect(times[2].timeIntervalSince(times[1]) == 1800)
    }
}
