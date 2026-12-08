import Foundation

public enum TravelSearchMode: Int, Codable, Sendable, CaseIterable, Identifiable {
    case cheapest = 1, fastest, smartBalance, zeroBudget, luxuryForLess
    case mysteryDestination, roadTrip, lastMinute, carFree, overnight

    public var id: Int { rawValue }
    public var code: String { String(format: "MODE %02d", rawValue) }

    public var title: String {
        switch self {
        case .cheapest: return "Cheapest Possible"
        case .fastest: return "Fastest Possible"
        case .smartBalance: return "Smart Balance"
        case .zeroBudget: return "Zero-Budget Adventure"
        case .luxuryForLess: return "Luxury for Less"
        case .mysteryDestination: return "Mystery Destination"
        case .roadTrip: return "Road Trip"
        case .lastMinute: return "Last-Minute Escape"
        case .carFree: return "Car-Free Travel"
        case .overnight: return "Overnight Travel"
        }
    }

    public var summary: String {
        switch self {
        case .cheapest: return "Lowest verified total price first."
        case .fastest: return "Shortest door-to-door time first."
        case .smartBalance: return "Balances price, time and transfers."
        case .zeroBudget: return "Only options with a verified price of $0."
        case .luxuryForLess: return "Higher comfort at the lowest verified price."
        case .mysteryDestination: return "An affordable destination picked within your budget."
        case .roadTrip: return "Driving route, stops and real costs."
        case .lastMinute: return "Departures within the next 72 hours."
        case .carFree: return "Walking, cycling, transit, rail and bus only."
        case .overnight: return "Overnight options that can replace a hotel night."
        }
    }

    public var symbol: String {
        switch self {
        case .cheapest: return "dollarsign.circle"
        case .fastest: return "bolt.circle"
        case .smartBalance: return "scale.3d"
        case .zeroBudget: return "figure.walk.circle"
        case .luxuryForLess: return "crown"
        case .mysteryDestination: return "questionmark.diamond"
        case .roadTrip: return "car.circle"
        case .lastMinute: return "clock.badge.exclamationmark"
        case .carFree: return "tram.circle"
        case .overnight: return "moon.stars"
        }
    }
}

public enum TransportKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case flight, train, intercityBus, localBus, transit, driving, carRental, ferry, walking, cycling, mixed
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .flight: return "Flight"
        case .train: return "Train"
        case .intercityBus: return "Long-distance bus"
        case .localBus: return "Local bus"
        case .transit: return "Public transit"
        case .driving: return "Driving"
        case .carRental: return "Car rental"
        case .ferry: return "Ferry"
        case .walking: return "Walking"
        case .cycling: return "Cycling"
        case .mixed: return "Mixed-mode"
        }
    }

    public var isCarFree: Bool {
        switch self {
        case .driving, .carRental, .flight: return false
        default: return true
        }
    }
}

/// Where a price came from. Every price shown in the app carries one of these.
public enum FareStatus: Codable, Sendable, Equatable {
    case liveVerified(retrievedAt: Date)
    case recentlyRetrieved(retrievedAt: Date)
    case cached(retrievedAt: Date)
    case userEstimate
    case calculatedEstimate
    case unavailable

    public var label: String {
        switch self {
        case .liveVerified: return "Live verified fare"
        case .recentlyRetrieved: return "Recently retrieved fare"
        case .cached: return "Cached fare"
        case .userEstimate: return "User-entered estimate"
        case .calculatedEstimate: return "Calculated estimate"
        case .unavailable: return "Price unavailable"
        }
    }

    public var hasPrice: Bool { self != .unavailable }

    /// Downgrades a live fare's label as it ages so cached data is never shown as live.
    public func aged(now: Date = Date()) -> FareStatus {
        switch self {
        case .liveVerified(let t), .recentlyRetrieved(let t):
            let age = now.timeIntervalSince(t)
            if age < 120 { return .liveVerified(retrievedAt: t) }
            if age < 3600 { return .recentlyRetrieved(retrievedAt: t) }
            return .cached(retrievedAt: t)
        default:
            return self
        }
    }
}

public struct TravelRequest: Codable, Sendable, Equatable {
    public var origin: String
    public var destination: String
    public var departure: Date
    public var returnDate: Date?
    public var travelers: Int
    public var maxBudget: Double?
    public var maxTravelHours: Double?
    public var checkedBags: Int
    public var flexibleDates: Bool
    public var preferred: Set<TransportKind>
    public var accessibilityNeeds: Bool
    public var mode: TravelSearchMode

    public init(origin: String, destination: String, departure: Date, returnDate: Date? = nil, travelers: Int = 1,
                maxBudget: Double? = nil, maxTravelHours: Double? = nil, checkedBags: Int = 0, flexibleDates: Bool = false,
                preferred: Set<TransportKind> = [], accessibilityNeeds: Bool = false, mode: TravelSearchMode = .smartBalance) {
        self.origin = origin
        self.destination = destination
        self.departure = departure
        self.returnDate = returnDate
        self.travelers = travelers
        self.maxBudget = maxBudget
        self.maxTravelHours = maxTravelHours
        self.checkedBags = checkedBags
        self.flexibleDates = flexibleDates
        self.preferred = preferred
        self.accessibilityNeeds = accessibilityNeeds
        self.mode = mode
    }
}

public struct TravelOption: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: TransportKind
    public var provider: String
    public var summary: String
    /// Total price for all travelers, or nil when no price is known.
    public var totalPrice: Double?
    public var fareStatus: FareStatus
    public var durationMinutes: Int?
    public var departure: Date?
    public var transfers: Int
    /// 0 basic … 3 premium.
    public var comfortLevel: Int
    public var isOvernight: Bool
    public var bookingURL: URL?

    public init(id: UUID = UUID(), kind: TransportKind, provider: String, summary: String, totalPrice: Double?,
                fareStatus: FareStatus, durationMinutes: Int?, departure: Date? = nil, transfers: Int = 0,
                comfortLevel: Int = 1, isOvernight: Bool = false, bookingURL: URL? = nil) {
        self.id = id
        self.kind = kind
        self.provider = provider
        self.summary = summary
        // A price can never exist alongside an "unavailable" status.
        self.totalPrice = fareStatus.hasPrice ? totalPrice : nil
        self.fareStatus = totalPrice == nil ? .unavailable : fareStatus
        self.durationMinutes = durationMinutes
        self.departure = departure
        self.transfers = transfers
        self.comfortLevel = comfortLevel
        self.isOvernight = isOvernight
        self.bookingURL = bookingURL
    }

    public var isVerifiedFree: Bool { totalPrice == 0 && fareStatus.hasPrice }
}

public enum TravelRanker {
    /// Filters and orders options for a search mode. Options with unknown prices
    /// are kept (so the user can open the provider) but always sorted after priced ones
    /// in price-driven modes, and never included in Zero-Budget results.
    public static func rank(_ options: [TravelOption], for request: TravelRequest, now: Date = Date()) -> [TravelOption] {
        var list = options
        switch request.mode {
        case .zeroBudget:
            list = list.filter { $0.isVerifiedFree }
        case .carFree:
            list = list.filter { $0.kind.isCarFree }
        case .overnight:
            list = list.filter { $0.isOvernight }
        case .lastMinute:
            list = list.filter { opt in
                guard let d = opt.departure else { return opt.kind == .driving || opt.kind == .walking || opt.kind == .cycling }
                let h = d.timeIntervalSince(now) / 3600
                return h >= 0 && h <= 72
            }
        case .luxuryForLess:
            list = list.filter { $0.comfortLevel >= 2 }
        case .roadTrip:
            list = list.filter { $0.kind == .driving || $0.kind == .carRental }
        default:
            break
        }
        if let budget = request.maxBudget {
            list = list.filter { $0.totalPrice.map { $0 <= budget } ?? true }
        }
        if let maxH = request.maxTravelHours {
            list = list.filter { $0.durationMinutes.map { Double($0) <= maxH * 60 } ?? true }
        }
        if !request.preferred.isEmpty && request.mode != .zeroBudget {
            let preferred = list.filter { request.preferred.contains($0.kind) }
            if !preferred.isEmpty { list = preferred }
        }

        func price(_ o: TravelOption) -> Double { o.totalPrice ?? .infinity }
        func minutes(_ o: TravelOption) -> Double { o.durationMinutes.map(Double.init) ?? .infinity }

        switch request.mode {
        case .fastest, .lastMinute:
            return list.sorted { (minutes($0), price($0)) < (minutes($1), price($1)) }
        case .smartBalance, .carFree, .roadTrip, .mysteryDestination:
            let priced = list.compactMap { $0.totalPrice }
            let timed = list.compactMap { $0.durationMinutes }
            let maxP = max(priced.max() ?? 1, 1)
            let maxT = Double(max(timed.max() ?? 1, 1))
            func score(_ o: TravelOption) -> Double {
                guard let p = o.totalPrice, let t = o.durationMinutes else { return .infinity }
                return 0.5 * p / maxP + 0.4 * Double(t) / maxT + 0.1 * Double(o.transfers)
            }
            return list.sorted { score($0) < score($1) }
        case .luxuryForLess:
            return list.sorted { (-$0.comfortLevel, price($0)) < (-$1.comfortLevel, price($1)) }
        case .cheapest, .zeroBudget, .overnight:
            return list.sorted { (price($0), minutes($0)) < (price($1), minutes($1)) }
        }
    }
}

/// Builds search links for official provider websites. Where the site does not
/// accept prefilled queries, the link opens its search page and says so.
public struct BookingLink: Sendable, Identifiable, Equatable {
    public var id: String { provider }
    public var provider: String
    public var kind: TransportKind
    public var url: URL
    public var prefillsSearch: Bool
}

public enum BookingLinkBuilder {
    static func encode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?/"))) ?? s
    }

    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    public static func links(for r: TravelRequest) -> [BookingLink] {
        let o = encode(r.origin), d = encode(r.destination)
        var q = "Flights from \(r.origin) to \(r.destination) on \(day(r.departure))"
        if let back = r.returnDate { q += " returning \(day(back))" }
        q += " for \(max(1, r.travelers)) adults"
        var out: [BookingLink] = []
        func add(_ provider: String, _ kind: TransportKind, _ s: String, _ prefill: Bool) {
            if let u = URL(string: s) { out.append(BookingLink(provider: provider, kind: kind, url: u, prefillsSearch: prefill)) }
        }
        add("Google Flights", .flight, "https://www.google.com/travel/flights?q=\(encode(q))", true)
        add("Amtrak", .train, "https://www.amtrak.com/", false)
        add("Greyhound", .intercityBus, "https://www.greyhound.com/", false)
        add("FlixBus", .intercityBus, "https://global.flixbus.com/", false)
        add("Rome2Rio (all modes)", .mixed, "https://www.rome2rio.com/map/\(o)/\(d)", true)
        add("Apple Maps transit", .transit, "https://maps.apple.com/?saddr=\(o)&daddr=\(d)&dirflg=r", true)
        return out
    }
}
