import Foundation
import CoreLocation
import MapKit
import Observation
import ZMFCore

@MainActor
@Observable
final class LocationService: NSObject {
    private(set) var location: CLLocation?
    private(set) var heading: CLHeading?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var lastError: String?
    @ObservationIgnored var onUpdate: (@MainActor (CLLocation) -> Void)?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private(set) var isNavigationMode = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        authorization = manager.authorizationStatus
    }

    var isAuthorized: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }

    var speed: Double { max(0, location?.speed ?? 0) }

    /// Moving faster than ~11 mph with good GPS — treated as driving.
    var isLikelyDriving: Bool { (location?.speed ?? 0) > 5 && (location?.horizontalAccuracy ?? 999) < 65 }

    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    func start() {
        guard isAuthorized else { requestPermission(); return }
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
    }

    /// Background updates are enabled only during active guidance.
    func beginNavigationMode() {
        isNavigationMode = true
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        if isAuthorized {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.pausesLocationUpdatesAutomatically = false
        }
        start()
    }

    func endNavigationMode() {
        isNavigationMode = false
        manager.allowsBackgroundLocationUpdates = false
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
    }

    static func fix(from l: CLLocation) -> LocationFix {
        LocationFix(coordinate: GeoPoint(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude),
                    horizontalAccuracy: l.horizontalAccuracy, course: l.course, speed: l.speed, timestamp: l.timestamp)
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if self.isAuthorized { self.start() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.location = last
            self.lastError = nil
            self.onUpdate?(last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        Task { @MainActor in self.heading = newHeading }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.lastError = message }
    }
}

/// Address / place search with MapKit (online). Suggestions update as the user types.
@MainActor
@Observable
final class SearchService: NSObject {
    var query = "" { didSet { completer.queryFragment = query } }
    private(set) var suggestions: [MKLocalSearchCompletion] = []
    private(set) var isSearching = false
    private(set) var error: String?
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func setRegion(_ region: MKCoordinateRegion) { completer.region = region }

    func resolve(_ completion: MKLocalSearchCompletion) async -> [MKMapItem] {
        await run(MKLocalSearch.Request(completion: completion))
    }

    func search(_ text: String, near region: MKCoordinateRegion?) async -> [MKMapItem] {
        // Coordinate entry, e.g. "40.7128, -74.0060"
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]), abs(lat) <= 90, abs(lon) <= 180 {
            let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
            item.name = String(format: "%.5f, %.5f", lat, lon)
            return [item]
        }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = text
        if let region { r.region = region }
        return await run(r)
    }

    func nearby(_ category: MKPointOfInterestCategory, region: MKCoordinateRegion) async -> [MKMapItem] {
        let r = MKLocalPointsOfInterestRequest(coordinateRegion: region)
        r.pointOfInterestFilter = MKPointOfInterestFilter(including: [category])
        isSearching = true
        defer { isSearching = false }
        do { return try await MKLocalSearch(request: r).start().mapItems } catch {
            self.error = "Search unavailable: \(error.localizedDescription)"
            return []
        }
    }

    private func run(_ r: MKLocalSearch.Request) async -> [MKMapItem] {
        isSearching = true
        defer { isSearching = false }
        do {
            let response = try await MKLocalSearch(request: r).start()
            error = nil
            return response.mapItems
        } catch {
            self.error = "Search unavailable (offline or no results)."
            return []
        }
    }
}

extension SearchService: MKLocalSearchCompleterDelegate {
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor in self.suggestions = Array(results.prefix(8)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.suggestions = [] }
    }
}
