//
//  LocationService.swift
//  proactivity
//
//  Manages location permissions and pushes context to Firestore
//

import Foundation
import CoreLocation
import MapKit
import FirebaseFunctions

@Observable
@MainActor
final class LocationService: NSObject {
    private let locationManager = CLLocationManager()
    // Everyone waiting for the location request that is currently running
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
    private var timeoutTask: Task<Void, Never>?
    private var userId: String?
    private var timer: Timer?
    private var lastPlace: (location: CLLocation, name: String)?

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

        guard let location = await requestSharedLocation() else { return }

        self.lastLocation = location
        await pushContextToFirestore(location: location)
    }

    /// Callers that overlap share one request, so none of them is left waiting.
    private func requestSharedLocation() async -> CLLocation? {
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            guard waiters.count == 1 else { return }

            locationManager.requestLocation()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                self?.finishRequest(with: nil)
            }
        }
    }

    private func finishRequest(with location: CLLocation?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let finished = waiters
        waiters = []
        finished.forEach { $0.resume(returning: location) }
    }

    /// City name such as "Oklahoma City, OK", or nil if Apple Maps can't provide it quickly.
    private func placeName(for location: CLLocation) async -> String? {
        if let lastPlace, location.distance(from: lastPlace.location) < 500 {
            return lastPlace.name
        }
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }

        // Don't hold up the location update if the lookup is slow
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            request.cancel()
        }
        defer { timeout.cancel() }

        do {
            guard let item = try await request.mapItems.first,
                  let name = Self.cityAndRegion(from: item) else {
                print("[LocationService] No city found for this location")
                return nil
            }
            lastPlace = (location, name)
            return name
        } catch {
            print("[LocationService] City lookup failed: \(error)")
            return nil
        }
    }

    /// "Oklahoma City, OK". Apple leaves cityWithContext empty for some addresses, and
    /// puts a landmark in front of the city for others, so check it against the city name.
    private static func cityAndRegion(from item: MKMapItem) -> String? {
        let context = item.addressRepresentations?.cityWithContext ?? ""
        guard let city = item.addressRepresentations?.cityName, !city.isEmpty else {
            return context.isEmpty ? nil : context
        }
        if let range = context.range(of: city) {
            return String(context[range.lowerBound...])
        }
        if !context.isEmpty { return context }

        // Take the region from "..., Oklahoma City, OK  <ZIP>, United States"
        guard let address = item.address?.fullAddress,
              let range = address.range(of: city + ", ", options: .backwards) else { return city }
        let region = address[range.upperBound...]
            .prefix { $0 != "," && !$0.isNewline }
            .split(separator: " ")
            .filter { !$0.contains(where: \.isNumber) }
            .joined(separator: " ")
        return region.isEmpty ? city : "\(city), \(region)"
    }

    private func pushContextToFirestore(location: CLLocation) async {
        guard let userId else { return }

        do {
            let functions = Functions.functions()
            var locationData: [String: Any] = [
                "latitude": location.coordinate.latitude,
                "longitude": location.coordinate.longitude
            ]
            if let placeName = await placeName(for: location) {
                locationData["placeName"] = placeName
            }
            let data: [String: Any] = [
                "userId": userId,
                "location": locationData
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
            finishRequest(with: locations.last)
        }
    }

    nonisolated func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        print("[LocationService] Location error: \(error)")
        Task { @MainActor in
            finishRequest(with: nil)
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
