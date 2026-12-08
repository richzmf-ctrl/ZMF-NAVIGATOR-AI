import Foundation

// MARK: - Voice performance engine
//
// Every speech engine advertises what it can really do. A requested performance
// is resolved to an honest rendering: native support, a clearly labeled
// substitute, a real recording, or "unavailable". Lowering the volume of normal
// speech is never presented as a whisper.

public enum PerformanceStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case conversation, narration, excitement, comedy, softSpeaking, gentleConversation
    case whispering, asmrRoleplay, dramatic, characterDialogue, singing

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .conversation: return "Normal conversation"
        case .narration: return "Narration"
        case .excitement: return "Excitement"
        case .comedy: return "Comedy"
        case .softSpeaking: return "Soft speaking"
        case .gentleConversation: return "Gentle conversation"
        case .whispering: return "Whispering"
        case .asmrRoleplay: return "ASMR role-play"
        case .dramatic: return "Dramatic performance"
        case .characterDialogue: return "Character dialogue"
        case .singing: return "Singing"
        }
    }

    /// Reference-style key whose conditioning best matches this performance, in
    /// order of preference. Multi-Emotion profiles store one conditioning per key.
    public var preferredConditioningKeys: [String] {
        switch self {
        case .conversation, .characterDialogue: return ["default", "calm"]
        case .narration: return ["calm", "default"]
        case .excitement, .comedy: return ["energetic", "expressive", "default"]
        case .softSpeaking, .gentleConversation, .asmrRoleplay: return ["soft", "calm", "default"]
        case .whispering: return ["whisper"]
        case .dramatic: return ["expressive", "serious", "default"]
        case .singing: return ["singing"]
        }
    }

    /// Rendering hints applied by the text-to-speech layer (rate is relative).
    public var prosody: Prosody {
        switch self {
        case .conversation, .characterDialogue: return Prosody(rate: 1.0, gainDB: 0, pauseScale: 1.0)
        case .narration: return Prosody(rate: 0.95, gainDB: 0, pauseScale: 1.2)
        case .excitement: return Prosody(rate: 1.08, gainDB: 1, pauseScale: 0.85)
        case .comedy: return Prosody(rate: 1.04, gainDB: 0, pauseScale: 1.1)
        case .softSpeaking, .gentleConversation: return Prosody(rate: 0.88, gainDB: -6, pauseScale: 1.4)
        case .asmrRoleplay: return Prosody(rate: 0.85, gainDB: -6, pauseScale: 1.6)
        case .whispering: return Prosody(rate: 0.85, gainDB: -8, pauseScale: 1.6)
        case .dramatic: return Prosody(rate: 0.92, gainDB: 1, pauseScale: 1.3)
        case .singing: return Prosody(rate: 1.0, gainDB: 0, pauseScale: 1.0)
        }
    }
}

public struct Prosody: Sendable, Equatable {
    public var rate: Double
    public var gainDB: Double
    public var pauseScale: Double
}

public struct EngineCapabilities: Codable, Sendable, Equatable {
    public var engineName: String
    public var cloning: Bool
    /// The engine produces genuine whispered phonation (not quiet voiced speech).
    public var trueWhisper: Bool
    public var singing: Bool
    /// Delivery follows the reference recording (zero-shot style transfer).
    public var styleFromReference: Bool
    public var languages: [String]

    public static let pocketTTS = EngineCapabilities(engineName: "Pocket TTS", cloning: true, trueWhisper: false, singing: false,
                                                     styleFromReference: true, languages: ["en"])
    public static let appleSystem = EngineCapabilities(engineName: "iOS voice", cloning: false, trueWhisper: false, singing: false,
                                                       styleFromReference: false, languages: ["system"])
    public static let personalVoice = EngineCapabilities(engineName: "Apple Personal Voice", cloning: false, trueWhisper: false, singing: false,
                                                         styleFromReference: false, languages: ["en"])
}

public enum CapabilityStatus: String, Codable, Sendable {
    case supported = "Supported"
    case experimental = "Experimental"
    case substitute = "Substitute (labeled)"
    case recordedOnly = "Recorded audio only"
    case unavailable = "Not available"
}

public struct PerformancePlan: Sendable, Equatable {
    public enum Rendering: Sendable, Equatable {
        /// Synthesize with this conditioning key and prosody.
        case synthesize(conditioningKey: String?)
        /// Play the voice owner's own recorded whisper clips.
        case recordedClips
        case unavailable
    }

    public var rendering: Rendering
    public var prosody: Prosody
    public var status: CapabilityStatus
    /// Shown next to the result so the listener knows exactly what they hear.
    public var label: String
}

public struct StyleCapability: Sendable, Equatable, Identifiable {
    public var style: PerformanceStyle
    public var status: CapabilityStatus
    public var id: String { style.rawValue }
}

public enum PerformanceResolver {
    /// - Parameters:
    ///   - availableKeys: conditioning keys stored in the profile.
    ///   - hasWhisperRecordings: the profile holds authorized recorded whisper clips.
    ///   - preferRecordedWhisper: for whisper requests, play recordings instead of synthesizing.
    public static func plan(_ style: PerformanceStyle, capabilities c: EngineCapabilities, availableKeys: Set<String>,
                            hasWhisperRecordings: Bool, preferRecordedWhisper: Bool = false) -> PerformancePlan {
        let key = style.preferredConditioningKeys.first { availableKeys.contains($0) }
        switch style {
        case .singing:
            if c.singing { return PerformancePlan(rendering: .synthesize(conditioningKey: key), prosody: style.prosody, status: .supported, label: "Sung") }
            return PerformancePlan(rendering: .unavailable, prosody: style.prosody, status: .unavailable,
                                   label: "\(c.engineName) cannot sing. No verified on-device singing model is installed; lyrics are spoken or set to instrumental music instead.")
        case .whispering:
            if c.trueWhisper {
                return PerformancePlan(rendering: .synthesize(conditioningKey: key), prosody: style.prosody, status: .supported, label: "Whispered")
            }
            if hasWhisperRecordings && (preferRecordedWhisper || !c.styleFromReference || !availableKeys.contains("whisper")) {
                return PerformancePlan(rendering: .recordedClips, prosody: style.prosody, status: .recordedOnly,
                                       label: "Recorded whisper (your own authorized recording, not synthesized)")
            }
            if c.styleFromReference && availableKeys.contains("whisper") {
                return PerformancePlan(rendering: .synthesize(conditioningKey: "whisper"), prosody: style.prosody, status: .experimental,
                                       label: "Experimental: synthesized from a whispered reference. \(c.engineName) is not verified to reproduce true whispering.")
            }
            return PerformancePlan(rendering: .synthesize(conditioningKey: key ?? availableKeys.sorted().first),
                                   prosody: PerformanceStyle.softSpeaking.prosody, status: .substitute,
                                   label: "Soft-spoken synthesis (not a true whisper — \(c.engineName) has no whisper capability)")
        default:
            let exact = key != nil && key != "default"
            let status: CapabilityStatus = exact || style == .conversation || style == .characterDialogue || style == .narration ? .supported : .substitute
            let label: String
            if status == .supported {
                label = style.displayName
            } else if c.styleFromReference {
                label = "\(style.displayName) via pacing and level; delivery follows the reference recording. Add a matching style sample for a closer result."
            } else {
                label = "\(style.displayName) via pacing and level only"
            }
            return PerformancePlan(rendering: .synthesize(conditioningKey: key ?? availableKeys.sorted().first),
                                   prosody: style.prosody, status: status, label: label)
        }
    }

    /// Capability table for the voice library card.
    public static func capabilitySummary(_ c: EngineCapabilities, availableKeys: Set<String>, hasWhisperRecordings: Bool) -> [StyleCapability] {
        PerformanceStyle.allCases.map { s in
            StyleCapability(style: s, status: plan(s, capabilities: c, availableKeys: availableKeys, hasWhisperRecordings: hasWhisperRecordings).status)
        }
    }
}

// MARK: - Simple post-processing used by the performance layer

public enum PerformanceDSP {
    /// Applies gain and a gentle high-frequency roll-off for soft delivery.
    public static func soften(_ x: [Float], sampleRate: Int, gainDB: Double) -> [Float] {
        let g = Float(pow(10, gainDB / 20))
        // One-pole low-pass around 6 kHz takes the edge off without muffling.
        let cutoff: Float = 6_000
        let dt = 1 / Float(sampleRate)
        let rc = 1 / (2 * Float.pi * cutoff)
        let a = dt / (rc + dt)
        var y: Float = 0
        var out = [Float](repeating: 0, count: x.count)
        for i in 0..<x.count {
            y += a * (x[i] - y)
            out[i] = y * g
        }
        return out
    }
}
