//
//  LocationService.swift
//  proactivity
//
//  Manages location permissions and pushes context to Firestore
//

import Foundation
import CoreLocation
import FirebaseFunctions

@Observable
@MainActor
final class LocationService: NSObject {
    private let locationManager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?
    private var userId: String?
    private var timer: Timer?

    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    private(set) var lastLocation: CLLocation?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorizationStatus = locationManager.authorizationStatus
        // Seed from the device's cached last-known location so button experiences
        // have coordinates immediately without waiting for a new fix.
        lastLocation = locationManager.location
    }

    func configure(userId: String) {
        self.userId = userId
    }

    func requestPermission() {
        locationManager.requestWhenInUseAuthorization()
    }

    func startPeriodicUpdates(interval: TimeInterval = 15 * 60) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.updateAndPushContext()
            }
        }
    }

    func stopPeriodicUpdates() {
        timer?.invalidate()
        timer = nil
    }

    /// Get a one-shot location fix and push to Firestore
    func updateAndPushContext() async {
        guard authorizationStatus == .authorizedWhenInUse ||
              authorizationStatus == .authorizedAlways else {
            return
        }

        let location = await withCheckedContinuation { continuation in
            self.continuation = continuation
            locationManager.requestLocation()
        }

        guard let location else { return }

        self.lastLocation = location
        await pushContextToFirestore(location: location)
    }

    private func pushContextToFirestore(location: CLLocation) async {
        guard let userId else { return }

        do {
            let functions = Functions.functions()
            let data: [String: Any] = [
                "userId": userId,
                "location": [
                    "latitude": location.coordinate.latitude,
                    "longitude": location.coordinate.longitude
                ]
            ]
            _ = try await functions.httpsCallable("updateUserContext").call(data)
        } catch {
            print("[LocationService] Error pushing context: \(error)")
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        Task { @MainActor in
            continuation?.resume(returning: locations.last)
            continuation = nil
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        print("[LocationService] Location error: \(error)")
        Task { @MainActor in
            continuation?.resume(returning: nil)
            continuation = nil
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            authorizationStatus = manager.authorizationStatus
            // Push context immediately when permission is granted so Firestore
            // has fresh location data even if authorization came in after startup.
            if manager.authorizationStatus == .authorizedWhenInUse ||
               manager.authorizationStatus == .authorizedAlways {
                await updateAndPushContext()
            }
        }
    }
}
