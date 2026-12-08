import Foundation
import MapKit
import Observation
import ZMFCore

/// Travel comparison. Live fares require an authorized provider API, none of which is
/// configured in v0.1 — so paid modes show "Price unavailable" plus an official booking
/// link, and only driving/walking/cycling costs are calculated (with labeled assumptions).
@MainActor
@Observable
final class TravelModel {
    var origin = "Current Location"
    var destination = ""
    var departure = Date()
    var hasReturn = false
    var returnDate = Date().addingTimeInterval(3 * 86_400)
    var travelers = 1
    var budgetText = ""
    var maxHoursText = ""
    var checkedBags = 0
    var flexibleDates = false
    var accessibility = false
    var mode: TravelSearchMode = .smartBalance
    var preferred: Set<TransportKind> = []

    // Driving cost inputs (all overridable)
    var tolls: Double = 0
    var parking: Double = 0
    var nights = 0
    var lodgingPerNight: Double = 0
    var foodPerDay: Double = 0
    var includeWear = false

    /// User-entered fare estimates, keyed by provider.
    var userEstimates: [String: Double] = [:]

    private(set) var options: [TravelOption] = []
    private(set) var ranked: [TravelOption] = []
    private(set) var drivingBreakdown: TripCostBreakdown?
    private(set) var links: [BookingLink] = []
    private(set) var isSearching = false
    private(set) var message: String?

    let settings: AppSettings
    let location: LocationService

    init(settings: AppSettings, location: LocationService) {
        self.settings = settings
        self.location = location
    }

    var request: TravelRequest {
        TravelRequest(origin: origin, destination: destination, departure: departure, returnDate: hasReturn ? returnDate : nil,
                      travelers: travelers, maxBudget: Double(budgetText), maxTravelHours: Double(maxHoursText),
                      checkedBags: checkedBags, flexibleDates: flexibleDates, preferred: preferred,
                      accessibilityNeeds: accessibility, mode: mode)
    }

    private func mapItem(for text: String) async -> MKMapItem? {
        if text.lowercased() == "current location" || text.isEmpty { return MKMapItem.forCurrentLocation() }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = text
        return try? await MKLocalSearch(request: r).start().mapItems.first
    }

    func search() async {
        guard !destination.trimmingCharacters(in: .whitespaces).isEmpty else { message = "Enter a destination."; return }
        isSearching = true
        message = nil
        defer { isSearching = false }
        var originLabel = origin
        if origin.lowercased() == "current location", let loc = location.location,
           let placemark = try? await CLGeocoder().reverseGeocodeLocation(loc).first {
            originLabel = [placemark.locality, placemark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
        }
        var linkRequest = request
        linkRequest.origin = originLabel
        links = BookingLinkBuilder.links(for: linkRequest)

        var opts: [TravelOption] = []
        if settings.allowNetwork, let from = await mapItem(for: origin), let to = await mapItem(for: destination) {
            let r = MKDirections.Request()
            r.source = from
            r.destination = to
            r.transportType = .automobile
            r.tollPreference = settings.avoidTolls ? .avoid : .any
            if let route = try? await MKDirections(request: r).calculate().routes.first {
                var input = TripCostInput()
                input.oneWayMiles = route.distance / 1609.344
                input.roundTrip = hasReturn
                input.travelers = travelers
                input.vehicle = settings.vehicle
                input.includeVehicleWear = includeWear
                input.tolls = tolls
                input.parking = parking
                input.nights = nights
                input.accommodationPerNight = lodgingPerNight
                input.foodPerPersonPerDay = foodPerDay
                input.days = max(nights, 1)
                let b = TripCostCalculator.calculate(input)
                drivingBreakdown = b
                opts.append(TravelOption(kind: .driving, provider: "Drive (\(settings.vehicle.name))",
                                         summary: String(format: "%.0f mi · %@", input.oneWayMiles, route.name),
                                         totalPrice: b.total, fareStatus: .calculatedEstimate,
                                         durationMinutes: Int(route.expectedTravelTime / 60), departure: departure))
                // Walking/cycling only when plausible.
                if route.distance < 40_000 {
                    r.transportType = .walking
                    if let walk = try? await MKDirections(request: r).calculate().routes.first {
                        opts.append(TravelOption(kind: .walking, provider: "Walk", summary: String(format: "%.1f mi", walk.distance / 1609.344),
                                                 totalPrice: 0, fareStatus: .calculatedEstimate, durationMinutes: Int(walk.expectedTravelTime / 60)))
                        // Cycling estimated at 12 mph along the walking route (MapKit has no cycling routing here).
                        opts.append(TravelOption(kind: .cycling, provider: "Cycle (estimate)", summary: "12 mph average along the walking route",
                                                 totalPrice: 0, fareStatus: .calculatedEstimate, durationMinutes: Int(walk.distance / 1609.344 / 12 * 60)))
                    }
                }
            } else {
                message = "Driving route unavailable (offline or no road route)."
            }
            r.transportType = .transit
            if let eta = try? await MKDirections(request: r).calculateETA() {
                opts.append(TravelOption(kind: .transit, provider: "Public transit (Apple Maps)", summary: "Fare not provided by MapKit",
                                         totalPrice: userEstimates["Public transit (Apple Maps)"], fareStatus: userEstimates["Public transit (Apple Maps)"] == nil ? .unavailable : .userEstimate,
                                         durationMinutes: Int(eta.expectedTravelTime / 60), departure: eta.expectedDepartureDate,
                                         bookingURL: links.first { $0.kind == .transit }?.url))
            }
        } else if !settings.allowNetwork {
            message = "Network is off: only your own estimates can be compared."
        }

        // Providers without an authorized fare API: never invent a price.
        for link in links where link.kind != .transit {
            let estimate = userEstimates[link.provider]
            opts.append(TravelOption(kind: link.kind, provider: link.provider,
                                     summary: link.prefillsSearch ? "Opens a prefilled search" : "Opens the official site",
                                     totalPrice: estimate, fareStatus: estimate == nil ? .unavailable : .userEstimate,
                                     durationMinutes: nil, departure: departure, comfortLevel: link.kind == .flight ? 2 : 1,
                                     isOvernight: false, bookingURL: link.url))
        }
        options = opts
        ranked = TravelRanker.rank(opts, for: request)
        if ranked.isEmpty { message = (message.map { $0 + " " } ?? "") + "No options match \(mode.title) with the current filters." }
    }

    func setEstimate(_ value: Double?, for provider: String) {
        userEstimates[provider] = value
        options = options.map { o in
            guard o.provider == provider, o.fareStatus == .unavailable || o.fareStatus == .userEstimate else { return o }
            return TravelOption(id: o.id, kind: o.kind, provider: o.provider, summary: o.summary, totalPrice: value,
                                fareStatus: value == nil ? .unavailable : .userEstimate, durationMinutes: o.durationMinutes,
                                departure: o.departure, transfers: o.transfers, comfortLevel: o.comfortLevel,
                                isOvernight: o.isOvernight, bookingURL: o.bookingURL)
        }
        ranked = TravelRanker.rank(options, for: request)
    }
}
