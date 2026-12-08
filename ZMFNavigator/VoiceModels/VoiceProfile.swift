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
    case talkShow, asmr, games, music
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
        case .talkShow: return "Talk shows & ZMF Originals"
        case .asmr: return "ASMR & After Dark"
        case .games: return "Audio games"
        case .music: return "Music productions"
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
        case .instant: return "Speak naturally for 5–30 seconds. Any words are fine; long recordings are trimmed to the clearest segment."
        case .standard: return "Speak naturally for 30–60 seconds. The cleanest 10 seconds are used as the reference."
        case .studio: return "Several longer, varied recordings. ZMF analyzes them and picks the best reference segment."
        case .multiEmotion: return "Separate samples for calm, energetic, serious, expressive, soft and whispered delivery. Each becomes its own style."
        }
    }
    var suggestedSeconds: ClosedRange<Double> {
        switch self {
        case .instant: return 5...30
        case .standard: return 30...60
        case .studio, .multiEmotion: return 30...300
        }
    }
}

struct VoiceProfile: Codable, Identifiable, Equatable {
    static let currentSchema = 2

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
    /// Encrypted Pocket TTS voice conditioning per style ("default", "calm", "whisper", …).
    var conditioningFiles: [String: String]
    var previewFile: String?
    var quality: ReferenceAudioReport?
    var transcript: String?
    var speed: Double
    var approved: Bool
    /// For system / personal voices: the AVSpeechSynthesisVoice identifier.
    var systemVoiceIdentifier: String?
    // V0.2.0 fields. Missing in V0.1 data; decoded with defaults so old profiles load unchanged.
    var schemaVersion: Int = VoiceProfile.currentSchema
    var isFavorite = false
    var isArchived = false
    /// Encrypted avatar photo inside the profile folder.
    var avatarImageFile: String?
    var languages: [String] = ["en"]
    /// The owner's own authorized whisper recordings, played back as recordings (never relabeled as synthesis).
    var whisperRecordingFiles: [String] = []
    var notes: String = ""

    init(id: UUID, displayName: String, avatarSymbol: String, createdAt: Date, consent: ConsentRecord, engine: SynthesisEngine,
         engineVersion: String, language: String, cloneMode: CloneMode, referenceFiles: [String], conditioningFiles: [String: String],
         previewFile: String?, quality: ReferenceAudioReport?, transcript: String?, speed: Double, approved: Bool,
         systemVoiceIdentifier: String?) {
        self.id = id; self.displayName = displayName; self.avatarSymbol = avatarSymbol; self.createdAt = createdAt
        self.consent = consent; self.engine = engine; self.engineVersion = engineVersion; self.language = language
        self.cloneMode = cloneMode; self.referenceFiles = referenceFiles; self.conditioningFiles = conditioningFiles
        self.previewFile = previewFile; self.quality = quality; self.transcript = transcript; self.speed = speed
        self.approved = approved; self.systemVoiceIdentifier = systemVoiceIdentifier
        self.languages = [String(language.prefix(2))]
    }

    enum CodingKeys: String, CodingKey {
        case id, displayName, avatarSymbol, createdAt, consent, engine, engineVersion, language, cloneMode, referenceFiles
        case conditioningFiles, previewFile, quality, transcript, speed, approved, systemVoiceIdentifier
        case schemaVersion, isFavorite, isArchived, avatarImageFile, languages, whisperRecordingFiles, notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        displayName = try c.decode(String.self, forKey: .displayName)
        avatarSymbol = try c.decodeIfPresent(String.self, forKey: .avatarSymbol) ?? "person.wave.2.fill"
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        consent = try c.decode(ConsentRecord.self, forKey: .consent)
        engine = try c.decode(SynthesisEngine.self, forKey: .engine)
        engineVersion = try c.decodeIfPresent(String.self, forKey: .engineVersion) ?? ""
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "en"
        cloneMode = try c.decodeIfPresent(CloneMode.self, forKey: .cloneMode) ?? .instant
        referenceFiles = try c.decodeIfPresent([String].self, forKey: .referenceFiles) ?? []
        conditioningFiles = try c.decodeIfPresent([String: String].self, forKey: .conditioningFiles) ?? [:]
        previewFile = try c.decodeIfPresent(String.self, forKey: .previewFile)
        quality = try c.decodeIfPresent(ReferenceAudioReport.self, forKey: .quality)
        transcript = try c.decodeIfPresent(String.self, forKey: .transcript)
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        approved = try c.decodeIfPresent(Bool.self, forKey: .approved) ?? false
        systemVoiceIdentifier = try c.decodeIfPresent(String.self, forKey: .systemVoiceIdentifier)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        avatarImageFile = try c.decodeIfPresent(String.self, forKey: .avatarImageFile)
        languages = try c.decodeIfPresent([String].self, forKey: .languages) ?? [String(language.prefix(2))]
        whisperRecordingFiles = try c.decodeIfPresent([String].self, forKey: .whisperRecordingFiles) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }

    var folder: URL { AppFiles.voices.appendingPathComponent(id.uuidString, isDirectory: true) }

    func allows(_ usage: VoiceUsage) -> Bool {
        consent.isActive && approved && !isArchived && consent.grantedUsages.contains(usage)
    }

    var capabilities: EngineCapabilities {
        switch engine {
        case .pocketTTS: return .pocketTTS
        case .system: return .appleSystem
        case .personalVoice: return .personalVoice
        }
    }

    var availableStyleKeys: Set<String> { Set(conditioningFiles.keys) }

    func plan(_ style: PerformanceStyle, preferRecordedWhisper: Bool = false) -> PerformancePlan {
        PerformanceResolver.plan(style, capabilities: capabilities, availableKeys: availableStyleKeys,
                                 hasWhisperRecordings: !whisperRecordingFiles.isEmpty, preferRecordedWhisper: preferRecordedWhisper)
    }

    /// Whisper status shown in the voice library.
    var whisperStatus: CapabilityStatus { plan(.whispering).status }
    var singingStatus: CapabilityStatus { plan(.singing).status }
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
