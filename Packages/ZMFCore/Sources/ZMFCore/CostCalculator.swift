import Foundation

public enum PowerTrain: String, Codable, Sendable, CaseIterable, Identifiable {
    case gasoline, hybrid, electric, diesel
    public var id: String { rawValue }
}

public struct VehicleProfile: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    public var powerTrain: PowerTrain
    /// Miles per gallon for combustion and hybrid vehicles.
    public var milesPerGallon: Double
    /// Miles per kWh for electric vehicles.
    public var milesPerKWh: Double
    public var fuelPricePerGallon: Double
    public var electricityPricePerKWh: Double
    /// Optional per-mile wear estimate (tires, maintenance, depreciation).
    public var wearCostPerMile: Double

    public init(id: UUID = UUID(), name: String, powerTrain: PowerTrain, milesPerGallon: Double = 28,
                milesPerKWh: Double = 3.5, fuelPricePerGallon: Double = 3.50,
                electricityPricePerKWh: Double = 0.17, wearCostPerMile: Double = 0.10) {
        self.id = id
        self.name = name
        self.powerTrain = powerTrain
        self.milesPerGallon = milesPerGallon
        self.milesPerKWh = milesPerKWh
        self.fuelPricePerGallon = fuelPricePerGallon
        self.electricityPricePerKWh = electricityPricePerKWh
        self.wearCostPerMile = wearCostPerMile
    }

    /// Editable starting points. Every value is a user-overridable assumption,
    /// not a live price.
    public static let presets: [VehicleProfile] = [
        VehicleProfile(name: "Gasoline sedan", powerTrain: .gasoline, milesPerGallon: 30),
        VehicleProfile(name: "Gasoline SUV", powerTrain: .gasoline, milesPerGallon: 22),
        VehicleProfile(name: "Hybrid", powerTrain: .hybrid, milesPerGallon: 50),
        VehicleProfile(name: "Electric", powerTrain: .electric, milesPerKWh: 3.6),
    ]

    public func energyCost(miles: Double) -> Double {
        guard miles > 0 else { return 0 }
        switch powerTrain {
        case .electric:
            return milesPerKWh > 0 ? miles / milesPerKWh * electricityPricePerKWh : 0
        case .gasoline, .hybrid, .diesel:
            return milesPerGallon > 0 ? miles / milesPerGallon * fuelPricePerGallon : 0
        }
    }
}

/// All inputs to a total-journey cost estimate. Every field is a manual override.
public struct TripCostInput: Codable, Sendable, Equatable {
    public var oneWayMiles: Double = 0
    public var roundTrip: Bool = false
    public var travelers: Int = 1
    public var vehicle: VehicleProfile?
    public var includeVehicleWear: Bool = false
    public var tolls: Double = 0
    public var parking: Double = 0
    /// Per-person ticket price for one direction (0 when driving).
    public var ticketPricePerPerson: Double = 0
    public var baggageFeesPerPerson: Double = 0
    public var airportTransport: Double = 0
    public var localTransport: Double = 0
    public var accommodationPerNight: Double = 0
    public var nights: Int = 0
    public var rentalFeesPerDay: Double = 0
    public var rentalDays: Int = 0
    /// Applied to tickets, accommodation and rentals.
    public var taxRate: Double = 0
    public var foodPerPersonPerDay: Double = 0
    public var days: Int = 0

    public init() {}
}

public struct CostLine: Codable, Sendable, Equatable, Identifiable {
    public var id: String { label }
    public var label: String
    public var amount: Double
}

public struct TripCostBreakdown: Codable, Sendable, Equatable {
    public var lines: [CostLine]
    public var total: Double
    public var perTraveler: Double
    public var travelers: Int
    public var legs: Int
}

public enum TripCostCalculator {
    public static func roundCents(_ x: Double) -> Double { (x * 100).rounded() / 100 }

    public static func calculate(_ input: TripCostInput) -> TripCostBreakdown {
        let travelers = max(1, input.travelers)
        let legs = input.roundTrip ? 2 : 1
        let miles = max(0, input.oneWayMiles) * Double(legs)
        var lines: [CostLine] = []
        func add(_ label: String, _ amount: Double) {
            if amount > 0.0001 { lines.append(CostLine(label: label, amount: roundCents(amount))) }
        }

        var taxable = 0.0
        if let v = input.vehicle {
            add(v.powerTrain == .electric ? "Charging" : "Fuel", v.energyCost(miles: miles))
            if input.includeVehicleWear { add("Vehicle wear", miles * max(0, v.wearCostPerMile)) }
        }
        add("Tolls", input.tolls * Double(legs))
        add("Parking", input.parking)
        let tickets = input.ticketPricePerPerson * Double(travelers * legs)
        add("Tickets", tickets); taxable += tickets
        add("Baggage fees", input.baggageFeesPerPerson * Double(travelers * legs))
        add("Airport transportation", input.airportTransport)
        add("Local transportation", input.localTransport)
        let lodging = input.accommodationPerNight * Double(max(0, input.nights))
        add("Accommodation", lodging); taxable += lodging
        let rental = input.rentalFeesPerDay * Double(max(0, input.rentalDays))
        add("Rental fees", rental); taxable += rental
        add("Estimated taxes", taxable * max(0, input.taxRate))
        add("Food", input.foodPerPersonPerDay * Double(travelers * max(0, input.days)))

        let total = roundCents(lines.reduce(0) { $0 + $1.amount })
        return TripCostBreakdown(lines: lines, total: total, perTraveler: roundCents(total / Double(travelers)),
                                 travelers: travelers, legs: legs)
    }

    /// Savings of each priced option against the most expensive priced option.
    /// Options without a price are excluded rather than assumed.
    public static func savings(_ totals: [String: Double?]) -> [String: Double] {
        let priced = totals.compactMapValues { $0 }
        guard let maxTotal = priced.values.max() else { return [:] }
        return priced.mapValues { roundCents(maxTotal - $0) }
    }
}
