import Foundation

public enum DistanceUnits: String, Codable, Sendable, CaseIterable {
    case imperial, metric
}

/// Deterministic spoken-distance formatting for navigation prompts.
public enum SpokenDistance {
    public static func format(meters: Double, units: DistanceUnits) -> String {
        let m = max(0, meters)
        switch units {
        case .imperial:
            let feet = m * 3.28084
            let miles = m / 1609.344
            if feet < 1000 {
                let step: Double = feet < 300 ? 50 : 100
                let rounded = max(step, (feet / step).rounded() * step)
                return "\(Int(rounded)) feet"
            }
            if miles < 0.35 { return "a quarter mile" }
            if miles < 0.65 { return "half a mile" }
            if miles < 0.9 { return "three quarters of a mile" }
            if miles < 1.25 { return "1 mile" }
            if miles < 10 {
                let r = (miles * 2).rounded() / 2
                return r == r.rounded() ? "\(Int(r)) miles" : String(format: "%.1f miles", r)
            }
            return "\(Int(miles.rounded())) miles"
        case .metric:
            if m < 1000 {
                let step: Double = m < 200 ? 25 : 50
                let rounded = max(step, (m / step).rounded() * step)
                return "\(Int(rounded)) meters"
            }
            let km = m / 1000
            if km < 10 {
                let r = (km * 2).rounded() / 2
                return r == r.rounded() ? (r == 1 ? "1 kilometer" : "\(Int(r)) kilometers") : String(format: "%.1f kilometers", r)
            }
            return "\(Int(km.rounded())) kilometers"
        }
    }
}

public enum AnnouncementStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case standard, friendly, professional, cinematic, minimal, detailed, silent
    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized }
}

public enum AnnouncementStage: Int, Codable, Sendable, Comparable {
    case early = 0, prepare = 1, now = 2
    public static func < (a: AnnouncementStage, b: AnnouncementStage) -> Bool { a.rawValue < b.rawValue }
}

/// A navigation prompt. `core` is built only from verified routing data and the
/// deterministic distance formatter. Styles may add `prefix`/`suffix` flavor text
/// but never edit `core`.
public struct NavigationAnnouncement: Equatable, Sendable {
    public var core: String
    public var prefix: String?
    public var suffix: String?
    public var stage: AnnouncementStage
    public var stepIndex: Int

    public var spokenText: String {
        [prefix, core, suffix].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

public struct AnnouncementPlanner: Sendable {
    public var style: AnnouncementStyle
    public var units: DistanceUnits
    public var customPhrases: CustomPhrases
    private var spoken: [Int: AnnouncementStage] = [:]

    public struct CustomPhrases: Codable, Sendable, Equatable {
        public var start: String
        public var arrival: String
        public var approaching: String
        public init(start: String = "Your adventure begins now.",
                    arrival: String = "We've arrived at your destination.",
                    approaching: String = "Your destination is getting closer.") {
            self.start = start
            self.arrival = arrival
            self.approaching = approaching
        }
    }

    public init(style: AnnouncementStyle = .standard, units: DistanceUnits = .imperial, customPhrases: CustomPhrases = .init()) {
        self.style = style
        self.units = units
        self.customPhrases = customPhrases
    }

    /// Distance thresholds scale with speed so drivers get similar warning time.
    public static func thresholds(speed: Double) -> (early: Double, prepare: Double, now: Double) {
        let v = max(speed, 8) // assume at least ~18 mph
        let early = min(3200, max(500, v * 60))
        let prepare = min(800, max(150, v * 18))
        let now = min(120, max(30, v * 5))
        return (early, prepare, now)
    }

    public static func lowercasedFirst(_ s: String) -> String {
        guard let f = s.first else { return s }
        // Keep the original casing for words like "I-95" or "US 101".
        if s.count > 1, let second = s.dropFirst().first, second.isUppercase || second.isNumber || second == "-" { return s }
        return f.lowercased() + s.dropFirst()
    }

    public static func coreText(instruction: String, distance: Double?, units: DistanceUnits) -> String {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = trimmed.hasSuffix(".") ? String(trimmed.dropLast()) : trimmed
        guard let d = distance else { return sentence + "." }
        return "In \(SpokenDistance.format(meters: d, units: units)), \(lowercasedFirst(sentence))."
    }

    /// Returns the next announcement due for the current progress, or nil.
    public mutating func announcement(for progress: RouteProgress, steps: [RouteStep], speed: Double) -> NavigationAnnouncement? {
        guard style != .silent, !progress.isOffRoute, progress.currentStepIndex < steps.count else { return nil }
        let index = progress.currentStepIndex
        let step = steps[index]
        let d = progress.distanceToNextManeuver
        let t = Self.thresholds(speed: speed)
        let stage: AnnouncementStage
        if d <= t.now { stage = .now }
        else if d <= t.prepare { stage = .prepare }
        else if d <= t.early && step.distanceMeters > t.prepare * 1.5 { stage = .early }
        else { return nil }
        if style == .minimal && stage == .early { return nil }
        if let done = spoken[index], done >= stage { return nil }
        spoken[index] = stage

        let core = stage == .now
            ? Self.coreText(instruction: step.instruction, distance: nil, units: units)
            : Self.coreText(instruction: step.instruction, distance: d, units: units)
        var a = NavigationAnnouncement(core: core, prefix: nil, suffix: nil, stage: stage, stepIndex: index)
        decorate(&a, step: step, isFinal: step.maneuver == .arrive)
        return a
    }

    public func startAnnouncement(firstInstruction: String?) -> NavigationAnnouncement {
        let core = firstInstruction.map { Self.coreText(instruction: $0, distance: nil, units: units) } ?? ""
        var a = NavigationAnnouncement(core: core, prefix: nil, suffix: nil, stage: .now, stepIndex: 0)
        if style != .minimal && style != .silent { a.prefix = customPhrases.start }
        return a
    }

    public func arrivalAnnouncement() -> NavigationAnnouncement {
        NavigationAnnouncement(core: customPhrases.arrival, prefix: nil, suffix: nil, stage: .now, stepIndex: -1)
    }

    private func decorate(_ a: inout NavigationAnnouncement, step: RouteStep, isFinal: Bool) {
        switch style {
        case .standard, .minimal, .silent, .professional:
            break
        case .friendly:
            if a.stage == .early { a.suffix = "No rush, I'll remind you again." }
        case .cinematic:
            if a.stage == .early { a.prefix = "Next chapter of the journey." }
            if isFinal && a.stage != .now { a.suffix = customPhrases.approaching }
        case .detailed:
            if a.stage != .now {
                a.suffix = "That step continues for \(SpokenDistance.format(meters: step.distanceMeters, units: units))."
            }
        }
    }
}

/// Applies user pronunciation corrections to text sent to a speech engine.
/// Display text is left unchanged.
public struct PronunciationDictionary: Codable, Sendable, Equatable {
    public var entries: [String: String]
    public init(entries: [String: String] = [:]) { self.entries = entries }

    public func apply(to text: String) -> String {
        var out = text
        for (written, spoken) in entries.sorted(by: { $0.key.count > $1.key.count }) where !written.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: written)
            guard let re = try? NSRegularExpression(pattern: "\\b\(escaped)\\b", options: [.caseInsensitive]) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: spoken))
        }
        return out
    }
}
