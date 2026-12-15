import ActivityKit
import Foundation
import MapKit
import Observation
import WizPathKit

/// Drives the journey screen: pick a destination, plan, compare routes and departure times.
@MainActor
@Observable
final class JourneyViewModel {
    enum Phase: Equatable {
        case choosing
        case planning
        case planned
        case failed(String)
    }

    struct Destination: Equatable {
        let name: String
        let subtitle: String
        let coordinate: JourneyCoordinate
    }

    var mode: TravelMode
    var query = "" {
        didSet { search.update(query: query) }
    }
    private(set) var phase: Phase = .choosing
    private(set) var destination: Destination?
    private(set) var plan: JourneyPlan?
    var selectedRouteID: Int?
    /// Index into the route's departure options; 0 is "leave now".
    var selectedDeparture = 0
    private(set) var activeActivityID: String?
    /// Later departures are a Plus feature. Without it the advice must not pick a later slot that
    /// the user can't see or change: the picker showed "now" while the poster showed 11:30.
    var allowsLaterDepartures = false {
        didSet { if allowsLaterDepartures == false { selectedDeparture = 0 } }
    }
    /// Only the newest plan may land: switching car → walk while the car plan was loading
    /// used to show the car routes under "walk".
    private var planGeneration = 0
    /// Where the trip starts: the same location the forecast uses, not whatever the map guesses.
    private(set) var origin: LocationCoordinate?

    let search = PlaceSearch()
    let quickPlaces: [SavedLocation]

    private let planner: JourneyPlanner
    private let currentLocation: () async throws -> LocationCoordinate

    init(
        planner: JourneyPlanner,
        mode: TravelMode,
        quickPlaces: [SavedLocation],
        currentLocation: @escaping () async throws -> LocationCoordinate
    ) {
        self.planner = planner
        self.mode = mode
        self.quickPlaces = quickPlaces
        self.currentLocation = currentLocation
        activeActivityID = Activity<JourneyActivityAttributes>.activities.first?.id
        Task { await refreshTrip() }
    }

    var selectedRoute: PlannedRoute? {
        guard let plan else { return nil }
        return plan.routes.first { $0.id == selectedRouteID } ?? plan.routes.first
    }

    var assessment: JourneyAssessment? {
        guard let route = selectedRoute else { return nil }
        let index = min(selectedDeparture, route.options.count - 1)
        return route.options[index]
    }

    // MARK: Actions

    /// Finds the starting point once, so the map and place search open around it.
    func locate() async {
        guard origin == nil, let here = try? await currentLocation(), here.isUsable else { return }
        origin = here
        search.focus(on: here)
    }

    func choose(_ completion: MKLocalSearchCompletion) async {
        guard let item = await search.resolve(completion) else {
            phase = .failed(L10n.text("journey_error_place"))
            return
        }
        let coordinate = item.placemark.coordinate
        await go(to: Destination(
            name: item.name ?? completion.title,
            subtitle: completion.subtitle,
            coordinate: JourneyCoordinate(latitude: coordinate.latitude, longitude: coordinate.longitude)
        ))
    }

    func choose(_ place: SavedLocation) async {
        await go(to: Destination(
            name: place.name,
            subtitle: place.address,
            coordinate: JourneyCoordinate(latitude: place.latitude, longitude: place.longitude)
        ))
    }

    func setMode(_ newMode: TravelMode) async {
        guard newMode != mode else { return }
        mode = newMode
        if let destination { await go(to: destination) }
    }

    func reset() {
        planGeneration += 1
        destination = nil
        plan = nil
        query = ""
        selectedDeparture = 0
        selectedRouteID = nil
        phase = .choosing
    }

    func retry() async {
        if let destination { await go(to: destination) } else { phase = .choosing }
    }

    private func go(to destination: Destination) async {
        planGeneration += 1
        let generation = planGeneration
        let mode = self.mode
        self.destination = destination
        plan = nil
        phase = .planning
        selectedDeparture = 0
        selectedRouteID = nil
        do {
            let here = try await currentLocation()
            guard here.isUsable else { throw LocationError.unusable }
            guard generation == planGeneration else { return }
            origin = here
            search.focus(on: here)
            let plan = try await planner.plan(
                from: JourneyCoordinate(latitude: here.latitude, longitude: here.longitude),
                to: destination.coordinate,
                mode: mode
            )
            guard generation == planGeneration else { return }
            self.plan = plan
            selectedRouteID = plan.routes.first?.id
            if allowsLaterDepartures,
               case .leaveAt(let date, _) = plan.routes.first?.advice,
               let index = plan.routes.first?.options.firstIndex(where: { $0.departure == date }) {
                selectedDeparture = index
            }
            phase = .planned
            HapticEngine.shared.success()
        } catch let error as JourneyError {
            guard generation == planGeneration else { return }
            phase = .failed(L10n.text(error == .tooFar ? "journey_error_too_far" : (error == .timedOut ? "journey_error_timeout" : "journey_error_route")))
            HapticEngine.shared.error()
        } catch {
            guard generation == planGeneration else { return }
            phase = .failed(L10n.text("journey_error_location"))
            HapticEngine.shared.error()
        }
    }

    // MARK: Live Activity

    var canStartTrip: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func toggleTrip() async {
        if activeActivityID != nil {
            await endAllTrips()
            return
        }
        guard let route = selectedRoute, let destination else { return }
        // The trip the user picked: a later departure if one is selected, not always "now".
        let departure = max(assessment?.departure ?? .now, .now)
        let trip = route.assessment(departingAt: departure)
        // One trip at a time: an older one left running would keep showing a stale journey.
        await endAllTrips()
        do {
            let activity = try Activity.request(
                attributes: JourneyActivityAttributes(destinationName: destination.name, modeRaw: mode.rawValue, languageCode: L10n.currentLanguageCode),
                content: Self.content(for: trip, advice: route.advice)
            )
            activeActivityID = activity.id
            HapticEngine.shared.success()
        } catch {
            HapticEngine.shared.error()
        }
    }

    /// Ends a trip whose arrival has passed and moves a running one on to the current forecast.
    /// The Live Activity used to stay on the lock screen for hours, never updated and never ended.
    func refreshTrip(now: Date = .now) async {
        for activity in Activity<JourneyActivityAttributes>.activities {
            let state = activity.content.state
            if Self.isFinished(arrival: state.arrival, now: now) {
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
                if activity.id == activeActivityID { activeActivityID = nil }
                continue
            }
            if activity.id == activeActivityID, let route = selectedRoute {
                let departure = Self.trackedDeparture(
                    arrival: state.arrival, travelTime: route.route.expectedTravelTime, now: now
                )
                let trip = route.assessment(departingAt: departure)
                await activity.update(Self.content(for: trip, advice: route.advice))
            }
        }
        if activeActivityID == nil {
            activeActivityID = Activity<JourneyActivityAttributes>.activities.first?.id
        }
    }

    /// Ends trips that have arrived, even when the journey screen isn't open.
    static func endFinishedTrips(now: Date = .now) async {
        for activity in Activity<JourneyActivityAttributes>.activities
        where isFinished(arrival: activity.content.state.arrival, now: now) {
            await activity.end(
                ActivityContent(state: activity.content.state, staleDate: nil),
                dismissalPolicy: .immediate
            )
        }
    }

    private func endAllTrips() async {
        for activity in Activity<JourneyActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        activeActivityID = nil
    }

    /// How long a trip stays on the lock screen after its arrival time.
    static let finishGrace: TimeInterval = 15 * 60

    static func isFinished(arrival: Date, now: Date) -> Bool {
        now > arrival.addingTimeInterval(finishGrace)
    }

    /// The departure a running trip is re-scored for: the planned one, or now once you're on the way.
    static func trackedDeparture(arrival: Date, travelTime: TimeInterval, now: Date) -> Date {
        max(now, arrival.addingTimeInterval(-travelTime))
    }

    private static func headline(for trip: JourneyAssessment) -> String {
        guard let hazard = trip.hazards.first else { return L10n.text("journey_live_clear") }
        return L10n.formatted("journey_live_watch", JourneyText.hazardTitle(hazard.kind).lowercased(with: L10n.locale))
    }

    private static func content(
        for trip: JourneyAssessment,
        advice: JourneyAdvice
    ) -> ActivityContent<JourneyActivityAttributes.ContentState> {
        let state = JourneyActivityAttributes.ContentState(
            signal: JourneyText.signal(for: advice, score: trip.score),
            headline: headline(for: trip),
            detail: trip.firstHazardOutlook.map { L10n.formatted("journey_live_from", JourneyText.time($0.arrival)) },
            symbolName: trip.outlooks.first?.hour?.symbolName ?? "cloud.sun.fill",
            arrival: trip.arrival,
            score: trip.score ?? 0
        )
        return ActivityContent(state: state, staleDate: trip.arrival.addingTimeInterval(finishGrace))
    }
}

extension JourneyViewModel: Identifiable {}

private enum LocationError: Error {
    case unusable
}

/// Apple's place autocomplete, wrapped for SwiftUI.
@MainActor
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    /// Ranks nearby places first instead of matches on the other side of the world.
    func focus(on location: LocationCoordinate) {
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude),
            latitudinalMeters: 60_000,
            longitudinalMeters: 60_000
        )
    }

    func update(query: String) {
        if query.trimmingCharacters(in: .whitespaces).count < 2 {
            results = []
            completer.cancel()
        } else {
            completer.queryFragment = query
        }
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let request = MKLocalSearch.Request(completion: completion)
        return try? await MKLocalSearch(request: request).start().mapItems.first
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = Array(completer.results.prefix(6))
        Task { @MainActor in self.results = results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.results = [] }
    }
}
