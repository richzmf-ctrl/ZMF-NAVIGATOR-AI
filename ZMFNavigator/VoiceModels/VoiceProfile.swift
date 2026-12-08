import Foundation
import AVFoundation
import ZMFCore

enum SynthesisEngine: String, Codable, CaseIterable, Identifiable {
    /// Kyutai Pocket TTS run on-device through FluidAudio (Core ML). Supports cloning.
    case pocketTTS
    /// Built-in iOS voices (AVSpeechSynthesizer).
    case system
    /// Apple Personal Voice, used through Apple's authorization API.
    case personalVoice
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .pocketTTS: return "ZMF Clone (Pocket TTS, on-device)"
        case .system: return "iOS system voice"
        case .personalVoice: return "Apple Personal Voice"
        }
    }
}

enum VoiceUsage: String, Codable, CaseIterable, Identifiable {
    case navigation, assistant, radio, podcast, audiobook, audioDrama, privatePlayback, publicSharing
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .navigation: return "GPS navigation"
        case .assistant: return "Personal assistant"
        case .radio: return "Radio"
        case .podcast: return "Podcast"
        case .audiobook: return "Audiobook"
        case .audioDrama: return "Audio drama"
        case .privatePlayback: return "Private playback"
        case .publicSharing: return "Publicly shareable productions"
        }
    }
}

struct ConsentRecord: Codable, Equatable {
    var voiceOwnerName: String
    var ownerIsAppUser: Bool
    var statement: String
    var grantedUsages: Set<VoiceUsage>
    var grantedAt: Date
    var revokedAt: Date?

    var isActive: Bool { revokedAt == nil }

    static func statementText(owner: String, isSelf: Bool) -> String {
        if isSelf {
            return "I, \(owner), am the person whose voice is in these recordings. I authorize ZMF Navigator to create a synthetic voice from them on this device for the uses I selected."
        }
        return "\(owner) is the person whose voice is in these recordings and has given me explicit permission to create a synthetic voice from them on this device for the uses selected. I will not use it to deceive or impersonate."
    }
}

enum CloneMode: String, Codable, CaseIterable, Identifiable {
    case instant, standard, studio, multiEmotion
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .instant: return "Instant Clone"
        case .standard: return "Standard Clone"
        case .studio: return "Studio Clone"
        case .multiEmotion: return "Multi-Emotion Profile"
        }
    }
    var guidance: String {
        switch self {
        case .instant: return "Speak naturally for 5–15 seconds. Any words are fine."
        case .standard: return "Speak naturally for 30–60 seconds. The cleanest 10 seconds are used as the reference."
        case .studio: return "Several longer, varied recordings. ZMF analyzes them and picks the best reference segment."
        case .multiEmotion: return "Separate samples for calm, energetic, serious and expressive delivery. Each becomes its own style."
        }
    }
    var suggestedSeconds: ClosedRange<Double> {
        switch self {
        case .instant: return 5...15
        case .standard: return 30...60
        case .studio, .multiEmotion: return 30...300
        }
    }
}

struct VoiceProfile: Codable, Identifiable, Equatable {
    var id: UUID
    var displayName: String
    var avatarSymbol: String
    var createdAt: Date
    var consent: ConsentRecord
    var engine: SynthesisEngine
    var engineVersion: String
    var language: String
    var cloneMode: CloneMode
    /// Encrypted reference recordings (file names inside the profile folder).
    var referenceFiles: [String]
    /// Encrypted Pocket TTS voice conditioning per style ("default", "calm", …).
    var conditioningFiles: [String: String]
    var previewFile: String?
    var quality: ReferenceAudioReport?
    var transcript: String?
    var speed: Double
    var approved: Bool
    /// For system / personal voices: the AVSpeechSynthesisVoice identifier.
    var systemVoiceIdentifier: String?

    var folder: URL { AppFiles.voices.appendingPathComponent(id.uuidString, isDirectory: true) }

    func allows(_ usage: VoiceUsage) -> Bool {
        consent.isActive && approved && consent.grantedUsages.contains(usage)
    }
}

/// A voice choice anywhere in the app: system voice, Personal Voice or clone profile.
struct VoiceSelection: Hashable, Identifiable {
    static let systemDefaultID = "system:default"

    var id: String
    var name: String
    var engine: SynthesisEngine
    var profileID: UUID?
    var systemIdentifier: String?

    static func system(_ v: AVSpeechSynthesisVoice) -> VoiceSelection {
        VoiceSelection(id: "system:\(v.identifier)", name: "\(v.name) (\(v.language))", engine: .system, profileID: nil, systemIdentifier: v.identifier)
    }

    static let systemDefault = VoiceSelection(id: systemDefaultID, name: "Default iOS voice", engine: .system, profileID: nil, systemIdentifier: nil)
}
