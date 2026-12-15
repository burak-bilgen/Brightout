import Foundation
import WizPathKit

/// Today's commute, judged on the real route and the forecast along it.
/// Morning: home to work. From 13:00: work to home.
struct CommuteBriefing: Equatable, Sendable {
    let originName: String
    let destinationName: String
    let mode: TravelMode
    let advice: JourneyAdvice
    let travelMinutes: Int
    /// Hazards for leaving now, worst first.
    let hazards: [JourneyHazard]
    let score: Int?

    var headline: String { JourneyText.headline(for: advice) }
    var detail: String { JourneyText.detail(advice: advice, hazards: hazards, travelMinutes: travelMinutes, mode: mode) }
}

protocol CommuteRouteService: Sendable {
    func commuteBriefing(home: SavedLocation, work: SavedLocation, mode: TravelMode, now: Date) async -> CommuteBriefing?
}

extension CommuteRouteService {
    func commuteBriefing(home: SavedLocation, work: SavedLocation, mode: TravelMode) async -> CommuteBriefing? {
        await commuteBriefing(home: home, work: work, mode: mode, now: .now)
    }
}

struct DefaultCommuteRouteService: CommuteRouteService {
    private let planner: JourneyPlanner

    init(planner: JourneyPlanner = JourneyServices.planner) {
        self.planner = planner
    }

    func commuteBriefing(home: SavedLocation, work: SavedLocation, mode: TravelMode, now: Date) async -> CommuteBriefing? {
        guard home.latitude != work.latitude || home.longitude != work.longitude else { return nil }

        let towardWork = Calendar.current.component(.hour, from: now) < 13
        let (origin, destination) = towardWork ? (home, work) : (work, home)
        // The departure hour is part of the key: tomorrow morning's commute is not this evening's.
        let hourSlot = Int(now.timeIntervalSince1970 / 1800)
        let route = "\(origin.latitude),\(origin.longitude)>\(destination.latitude),\(destination.longitude)"
        let key = "\(route)|\(mode.rawValue)|\(hourSlot)"

        if let cached = await CommuteCache.shared.value(for: key, now: now) {
            return cached
        }

        guard let plan = try? await planner.plan(
            from: JourneyCoordinate(latitude: origin.latitude, longitude: origin.longitude),
            to: JourneyCoordinate(latitude: destination.latitude, longitude: destination.longitude),
            mode: mode,
            now: now
        ), let best = plan.routes.first else {
            return nil
        }

        let briefing = CommuteBriefing(
            originName: origin.name,
            destinationName: destination.name,
            mode: mode,
            advice: best.advice,
            travelMinutes: Int((best.route.expectedTravelTime / 60).rounded()),
            hazards: best.now.hazards,
            score: best.now.score
        )
        await CommuteCache.shared.store(briefing, for: key, now: now)
        return briefing
    }
}

/// Half an hour is plenty: forecasts update hourly and commutes don't move.
private actor CommuteCache {
    static let shared = CommuteCache()
    private var entries: [String: (briefing: CommuteBriefing, at: Date)] = [:]

    func value(for key: String, now: Date) -> CommuteBriefing? {
        guard let entry = entries[key], abs(now.timeIntervalSince(entry.at)) < 30 * 60 else { return nil }
        return entry.briefing
    }

    func store(_ briefing: CommuteBriefing, for key: String, now: Date) {
        entries[key] = (briefing, now)
    }
}

/// The app-wide planner. The dependency container swaps in the simulator mock at launch.
enum JourneyServices {
    nonisolated(unsafe) static var planner = JourneyPlanner(weather: WeatherKitJourneyWeatherSource())
}

/// One place for how the journey engine's answers are put into words.
enum JourneyText {
    static func headline(for advice: JourneyAdvice) -> String {
        switch advice {
        case .goNow: L10n.text("journey_go_now")
        case .leaveAt(let date, _): L10n.formatted("journey_leave_at", time(date))
        case .rough: L10n.text("journey_rough")
        case .unknown: L10n.text("journey_unknown")
        }
    }

    static func detail(advice: JourneyAdvice, hazards: [JourneyHazard], travelMinutes: Int, mode: TravelMode) -> String {
        let duration = durationText(minutes: travelMinutes)
        switch advice {
        case .goNow:
            if let first = hazards.first {
                return L10n.formatted("journey_go_now_with", duration, hazardTitle(first.kind).lowercased(with: L10n.locale))
            }
            return L10n.formatted("journey_go_now_clear", duration)
        case .leaveAt:
            if let first = hazards.first {
                return L10n.formatted("journey_leave_at_detail", hazardTitle(first.kind).lowercased(with: L10n.locale), duration)
            }
            return L10n.formatted("journey_leave_at_plain", duration)
        case .rough:
            let names = hazards.prefix(2).map { hazardTitle($0.kind).lowercased(with: L10n.locale) }.joined(separator: L10n.text("journey_and"))
            return L10n.formatted("journey_rough_detail", names)
        case .unknown:
            return L10n.text("journey_unknown_detail")
        }
    }

    static func hazardTitle(_ kind: HazardKind) -> String {
        L10n.text("journey_hazard_\(kind.rawValue)")
    }

    static func hazardSymbol(_ kind: HazardKind) -> String {
        switch kind {
        case .storm: "cloud.bolt.fill"
        case .ice: "snowflake.circle.fill"
        case .snow: "snowflake"
        case .heavyRain: "cloud.heavyrain.fill"
        case .rain: "cloud.rain.fill"
        case .wind: "wind"
        case .fog: "cloud.fog.fill"
        case .heat: "thermometer.sun.fill"
        case .cold: "thermometer.snowflake"
        case .dark: "moon.fill"
        }
    }

    static func modeTitle(_ mode: TravelMode) -> String {
        L10n.text("travel_mode_\(mode.rawValue)")
    }

    static func durationText(minutes: Int) -> String {
        minutes < 60
            ? L10n.formatted("journey_minutes", String(minutes))
            : L10n.formatted("journey_hours_minutes", String(minutes / 60), String(format: "%02d", minutes % 60))
    }

    static func distanceText(meters: Double) -> String {
        let formatter = MeasurementFormatter()
        formatter.locale = L10n.locale
        formatter.unitOptions = .providedUnit
        let measurement: Measurement<UnitLength>
        if UnitSystem.current == .imperial {
            let miles = meters / 1609.344
            measurement = miles < 0.2 ? Measurement(value: meters * 3.28084, unit: .feet) : Measurement(value: miles, unit: .miles)
        } else {
            measurement = meters < 1000 ? Measurement(value: meters, unit: .meters) : Measurement(value: meters / 1000, unit: .kilometers)
        }
        formatter.numberFormatter.maximumFractionDigits = measurement.value < 10 && measurement.unit != .meters && measurement.unit != .feet ? 1 : 0
        return formatter.string(from: measurement)
    }

    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// "go", "wait" or "skip", matching the home page signal colours.
    static func signal(for advice: JourneyAdvice, score: Int?) -> String {
        switch advice {
        case .goNow: (score ?? 100) >= 70 ? "go" : "wait"
        case .leaveAt: "wait"
        case .rough: "skip"
        case .unknown: "wait"
        }
    }
}
