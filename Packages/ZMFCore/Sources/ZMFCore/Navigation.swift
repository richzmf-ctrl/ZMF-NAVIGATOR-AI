import Foundation

// MARK: - State machine

public enum NavigationState: String, Codable, Sendable, CaseIterable {
    case idle, searching, routePreview, navigating, offRoute, recalculating
    case gpsUnavailable, offline, arrived, ended

    public var displayName: String {
        switch self {
        case .idle: return "Idle"
        case .searching: return "Searching"
        case .routePreview: return "Route preview"
        case .navigating: return "Navigating"
        case .offRoute: return "Off route"
        case .recalculating: return "Recalculating"
        case .gpsUnavailable: return "GPS unavailable"
        case .offline: return "Offline"
        case .arrived: return "Arrived"
        case .ended: return "Ended"
        }
    }

    /// States in which a guidance session is active.
    public var isGuidanceActive: Bool {
        switch self {
        case .navigating, .offRoute, .recalculating, .gpsUnavailable: return true
        default: return false
        }
    }
}

public enum NavigationEvent: Equatable, Sendable {
    case beginSearch
    case cancelSearch
    case routesReady
    case routingFailed(offline: Bool)
    case start
    case leftRoute
    case rejoinedRoute
    case rerouteRequested
    case rerouteSucceeded
    case rerouteFailed(offline: Bool)
    case gpsLost
    case gpsRestored
    case arrived
    case end
    case reset
}

/// Explicit, table-driven navigation state machine. Invalid transitions are rejected
/// (return `nil`) instead of silently moving to an undefined state.
public struct NavigationStateMachine: Sendable {
    public private(set) var state: NavigationState
    public private(set) var history: [NavigationState]

    public init(state: NavigationState = .idle) {
        self.state = state
        self.history = [state]
    }

    public static func next(from state: NavigationState, on event: NavigationEvent) -> NavigationState? {
        switch (state, event) {
        case (_, .reset): return .idle
        case (.idle, .beginSearch), (.routePreview, .beginSearch), (.ended, .beginSearch),
             (.arrived, .beginSearch), (.offline, .beginSearch), (.searching, .beginSearch):
            return .searching
        case (.searching, .cancelSearch): return .idle
        case (.searching, .routesReady): return .routePreview
        case (.searching, .routingFailed(let offline)): return offline ? .offline : .idle
        case (.routePreview, .start): return .navigating
        case (.routePreview, .end): return .idle
        case (.navigating, .leftRoute): return .offRoute
        case (.offRoute, .rejoinedRoute): return .navigating
        case (.offRoute, .rerouteRequested), (.navigating, .rerouteRequested): return .recalculating
        case (.recalculating, .rerouteSucceeded): return .navigating
        case (.recalculating, .rerouteFailed(let offline)): return offline ? .offline : .offRoute
        case (.offline, .rerouteRequested): return .recalculating
        case (.offline, .rejoinedRoute): return .navigating
        case (.navigating, .gpsLost), (.offRoute, .gpsLost), (.recalculating, .gpsLost): return .gpsUnavailable
        case (.gpsUnavailable, .gpsRestored): return .navigating
        case (.navigating, .arrived), (.offRoute, .arrived), (.gpsUnavailable, .arrived): return .arrived
        case (.navigating, .end), (.offRoute, .end), (.recalculating, .end),
             (.gpsUnavailable, .end), (.offline, .end), (.arrived, .end):
            return .ended
        case (.ended, .start): return nil
        default: return nil
        }
    }

    @discardableResult
    public mutating func handle(_ event: NavigationEvent) -> Bool {
        guard let next = Self.next(from: state, on: event) else { return false }
        state = next
        history.append(next)
        if history.count > 64 { history.removeFirst(history.count - 64) }
        return true
    }
}

// MARK: - Route model

public enum ManeuverKind: String, Codable, Sendable {
    case depart, straight, slightLeft, left, sharpLeft, slightRight, right, sharpRight
    case uTurn, merge, rampLeft, rampRight, roundabout, ferry, arrive, other
}

/// One instruction from a routing provider. `instruction` is the verified text
/// produced by the routing engine and is never rewritten by the language model.
public struct RouteStep: Codable, Sendable, Equatable {
    public var instruction: String
    public var maneuver: ManeuverKind
    public var distanceMeters: Double
    /// Distance along the full route at which this step's maneuver happens.
    public var maneuverDistanceAlong: Double

    public init(instruction: String, maneuver: ManeuverKind, distanceMeters: Double, maneuverDistanceAlong: Double) {
        self.instruction = instruction
        self.maneuver = maneuver
        self.distanceMeters = distanceMeters
        self.maneuverDistanceAlong = maneuverDistanceAlong
    }
}

public struct LocationFix: Sendable, Equatable {
    public var coordinate: GeoPoint
    /// Horizontal accuracy radius in meters. Negative means invalid.
    public var horizontalAccuracy: Double
    /// Course over ground in degrees; negative when unknown.
    public var course: Double
    /// Speed in m/s; negative when unknown.
    public var speed: Double
    public var timestamp: Date

    public init(coordinate: GeoPoint, horizontalAccuracy: Double, course: Double = -1, speed: Double = -1, timestamp: Date = Date()) {
        self.coordinate = coordinate
        self.horizontalAccuracy = horizontalAccuracy
        self.course = course
        self.speed = speed
        self.timestamp = timestamp
    }
}

public enum GPSQuality: String, Sendable {
    case unavailable, poor, fair, good, excellent

    public init(accuracy: Double) {
        if accuracy < 0 || !accuracy.isFinite { self = .unavailable }
        else if accuracy <= 10 { self = .excellent }
        else if accuracy <= 25 { self = .good }
        else if accuracy <= 65 { self = .fair }
        else { self = .poor }
    }
}

public struct RouteProgress: Sendable, Equatable {
    public var matchedCoordinate: GeoPoint
    public var distanceAlong: Double
    public var distanceRemaining: Double
    public var timeRemaining: TimeInterval
    public var fractionComplete: Double
    public var currentStepIndex: Int
    public var distanceToNextManeuver: Double
    public var crossTrackDistance: Double
    public var isOffRoute: Bool
    public var hasArrived: Bool
    public var gpsQuality: GPSQuality
    /// Heading the map should use (snapped road bearing when matched, else GPS course).
    public var displayHeading: Double?
}

/// Map matching and progress tracking along a route provided by a routing engine.
public struct RouteTracker: Sendable {
    public let polyline: Polyline
    public let steps: [RouteStep]
    public let expectedTravelTime: TimeInterval

    public var offRouteThresholdMeters: Double = 40
    public var requiredOffRouteFixes = 3
    public var arrivalRadiusMeters: Double = 25

    private var lastDistanceAlong: Double = 0
    private var consecutiveOffRoute = 0

    public init(polyline: Polyline, steps: [RouteStep], expectedTravelTime: TimeInterval) {
        self.polyline = polyline
        self.steps = steps.sorted { $0.maneuverDistanceAlong < $1.maneuverDistanceAlong }
        self.expectedTravelTime = expectedTravelTime
    }

    public mutating func update(with fix: LocationFix) -> RouteProgress? {
        let quality = GPSQuality(accuracy: fix.horizontalAccuracy)
        guard quality != .unavailable, fix.coordinate.isValid, polyline.points.count >= 2 else { return nil }

        // Search near the last matched position first (prevents jumping to a
        // parallel part of the route), and fall back to the whole route.
        let window = (lastDistanceAlong - 150)...(lastDistanceAlong + 1500)
        let usableCourse = fix.speed > 2 ? fix.course : -1
        var projection = polyline.project(fix.coordinate, course: usableCourse, window: window)
        if projection == nil || projection!.crossTrackDistance > offRouteThresholdMeters * 2 {
            if let global = polyline.project(fix.coordinate, course: usableCourse),
               global.crossTrackDistance < (projection?.crossTrackDistance ?? .infinity) {
                projection = global
            }
        }
        guard let p = projection else { return nil }

        let threshold = max(offRouteThresholdMeters, min(fix.horizontalAccuracy, 100) * 1.5)
        let lateralOff = p.crossTrackDistance > threshold
        let headingOff = usableCourse >= 0 && Geo.headingDifference(usableCourse, p.segmentBearing) > 120 && fix.speed > 5
        if (lateralOff || headingOff) && quality != .poor {
            consecutiveOffRoute += 1
        } else if !lateralOff {
            consecutiveOffRoute = 0
        }
        let offRoute = consecutiveOffRoute >= requiredOffRouteFixes

        if !offRoute { lastDistanceAlong = p.distanceAlong }
        let along = offRoute ? lastDistanceAlong : p.distanceAlong
        let remaining = max(0, polyline.length - along)
        let fraction = polyline.length > 0 ? min(1, along / polyline.length) : 1
        let timeRemaining = expectedTravelTime * (1 - fraction)

        var stepIndex = steps.count
        for (i, s) in steps.enumerated() where s.maneuverDistanceAlong > along + 1 {
            stepIndex = i
            break
        }
        let nextManeuverDistance: Double
        if stepIndex < steps.count {
            nextManeuverDistance = steps[stepIndex].maneuverDistanceAlong - along
        } else {
            nextManeuverDistance = remaining
        }

        let destination = polyline.points.last!
        let arrived = !offRoute && (remaining <= arrivalRadiusMeters
            || Geo.distance(fix.coordinate, destination) <= arrivalRadiusMeters)

        return RouteProgress(
            matchedCoordinate: p.coordinate,
            distanceAlong: along,
            distanceRemaining: remaining,
            timeRemaining: timeRemaining,
            fractionComplete: fraction,
            currentStepIndex: min(stepIndex, max(steps.count - 1, 0)),
            distanceToNextManeuver: max(0, nextManeuverDistance),
            crossTrackDistance: p.crossTrackDistance,
            isOffRoute: offRoute,
            hasArrived: arrived,
            gpsQuality: quality,
            displayHeading: offRoute ? (fix.course >= 0 ? fix.course : nil) : p.segmentBearing
        )
    }
}
