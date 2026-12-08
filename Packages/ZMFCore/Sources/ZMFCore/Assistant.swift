import Foundation

/// Structured tool calls the assistant can make. Prices, routes and maneuvers come
/// from these tools, never from the language model's own text.
public enum AssistantCommand: Equatable, Sendable {
    case navigate(destination: String)
    case travelSearch(destination: String, mode: TravelSearchMode, budget: Double?)
    case adventure(budget: Double?)
    case playStation(query: String)
    case createPodcast(topic: String)
    case readNextChapter
    case switchNavigationVoice(profile: String)
    case findAlongRoute(category: String)
    case stopAudio
    case endNavigation
    /// Anything else goes to the local language model as conversation.
    case conversation(String)
}

public enum CommandParser {
    static func capture(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { i in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        }
    }

    static func budget(in text: String) -> Double? {
        guard let g = capture(#"\$\s?(\d+(?:\.\d{1,2})?)|(\d+(?:\.\d{1,2})?)\s*(?:dollars|bucks)"#, text) else { return nil }
        return Double(g.first { !$0.isEmpty } ?? "")
    }

    public static func parse(_ utterance: String) -> AssistantCommand {
        let t = utterance.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?")))
        let lower = t.lowercased()

        if lower.range(of: #"^(stop|pause) (the )?(music|radio|audio|playback|podcast)"#, options: .regularExpression) != nil { return .stopAudio }
        if lower.range(of: #"^(end|stop|cancel) (the )?(navigation|route|directions)"#, options: .regularExpression) != nil { return .endNavigation }

        if let g = capture(#"(cheapest|fastest|quickest|best|balanced|car[- ]free|overnight|last[- ]minute|luxury)?\s*way (?:to get )?to (.+)$"#, t),
           g.count == 2, !g[1].isEmpty {
            let mode: TravelSearchMode
            switch g[0].lowercased() {
            case "cheapest": mode = .cheapest
            case "fastest", "quickest": mode = .fastest
            case "car-free", "car free": mode = .carFree
            case "overnight": mode = .overnight
            case "last-minute", "last minute": mode = .lastMinute
            case "luxury": mode = .luxuryForLess
            default: mode = .smartBalance
            }
            return .travelSearch(destination: g[1], mode: mode, budget: budget(in: t))
        }
        if lower.contains("somewhere") || lower.contains("mystery") || lower.contains("adventure") && lower.contains("budget") {
            return .adventure(budget: budget(in: t))
        }
        if let g = capture(#"(?:find|show|where(?:'s| is)) (?:me )?(?:a |an |the )?(?:nearest |closest )?(rest stop|gas station|charging station|ev charger|coffee|restaurant|food|parking|hotel|hospital|pharmacy)s?(?: along| on| near)?"#, t) {
            return .findAlongRoute(category: g[0].lowercased())
        }
        if let g = capture(#"^(?:navigate|take me|drive|directions|go) (?:me )?(?:to|home|work)?\s*(.*)$"#, t) {
            var dest = g[0]
            if dest.isEmpty {
                if lower.contains("home") { dest = "Home" } else if lower.contains("work") { dest = "Work" }
            }
            if !dest.isEmpty { return .navigate(destination: dest) }
        }
        if let g = capture(#"(?:play|start|tune (?:in )?to|put on) (?:my )?(?:favorite )?(?:radio )?(?:station )?(.*?)(?: station| radio)?$"#, t),
           lower.contains("station") || lower.contains("radio") || lower.contains("zmf") || lower.contains("fm") {
            let filler: Set<String> = ["station", "radio", "my", "favorite", "favourite", "the"]
            let words = g[0].split(separator: " ").filter { !filler.contains($0.lowercased()) }
            return .playStation(query: words.isEmpty ? "favorite" : words.joined(separator: " "))
        }
        if let g = capture(#"(?:create|make|generate) (?:a |an )?podcast (?:about|on) (.+)$"#, t) {
            return .createPodcast(topic: g[0])
        }
        if lower.contains("next chapter") || lower.range(of: #"(continue|resume) (my )?(audiobook|book)"#, options: .regularExpression) != nil {
            return .readNextChapter
        }
        if let g = capture(#"switch (?:the )?navigation (?:voice )?to (.+?)(?:'s)?(?: voice)?$"#, t) {
            let who = g[0].lowercased()
            return .switchNavigationVoice(profile: (who == "my own" || who == "my" || who == "me" || who == "mine") ? "self" : g[0])
        }
        return .conversation(t)
    }
}

// MARK: - Resource management

public enum ProcessingPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case eco, balanced, studio, travel
    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized + " Mode" }
    public var summary: String {
        switch self {
        case .eco: return "Minimize battery use. Generation only while charging."
        case .balanced: return "Balance performance and device temperature."
        case .studio: return "Prioritize offline audio rendering when resources allow."
        case .travel: return "Prioritize GPS, navigation and pre-rendered entertainment."
        }
    }
}

public enum ThermalLevel: Int, Codable, Sendable, Comparable {
    case nominal, fair, serious, critical
    public static func < (a: ThermalLevel, b: ThermalLevel) -> Bool { a.rawValue < b.rawValue }
}

public struct DeviceConditions: Sendable, Equatable {
    public var thermal: ThermalLevel
    public var batteryLevel: Double   // 0…1, negative if unknown
    public var isCharging: Bool
    public var lowPowerMode: Bool
    public var isNavigating: Bool
    public var availableMemoryMB: Double
    public var freeStorageMB: Double

    public init(thermal: ThermalLevel = .nominal, batteryLevel: Double = 1, isCharging: Bool = false, lowPowerMode: Bool = false,
                isNavigating: Bool = false, availableMemoryMB: Double = 4000, freeStorageMB: Double = 10_000) {
        self.thermal = thermal
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
        self.lowPowerMode = lowPowerMode
        self.isNavigating = isNavigating
        self.availableMemoryMB = availableMemoryMB
        self.freeStorageMB = freeStorageMB
    }
}

public enum WorkloadKind: String, Sendable {
    case languageModel, speechSynthesis, voiceCloning, musicRendering, transcription
    /// Rough peak resident memory needed, used for admission control.
    public var memoryMB: Double {
        switch self {
        case .languageModel: return 1200
        case .speechSynthesis: return 900
        case .voiceCloning: return 1000
        case .musicRendering: return 250
        case .transcription: return 300
        }
    }
}

public struct ResourceDecision: Equatable, Sendable {
    public var allowed: Bool
    public var reason: String?
    /// Suggested pause between work units, letting navigation and the UI breathe.
    public var throttleSeconds: Double
}

public enum ResourcePolicy {
    public static func decide(_ w: WorkloadKind, preset: ProcessingPreset, conditions c: DeviceConditions,
                              activeLargeModels: Int = 0) -> ResourceDecision {
        if c.thermal == .critical { return .init(allowed: false, reason: "Device is too hot. Generation paused.", throttleSeconds: 0) }
        if c.freeStorageMB < 200 { return .init(allowed: false, reason: "Less than 200 MB of storage free.", throttleSeconds: 0) }
        if c.availableMemoryMB > 0 && c.availableMemoryMB < w.memoryMB * 1.2 {
            return .init(allowed: false, reason: "Not enough free memory for this model right now.", throttleSeconds: 0)
        }
        let large = w == .languageModel || w == .speechSynthesis || w == .voiceCloning
        if large && activeLargeModels >= 1 {
            return .init(allowed: false, reason: "Another large model is running. Jobs run one at a time.", throttleSeconds: 0)
        }
        if c.isNavigating && (w == .voiceCloning || w == .musicRendering) && preset != .studio {
            return .init(allowed: false, reason: "Paused while navigating to keep guidance responsive.", throttleSeconds: 0)
        }
        let lowBattery = c.batteryLevel >= 0 && c.batteryLevel < 0.2 && !c.isCharging
        switch preset {
        case .eco:
            if !c.isCharging && w != .speechSynthesis { return .init(allowed: false, reason: "Eco Mode generates only while charging.", throttleSeconds: 0) }
            return .init(allowed: true, reason: nil, throttleSeconds: 2)
        case .balanced:
            if lowBattery || c.lowPowerMode { return .init(allowed: w == .speechSynthesis, reason: "Low battery: only speech synthesis runs.", throttleSeconds: 3) }
            return .init(allowed: true, reason: nil, throttleSeconds: c.thermal >= .serious ? 4 : (c.thermal == .fair ? 1 : 0.2))
        case .studio:
            if c.thermal >= .serious { return .init(allowed: true, reason: "Throttled: device is warm.", throttleSeconds: 5) }
            return .init(allowed: true, reason: nil, throttleSeconds: 0)
        case .travel:
            if c.isNavigating && w == .languageModel && c.thermal >= .fair {
                return .init(allowed: false, reason: "Travel Mode: navigation has priority while the device is warm.", throttleSeconds: 0)
            }
            return .init(allowed: !lowBattery || w == .speechSynthesis, reason: lowBattery ? "Low battery." : nil,
                         throttleSeconds: c.isNavigating ? 2 : 0.5)
        }
    }
}
