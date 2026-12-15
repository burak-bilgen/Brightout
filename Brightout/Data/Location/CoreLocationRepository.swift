import CoreLocation
import Foundation

/// The part of `CLLocationManager` the repository uses, so tests can stand in for it.
protocol LocationManaging: AnyObject {
    var authorizationStatus: CLAuthorizationStatus { get }
    var delegate: (any CLLocationManagerDelegate)? { get set }
    var desiredAccuracy: CLLocationAccuracy { get set }
    func requestWhenInUseAuthorization()
    func requestLocation()
}

extension CLLocationManager: LocationManaging {}

/// Core Location behind async calls. Main-actor isolated, like `CLLocationManager` wants.
///
/// Several callers can ask at once (the home page, the journey screen, an app refresh): they all wait
/// for the same answer. Before, a second request resumed the first one with an error.
@MainActor
final class CoreLocationRepository: NSObject, LocationRepository {
    private let manager: any LocationManaging
    private var authorizationWaiters: [CheckedContinuation<LocationAuthorizationStatus, Never>] = []
    private var locationWaiters: [CheckedContinuation<LocationCoordinate, any Error>] = []
    /// Gives up on a fix that never comes, so the page can fall back instead of spinning forever.
    private var timeoutTask: Task<Void, Never>?
    private let timeout: Duration

    init(manager: any LocationManaging = CLLocationManager(), timeout: Duration = .seconds(15)) {
        self.manager = manager
        self.timeout = timeout
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestAuthorization() async -> LocationAuthorizationStatus {
        let status = manager.authorizationStatus
        guard status == .notDetermined else {
            return Self.map(status)
        }

        return await withCheckedContinuation { continuation in
            authorizationWaiters.append(continuation)
            if authorizationWaiters.count == 1 {
                manager.requestWhenInUseAuthorization()
            }
        }
    }

    func getCurrentLocation() async throws -> LocationCoordinate {
        let status = manager.authorizationStatus

        if status == .notDetermined {
            let requestedStatus = await requestAuthorization()
            guard requestedStatus == .authorized else {
                throw AppError.locationPermissionDenied
            }
        } else if Self.map(status) != .authorized {
            throw AppError.locationPermissionDenied
        }

        return try await withCheckedThrowingContinuation { continuation in
            locationWaiters.append(continuation)
            guard locationWaiters.count == 1 else { return }
            manager.requestLocation()
            timeoutTask?.cancel()
            timeoutTask = Task { [weak self, timeout] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.finishLocation(with: .failure(AppError.locationUnavailable))
            }
        }
    }

    private func finishAuthorization(with status: LocationAuthorizationStatus) {
        let waiters = authorizationWaiters
        authorizationWaiters = []
        waiters.forEach { $0.resume(returning: status) }
    }

    private func finishLocation(with result: Result<LocationCoordinate, any Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let waiters = locationWaiters
        locationWaiters = []
        waiters.forEach { $0.resume(with: result) }
    }

    nonisolated static func map(_ status: CLAuthorizationStatus) -> LocationAuthorizationStatus {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            .authorized
        case .denied:
            .denied
        case .restricted:
            .restricted
        case .notDetermined:
            .notDetermined
        @unknown default:
            .restricted
        }
    }
}

extension CoreLocationRepository: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = Self.map(manager.authorizationStatus)
        // Called once when the manager is created, before the user has answered: keep waiting then.
        guard status != .notDetermined else { return }
        Task { @MainActor in self.finishAuthorization(with: status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last.map {
            LocationCoordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        Task { @MainActor in
            if let coordinate {
                self.finishLocation(with: .success(coordinate))
            } else {
                self.finishLocation(with: .failure(AppError.locationUnavailable))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let denied = (error as? CLError)?.code == .denied
        // kCLErrorLocationUnknown is temporary: Core Location keeps trying, so keep waiting for it.
        let unknown = (error as? CLError)?.code == .locationUnknown
        guard !unknown else { return }
        let failure = denied ? AppError.locationPermissionDenied : AppError.locationUnavailable
        Task { @MainActor in self.finishLocation(with: .failure(failure)) }
    }
}
