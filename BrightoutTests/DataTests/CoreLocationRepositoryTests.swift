@testable import Brightout
import CoreLocation
import Testing

@MainActor
private final class FakeLocationManager: LocationManaging {
    var authorizationStatus: CLAuthorizationStatus = .authorizedWhenInUse
    weak var delegate: (any CLLocationManagerDelegate)?
    var desiredAccuracy: CLLocationAccuracy = kCLLocationAccuracyBest
    private(set) var locationRequests = 0

    func requestWhenInUseAuthorization() {}
    func requestLocation() { locationRequests += 1 }
}

@MainActor
struct CoreLocationRepositoryTests {
    private let fake = FakeLocationManager()
    private let yakutsk = CLLocation(latitude: 62.03, longitude: 129.73)

    private func waitForRequest(count: Int = 1) async {
        for _ in 0..<200 where fake.locationRequests < count {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Lets the main-actor hop inside the delegate callbacks run.
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    @Test("Two callers waiting at once both get the fix, from one request")
    func concurrentCallersShareOneFix() async throws {
        let repository = CoreLocationRepository(manager: fake, timeout: .seconds(5))
        async let first = repository.getCurrentLocation()
        async let second = repository.getCurrentLocation()
        await waitForRequest()
        await settle()
        repository.locationManager(CLLocationManager(), didUpdateLocations: [yakutsk])
        let (one, two) = try await (first, second)
        #expect(one.latitude == 62.03)
        #expect(two.latitude == 62.03)
        #expect(fake.locationRequests == 1)
    }

    @Test("A temporary 'location unknown' keeps waiting for the next fix instead of failing")
    func locationUnknownIsNotAFailure() async throws {
        let repository = CoreLocationRepository(manager: fake, timeout: .seconds(5))
        async let fix = repository.getCurrentLocation()
        await waitForRequest()
        repository.locationManager(CLLocationManager(), didFailWithError: CLError(.locationUnknown))
        await settle()
        repository.locationManager(CLLocationManager(), didUpdateLocations: [yakutsk])
        #expect(try await fix.longitude == 129.73)
    }

    @Test("A fix that never comes times out as 'location unavailable'")
    func timesOut() async {
        let repository = CoreLocationRepository(manager: fake, timeout: .milliseconds(150))
        let start = ContinuousClock.now
        await #expect(throws: AppError.locationUnavailable) {
            _ = try await repository.getCurrentLocation()
        }
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test("A denied error reports the permission problem")
    func deniedIsPermission() async {
        let repository = CoreLocationRepository(manager: fake, timeout: .seconds(5))
        let fix = Task { try await repository.getCurrentLocation() }
        await waitForRequest()
        repository.locationManager(CLLocationManager(), didFailWithError: CLError(.denied))
        await #expect(throws: AppError.locationPermissionDenied) { _ = try await fix.value }
    }

    @Test("No permission fails at once, without asking Core Location for a fix")
    func noPermission() async {
        fake.authorizationStatus = .denied
        let repository = CoreLocationRepository(manager: fake, timeout: .seconds(5))
        await #expect(throws: AppError.locationPermissionDenied) {
            _ = try await repository.getCurrentLocation()
        }
        #expect(fake.locationRequests == 0)
    }
}
