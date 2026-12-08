import Foundation
import MapKit
import Observation
import ZMFCore

enum TransportChoice: String, CaseIterable, Identifiable {
    case automobile, walking, transit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automobile: return "Drive"
        case .walking: return "Walk"
        case .transit: return "Transit"
        }
    }
    var symbol: String {
        switch self {
        case .automobile: return "car.fill"
        case .walking: return "figure.walk"
        case .transit: return "tram.fill"
        }
    }
    var mkType: MKDirectionsTransportType {
        switch self {
        case .automobile: return .automobile
        case .walking: return .walking
        case .transit: return .transit
        }
    }
}

/// Converts MapKit routes into ZMFCore geometry and verified step instructions.
enum RouteConverter {
    static func polyline(_ route: MKRoute) -> Polyline {
        let poly = route.polyline
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: poly.pointCount)
        poly.getCoordinates(&coords, range: NSRange(location: 0, length: poly.pointCount))
        return Polyline(coords.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude) })
    }

    static func maneuver(for text: String, isLast: Bool) -> ManeuverKind {
        let t = text.lowercased()
        if isLast || t.contains("destination") || t.hasPrefix("arrive") { return .arrive }
        if t.contains("u-turn") || t.contains("make a u") { return .uTurn }
        if t.contains("roundabout") || t.contains("traffic circle") { return .roundabout }
        if t.contains("ferry") { return .ferry }
        if t.contains("exit") || t.contains("ramp") { return t.contains("left") ? .rampLeft : .rampRight }
        if t.contains("merge") { return .merge }
        if t.contains("sharp left") { return .sharpLeft }
        if t.contains("sharp right") { return .sharpRight }
        if t.contains("slight left") || t.contains("bear left") || t.contains("keep left") { return .slightLeft }
        if t.contains("slight right") || t.contains("bear right") || t.contains("keep right") { return .slightRight }
        if t.contains("left") { return .left }
        if t.contains("right") { return .right }
        if t.contains("continue") || t.contains("straight") { return .straight }
        return .other
    }

    static func steps(_ route: MKRoute, polyline: Polyline) -> [RouteStep] {
        var along = 0.0
        var out: [RouteStep] = []
        let valid = route.steps.filter { !$0.instructions.trimmingCharacters(in: .whitespaces).isEmpty || $0.distance > 0 }
        for (i, s) in valid.enumerated() {
            let text = s.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                out.append(RouteStep(instruction: text, maneuver: maneuver(for: text, isLast: i == valid.count - 1),
                                     distanceMeters: s.distance, maneuverDistanceAlong: min(along, polyline.length)))
            }
            along += s.distance
        }
        // Scale to the drawn geometry so step positions line up with map matching.
        if along > 0, polyline.length > 0 {
            let k = polyline.length / along
            out = out.map { var s = $0; s.maneuverDistanceAlong *= k; return s }
        }
        return out
    }
}

@MainActor
@Observable
final class NavigationSession {
    private(set) var machine = NavigationStateMachine()
    var state: NavigationState { machine.state }

    var transport: TransportChoice = .automobile
    private(set) var destination: MKMapItem?
    private(set) var routes: [MKRoute] = []
    var selectedRouteIndex = 0
    private(set) var activeRoute: MKRoute?
    private(set) var steps: [RouteStep] = []
    private(set) var progress: RouteProgress?
    private(set) var transitETA: MKDirections.ETAResponse?
    private(set) var errorMessage: String?
    private(set) var lastSpoken: String?
    private(set) var arrivalDate: Date?

    @ObservationIgnored private var tracker: RouteTracker?
    @ObservationIgnored private var planner = AnnouncementPlanner()
    @ObservationIgnored private var lastFixDate = Date.distantPast
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var rerouteTask: Task<Void, Never>?

    @ObservationIgnored let location: LocationService
    @ObservationIgnored let audio: AudioCoordinator
    @ObservationIgnored let renderer: SpeechRenderer
    @ObservationIgnored let settings: AppSettings

    init(location: LocationService, audio: AudioCoordinator, renderer: SpeechRenderer, settings: AppSettings) {
        self.location = location
        self.audio = audio
        self.renderer = renderer
        self.settings = settings
    }

    var isGuiding: Bool { state.isGuidanceActive }
    var currentStep: RouteStep? {
        guard let p = progress, p.currentStepIndex < steps.count else { return steps.first }
        return steps[p.currentStepIndex]
    }

    // MARK: Planning

    func planRoutes(to item: MKMapItem) async {
        destination = item
        errorMessage = nil
        routes = []
        transitETA = nil
        machine.handle(.beginSearch)
        guard settings.allowNetwork else {
            errorMessage = "Network access is turned off in Privacy settings, so MapKit can't calculate a route."
            machine.handle(.routingFailed(offline: true))
            return
        }
        let request = MKDirections.Request()
        request.source = MKMapItem.forCurrentLocation()
        request.destination = item
        request.transportType = transport.mkType
        request.requestsAlternateRoutes = true
        if transport == .automobile {
            request.tollPreference = settings.avoidTolls ? .avoid : .any
            request.highwayPreference = settings.avoidHighways ? .avoid : .any
        }
        if transport == .transit {
            // MapKit offers transit ETAs but not step-by-step transit directions.
            do {
                transitETA = try await MKDirections(request: request).calculateETA()
                errorMessage = "Transit: ETA from MapKit. Open Apple Maps for full transit directions."
                machine.handle(.routingFailed(offline: false))
            } catch {
                errorMessage = "Transit information unavailable here."
                machine.handle(.routingFailed(offline: Self.isOffline(error)))
            }
            return
        }
        do {
            let response = try await MKDirections(request: request).calculate()
            routes = response.routes
            selectedRouteIndex = 0
            if routes.isEmpty {
                errorMessage = "No route found."
                machine.handle(.routingFailed(offline: false))
            } else {
                machine.handle(.routesReady)
            }
        } catch {
            errorMessage = Self.isOffline(error) ? "Offline: routing needs an internet connection. No route was invented." : "Routing failed: \(error.localizedDescription)"
            machine.handle(.routingFailed(offline: Self.isOffline(error)))
        }
    }

    static func isOffline(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return true }
        if ns.domain == MKError.errorDomain, ns.code == Int(MKError.Code.serverFailure.rawValue) || ns.code == Int(MKError.Code.loadingThrottled.rawValue) { return true }
        return false
    }

    func cancelPreview() {
        routes = []
        destination = nil
        errorMessage = nil
        if state == .routePreview { machine.handle(.end) } else if state == .searching { machine.handle(.cancelSearch) }
        if state == .offline || state == .ended || state == .arrived { machine.handle(.reset) }
    }

    // MARK: Guidance

    func start() {
        guard state == .routePreview, routes.indices.contains(selectedRouteIndex) else { return }
        let route = routes[selectedRouteIndex]
        activate(route)
        machine.handle(.start)
        location.beginNavigationMode()
        location.onUpdate = { [weak self] l in self?.handle(l) }
        planner = AnnouncementPlanner(style: settings.announcementStyle, units: settings.units, customPhrases: settings.customPhrases)
        speak(planner.startAnnouncement(firstInstruction: steps.first?.instruction))
        prewarmPrompts()
        startWatchdog()
    }

    private func activate(_ route: MKRoute) {
        activeRoute = route
        let line = RouteConverter.polyline(route)
        steps = RouteConverter.steps(route, polyline: line)
        tracker = RouteTracker(polyline: line, steps: steps, expectedTravelTime: route.expectedTravelTime)
        arrivalDate = Date().addingTimeInterval(route.expectedTravelTime)
        progress = nil
    }

    func end() {
        machine.handle(.end)
        watchdog?.cancel()
        rerouteTask?.cancel()
        location.onUpdate = nil
        location.endNavigationMode()
        tracker = nil
        progress = nil
        activeRoute = nil
        steps = []
        routes = []
        machine.handle(.reset)
    }

    private func handle(_ l: CLLocation) {
        guard isGuiding || state == .offline else { return }
        lastFixDate = Date()
        if state == .gpsUnavailable, l.horizontalAccuracy >= 0 { machine.handle(.gpsRestored) }
        guard var t = tracker, let p = t.update(with: LocationService.fix(from: l)) else { return }
        tracker = t
        progress = p
        arrivalDate = Date().addingTimeInterval(p.timeRemaining)

        if p.hasArrived {
            machine.handle(.arrived)
            speak(planner.arrivalAnnouncement())
            watchdog?.cancel()
            location.onUpdate = nil
            location.endNavigationMode()
            return
        }
        if p.isOffRoute {
            if state == .navigating { machine.handle(.leftRoute) }
            if state == .offRoute || state == .offline { reroute(from: l) }
            return
        }
        if state == .offRoute || state == .offline { machine.handle(.rejoinedRoute) }
        if let a = planner.announcement(for: p, steps: steps, speed: max(l.speed, 0)) { speak(a) }
    }

    private func reroute(from l: CLLocation) {
        guard rerouteTask == nil, let dest = destination else { return }
        guard settings.allowNetwork else { if state != .offline { machine.handle(.rerouteRequested); machine.handle(.rerouteFailed(offline: true)) }; return }
        machine.handle(.rerouteRequested)
        speakText("Recalculating.")
        rerouteTask = Task { [weak self] in
            guard let self else { return }
            defer { self.rerouteTask = nil }
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: l.coordinate))
            request.destination = dest
            request.transportType = self.transport.mkType
            if self.transport == .automobile {
                request.tollPreference = self.settings.avoidTolls ? .avoid : .any
                request.highwayPreference = self.settings.avoidHighways ? .avoid : .any
            }
            do {
                let response = try await MKDirections(request: request).calculate()
                guard let route = response.routes.first else { throw MKError(.directionsNotFound) }
                self.activate(route)
                self.planner = AnnouncementPlanner(style: self.settings.announcementStyle, units: self.settings.units, customPhrases: self.settings.customPhrases)
                self.machine.handle(.rerouteSucceeded)
                if let first = self.steps.dropFirst().first { self.speakText(AnnouncementPlanner.coreText(instruction: first.instruction, distance: nil, units: self.settings.units)) }
            } catch {
                self.machine.handle(.rerouteFailed(offline: Self.isOffline(error)))
                self.errorMessage = Self.isOffline(error) ? "Offline — keep following the last route or open Apple Maps." : "Couldn't find a new route."
                try? await Task.sleep(for: .seconds(15)) // back off before trying again
            }
        }
    }

    private func startWatchdog() {
        watchdog?.cancel()
        lastFixDate = Date()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                if self.isGuiding, self.state != .gpsUnavailable, Date().timeIntervalSince(self.lastFixDate) > 12 {
                    self.machine.handle(.gpsLost)
                    self.speakText("GPS signal lost.")
                }
            }
        }
    }

    func openInAppleMaps() {
        guard let d = destination else { return }
        let mode: String
        switch transport {
        case .automobile: mode = MKLaunchOptionsDirectionsModeDriving
        case .walking: mode = MKLaunchOptionsDirectionsModeWalking
        case .transit: mode = MKLaunchOptionsDirectionsModeTransit
        }
        d.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: mode])
    }

    // MARK: Voice

    private func speak(_ a: NavigationAnnouncement) {
        let text = a.spokenText
        guard !text.isEmpty else { return }
        speakText(text)
    }

    /// Deterministic prompt text → selected navigation voice. Falls back to the system
    /// voice if the custom voice can't render in time, so guidance is never silent.
    func speakText(_ text: String) {
        guard settings.announcementStyle != .silent else { return }
        lastSpoken = text
        let spoken = settings.pronunciation.apply(to: text)
        let voice = renderer.selection(for: settings.navigationVoiceID)
        let volume = Float(settings.navigationVolume)
        switch voice.engine {
        case .system, .personalVoice:
            audio.speakPrompt(spoken, voiceIdentifier: voice.systemIdentifier, rate: settings.speechRate, volume: volume)
        case .pocketTTS:
            let rate = settings.speechRate
            let renderer = self.renderer
            Task {
                do {
                    let url = try await withTimeout(seconds: 4) {
                        try await renderer.renderCached(spoken, voice: voice, usage: .navigation, rate: rate)
                    }
                    self.audio.playPrompt(url: url, volume: volume)
                } catch {
                    self.audio.speakPrompt(spoken, voiceIdentifier: nil, rate: rate, volume: volume)
                }
            }
        }
    }

    /// Pre-renders the "now" prompts for each maneuver with a custom voice.
    private func prewarmPrompts() {
        let voice = renderer.selection(for: settings.navigationVoiceID)
        guard voice.engine == .pocketTTS else { return }
        let texts = steps.map { settings.pronunciation.apply(to: AnnouncementPlanner.coreText(instruction: $0.instruction, distance: nil, units: settings.units)) }
            + [settings.customPhrases.arrival, "Recalculating."]
        Task(priority: .utility) {
            for t in texts.prefix(40) {
                if Task.isCancelled { return }
                _ = try? await self.renderer.renderCached(t, voice: voice, usage: .navigation, rate: self.settings.speechRate)
            }
        }
    }

    func previewVoice() {
        speakText(AnnouncementPlanner.coreText(instruction: "Turn right onto Main Street", distance: 152.4, units: settings.units))
    }
}

struct TimeoutError: Error {}

func withTimeout<T: Sendable>(seconds: Double, _ op: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await op() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw TimeoutError()
        }
        guard let first = try await group.next() else { throw TimeoutError() }
        group.cancelAll()
        return first
    }
}
