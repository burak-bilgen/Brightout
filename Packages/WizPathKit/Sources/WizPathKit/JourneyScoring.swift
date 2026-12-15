import Foundation

/// Turns one hour of forecast into hazards for a given way of travelling.
/// Thresholds lean on public guidance (NWS wind/heat categories, Beaufort scale) and are
/// deliberately stricter for people on foot or on a bike.
public enum JourneyScoring {
    public static func hazards(for hour: JourneyHour, mode: TravelMode) -> [JourneyHazard] {
        let code = hour.conditionCode.lowercased()
        let rain = hour.precipitationMillimetersPerHour
        let gust = hour.windGustKph ?? hour.windSpeedKph * 1.4
        var result: [JourneyHazard] = []

        func add(_ kind: HazardKind, _ level: HazardLevel) {
            result.append(JourneyHazard(kind: kind, level: level))
        }

        // Storms first: they outrank everything else.
        if code.contains("thunder") || code.contains("storm") || code.contains("hurricane") || code.contains("hail") {
            add(.storm, .danger)
        }

        // Ice: freezing precipitation, or anything falling near zero.
        let freezingCode = code.contains("freezing") || code.contains("sleet") || code.contains("wintry")
        if freezingCode || (hour.temperatureCelsius <= 1 && rain >= 0.2) {
            add(.ice, .danger)
        }

        if code.contains("blizzard") || code.contains("heavysnow") {
            add(.snow, .danger)
        } else if code.contains("snow") || code.contains("flurries") {
            add(.snow, mode == .car ? .caution : .danger)
        }

        let isSnowOrIce = result.contains { $0.kind == .snow || $0.kind == .ice }
        if !isSnowOrIce {
            if rain >= 8 || code.contains("heavyrain") {
                add(.heavyRain, .danger)
            } else if rain >= 3 {
                add(.heavyRain, mode == .car ? .caution : .danger)
            } else if mode.isExposed, rain >= 0.3 || (hour.precipitationChance >= 0.5 && (code.contains("rain") || code.contains("drizzle"))) {
                add(.rain, .caution)
            }
        }

        let windLimits: (caution: Double, danger: Double) = switch mode {
        case .car: (65, 90)
        case .walking: (50, 75)
        case .cycling: (32, 50)
        }
        if gust >= windLimits.danger {
            add(.wind, .danger)
        } else if gust >= windLimits.caution {
            add(.wind, .caution)
        }

        if let visibility = hour.visibilityKm {
            if visibility < 0.2 {
                add(.fog, .danger)
            } else if visibility < 1 {
                add(.fog, .caution)
            }
        } else if code.contains("fog") {
            add(.fog, .caution)
        }

        if mode.isExposed {
            let feels = hour.apparentTemperatureCelsius
            if feels >= 39 {
                add(.heat, .danger)
            } else if feels >= 32 {
                add(.heat, .caution)
            } else if feels <= -12 {
                add(.cold, .danger)
            } else if feels <= 0 {
                add(.cold, .caution)
            }
            if !hour.isDaylight {
                add(.dark, .caution)
            }
        }

        return result
    }

    /// 0–100 for a single point. Dangers weigh far more than cautions.
    public static func score(for hazards: [JourneyHazard]) -> Int {
        let total = hazards.reduce(0) { sum, hazard in
            sum + Self.penalty(for: hazard)
        }
        return max(0, 100 - total)
    }

    static func penalty(for hazard: JourneyHazard) -> Int {
        switch (hazard.kind, hazard.level) {
        case (.storm, _), (.ice, _): 70
        case (_, .danger): 45
        case (.dark, .caution): 6
        case (.rain, .caution), (.cold, .caution): 14
        case (.snow, .caution), (.heavyRain, .caution): 22
        case (_, .caution): 18
        }
    }

    /// A route is as bad as its worst stretch, softened a little by the rest of it.
    public static func routeScore(_ scores: [Int]) -> Int? {
        guard let worst = scores.min() else { return nil }
        let mean = Double(scores.reduce(0, +)) / Double(scores.count)
        return Int((Double(worst) * 0.65 + mean * 0.35).rounded())
    }
}

/// Picks points along a route by distance, so a long highway stretch gets as many looks
/// as it deserves instead of one per hour of driving.
public enum RouteSampler {
    public static func samples(
        along coordinates: [JourneyCoordinate],
        travelTime: TimeInterval,
        mode: TravelMode,
        maximum: Int = 14
    ) -> [JourneySample] {
        guard let first = coordinates.first else { return [] }
        guard coordinates.count > 1 else {
            return [JourneySample(coordinate: first, distanceFromStart: 0, offset: 0)]
        }

        var cumulative: [Double] = [0]
        for index in 1..<coordinates.count {
            cumulative.append(cumulative[index - 1] + coordinates[index - 1].distance(to: coordinates[index]))
        }
        let total = cumulative.last ?? 0
        guard total > 0 else {
            return [JourneySample(coordinate: first, distanceFromStart: 0, offset: 0)]
        }

        let spacing = max(mode.sampleSpacingMeters, total / Double(maximum - 1))
        var targets = Array(stride(from: 0.0, to: total, by: spacing))
        if total - (targets.last ?? 0) > spacing * 0.35 || targets.count == 1 {
            targets.append(total)
        } else {
            targets[targets.count - 1] = total
        }

        var samples: [JourneySample] = []
        var segment = 1
        for target in targets {
            while segment < cumulative.count - 1 && cumulative[segment] < target {
                segment += 1
            }
            let start = cumulative[segment - 1]
            let length = cumulative[segment] - start
            let t = length > 0 ? min(max((target - start) / length, 0), 1) : 0
            let a = coordinates[segment - 1], b = coordinates[segment]
            let point = JourneyCoordinate(
                latitude: a.latitude + (b.latitude - a.latitude) * t,
                longitude: a.longitude + (b.longitude - a.longitude) * t
            )
            // Constant pace along the route: an approximation, stated as such in the UI.
            samples.append(JourneySample(coordinate: point, distanceFromStart: target, offset: travelTime * target / total))
        }
        return samples
    }
}

/// Reads already-fetched forecasts for any departure time. No network: trying thirteen
/// departure times costs nothing beyond the first fetch.
public enum JourneyAssessor {
    public static func assess(
        samples: [JourneySample],
        forecasts: [[JourneyHour]?],
        travelTime: TimeInterval,
        mode: TravelMode,
        departure: Date
    ) -> JourneyAssessment {
        let outlooks = samples.enumerated().map { index, sample -> SampleOutlook in
            let arrival = departure.addingTimeInterval(sample.offset)
            let hours = index < forecasts.count ? forecasts[index] : nil
            let hour = hours.flatMap { nearestHour(in: $0, to: arrival) }
            let hazards = hour.map { JourneyScoring.hazards(for: $0, mode: mode) } ?? []
            return SampleOutlook(
                sample: sample,
                arrival: arrival,
                hour: hour,
                hazards: hazards,
                score: hour.map { _ in JourneyScoring.score(for: hazards) }
            )
        }
        return JourneyAssessment(
            departure: departure,
            arrival: departure.addingTimeInterval(travelTime),
            outlooks: outlooks,
            score: JourneyScoring.routeScore(outlooks.compactMap(\.score))
        )
    }

    /// The forecast hour that covers `date`, if the forecast reaches that far.
    static func nearestHour(in hours: [JourneyHour], to date: Date) -> JourneyHour? {
        guard let best = hours.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }) else {
            return nil
        }
        return abs(best.date.timeIntervalSince(date)) <= 45 * 60 ? best : nil
    }

    /// Departure times to compare: now, then every half hour on the half hour.
    public static func departureTimes(from now: Date, count: Int = 13, calendar: Calendar = .current) -> [Date] {
        let minute = calendar.component(.minute, from: now)
        let toNextSlot = minute < 30 ? 30 - minute : 60 - minute
        // From the start of this minute. `date(bySetting: .second, value: 0)` looks forward for the
        // next zero second, so 10:17:30 gave a first slot of 10:31, not 10:30.
        let thisMinute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let firstSlot = calendar.date(
            byAdding: .minute,
            value: toNextSlot,
            to: thisMinute
        ) ?? now.addingTimeInterval(1800)
        return [now] + (0..<(count - 1)).map { firstSlot.addingTimeInterval(Double($0) * 1800) }
    }

    /// Leave now unless waiting is clearly (15+ points) better and not too far off.
    public static func advice(for options: [JourneyAssessment]) -> JourneyAdvice {
        guard let now = options.first else { return .unknown }
        guard let nowScore = now.score else { return .unknown }
        let candidates = options.dropFirst().filter { $0.score != nil && $0.coverage >= 0.6 }
        if let best = candidates.max(by: { ($0.score ?? 0, -$0.departure.timeIntervalSince1970) < ($1.score ?? 0, -$1.departure.timeIntervalSince1970) }),
           let bestScore = best.score, bestScore - nowScore >= 15 {
            // Take the earliest departure that gets within 5 points of the best.
            let earliest = candidates.first { ($0.score ?? 0) >= bestScore - 5 } ?? best
            return .leaveAt(earliest.departure, gain: (earliest.score ?? bestScore) - nowScore)
        }
        if nowScore < 45 { return .rough }
        return .goNow
    }
}
