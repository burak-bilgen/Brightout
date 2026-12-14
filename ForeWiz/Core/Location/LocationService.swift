import CoreLocation
import Foundation

/// Hands out the device location for the forecast.
///
/// - Several callers (home, journey, background refresh) can ask at once; they share one request.
/// - A request never hangs: after `timeout` it answers with the last good fix, or fails.
/// - It never returns 0,0 or another unusable coordinate.
@MainActor
final class LocationService: NSObject, LocationRepository {
    private let manager: CLLocationManager
    private let timeout: TimeInterval
    private let defaults: UserDefaults
    private var authContinuations: [CheckedContinuation<LocationAuthorizationStatus, Never>] = []
    private var waiters: [CheckedContinuation<LocationCoordinate, any Error>] = []
    private var timeoutTask: Task<Void, Never>?

    /// A fix this recent is good enough to answer straight away.
    private let freshFixAge: TimeInterval = 5 * 60
    /// When no new fix comes, a remembered one this old still beats showing nothing.
    private let fallbackFixAge: TimeInterval = 24 * 60 * 60
    private static let lastFixKey = "location.lastGoodFix.v1"

    init(timeout: TimeInterval = 8.0, defaults: UserDefaults = .standard) {
        self.manager = CLLocationManager()
        self.timeout = timeout
        self.defaults = defaults
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 500
    }
}

extension LocationService {
    var authorizationStatus: LocationAuthorizationStatus {
        AuthorizationMapper.map(manager.authorizationStatus)
    }

    func requestAuthorization() async -> LocationAuthorizationStatus {
        guard manager.authorizationStatus == .notDetermined else {
            return authorizationStatus
        }
        return await withCheckedContinuation { continuation in
            authContinuations.append(continuation)
            if authContinuations.count == 1 {
                manager.requestWhenInUseAuthorization()
            }
        }
    }

    func getCurrentLocation() async throws -> LocationCoordinate {
        var status = authorizationStatus
        if status == .notDetermined {
            status = await requestAuthorization()
        }
        guard status == .authorized else {
            throw AppError.locationPermissionDenied
        }

        if let fix = recentFix(maxAge: freshFixAge) {
            return fix
        }

        return try await withCheckedThrowingContinuation { continuation in
            waiters.append(continuation)
            guard waiters.count == 1 else { return }
            manager.requestLocation()
            timeoutTask = Task { [weak self, timeout] in
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled else { return }
                self?.finishWithFallback(AppError.locationUnavailable)
            }
        }
    }

    private func finish(with coordinate: LocationCoordinate) {
        remember(coordinate)
        resumeAll(.success(coordinate))
    }

    /// No new fix: answer with a remembered one if there is one, otherwise fail.
    private func finishWithFallback(_ error: AppError) {
        if error != .locationPermissionDenied, let fix = recentFix(maxAge: fallbackFixAge) {
            resumeAll(.success(fix))
        } else {
            resumeAll(.failure(error))
        }
    }

    private func resumeAll(_ result: Result<LocationCoordinate, AppError>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume(with: result.mapError { $0 as any Error })
        }
    }

    private func recentFix(maxAge: TimeInterval) -> LocationCoordinate? {
        if let location = manager.location,
           abs(location.timestamp.timeIntervalSinceNow) <= maxAge,
           location.horizontalAccuracy >= 0 {
            let coordinate = LocationCoordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            if coordinate.isUsable { return coordinate }
        }
        guard let stored = defaults.dictionary(forKey: Self.lastFixKey),
              let latitude = stored["lat"] as? Double,
              let longitude = stored["lon"] as? Double,
              let time = stored["t"] as? Double,
              Date().timeIntervalSince1970 - time <= maxAge else { return nil }
        let coordinate = LocationCoordinate(latitude: latitude, longitude: longitude)
        return coordinate.isUsable ? coordinate : nil
    }

    private func remember(_ coordinate: LocationCoordinate) {
        defaults.set(["lat": coordinate.latitude, "lon": coordinate.longitude, "t": Date().timeIntervalSince1970], forKey: Self.lastFixKey)
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = AuthorizationMapper.map(manager.authorizationStatus)
            guard status != .notDetermined else { return }
            let pending = authContinuations
            authContinuations.removeAll()
            pending.forEach { $0.resume(returning: status) }
            if status != .authorized, !waiters.isEmpty {
                resumeAll(.failure(.locationPermissionDenied))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard !waiters.isEmpty else { return }
            let coordinate = locations
                .filter { $0.horizontalAccuracy >= 0 }
                .last
                .map { LocationCoordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
            if let coordinate, coordinate.isUsable {
                finish(with: coordinate)
            } else {
                finishWithFallback(.locationUnavailable)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in
            guard !waiters.isEmpty else { return }
            let denied = (error as? CLError)?.code == .denied
            finishWithFallback(denied ? .locationPermissionDenied : .locationUnavailable)
        }
    }
}

private enum AuthorizationMapper {
    static func map(_ status: CLAuthorizationStatus) -> LocationAuthorizationStatus {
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
