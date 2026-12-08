import Foundation

// MARK: - Final Cut: shared production pipeline
//
// Every entertainment division (talk shows, podcasts, ASMR, games, StoryWorld)
// produces a `ProductionDocument`: a cast and an ordered list of segments. Each
// dialogue segment is rendered on its own and stored as its own file, so one
// line can be approved, edited, regenerated, replaced or removed without
// regenerating the episode. The timeline builder then lays segments, triggers,
// ambience and music out for the soundstage mixer.

public enum ProductionDivision: String, Codable, Sendable, CaseIterable, Identifiable {
    case talkShow, podcast, asmr, game, storyWorld
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .talkShow: return "ZMF Originals"
        case .podcast: return "Podcast"
        case .asmr: return "ZMF After Dark"
        case .game: return "Audio Games"
        case .storyWorld: return "StoryWorld"
        }
    }
}

/// The ten departments of the Final Cut pipeline, in workflow order.
public enum PipelineStage: Int, Codable, Sendable, CaseIterable, Identifiable, Comparable {
    case executiveProducer = 1, research, writersRoom, casting, voicePerformance, music, soundDesign, audioEngineering, qualityAssurance, finalCut
    public var id: Int { rawValue }
    public static func < (a: PipelineStage, b: PipelineStage) -> Bool { a.rawValue < b.rawValue }
    public var department: String {
        switch self {
        case .executiveProducer: return "Executive Producer"
        case .research: return "Research Department"
        case .writersRoom: return "Writers’ Room"
        case .casting: return "Casting Department"
        case .voicePerformance: return "Voice Performance Studio"
        case .music: return "Music Department"
        case .soundDesign: return "Sound Design Department"
        case .audioEngineering: return "Audio Engineering"
        case .qualityAssurance: return "Quality Assurance"
        case .finalCut: return "Final Cut and Export"
        }
    }
    public var task: String {
        switch self {
        case .executiveProducer: return "Receive the prompt and plan the episode"
        case .research: return "Gather verified facts the user supplied; nothing is invented"
        case .writersRoom: return "Outline and structured script"
        case .casting: return "Assign voice profiles"
        case .voicePerformance: return "Generate each dialogue segment"
        case .music: return "Opening and closing themes"
        case .soundDesign: return "Triggers, effects and ambience"
        case .audioEngineering: return "Mix individual tracks"
        case .qualityAssurance: return "Validate levels, silence and completeness"
        case .finalCut: return "Export, artwork and metadata"
        }
    }
}

public enum CastRole: String, Codable, Sendable, CaseIterable {
    case host, coHost, guest, narrator, performer, contestant, character
    public var displayName: String {
        switch self {
        case .coHost: return "Co-host"
        default: return rawValue.capitalized
        }
    }
}

public struct CastMember: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var role: CastRole
    /// VoiceSelection id ("clone:<uuid>", "system:…", "personal:…").
    public var voiceID: String
    public var style: PerformanceStyle
    public var personality: String
    /// Role-play character name, if any.
    public var character: String?
    /// -1 left … +1 right.
    public var pan: Float
    public var gainDB: Float
    public var preferredTriggers: [TriggerKind]
    /// An original AI personality inspired by a public figure: always disclosed as a simulation.
    public var isSimulation: Bool

    public init(id: String = UUID().uuidString, name: String, role: CastRole, voiceID: String, style: PerformanceStyle = .conversation,
                personality: String = "warm and curious", character: String? = nil, pan: Float = 0, gainDB: Float = 0,
                preferredTriggers: [TriggerKind] = [], isSimulation: Bool = false) {
        self.id = id; self.name = name; self.role = role; self.voiceID = voiceID; self.style = style
        self.personality = personality; self.character = character; self.pan = pan; self.gainDB = gainDB
        self.preferredTriggers = preferredTriggers; self.isSimulation = isSimulation
    }
}

public enum SegmentKind: String, Codable, Sendable {
    /// Spoken by a cast member.
    case dialogue
    /// Trigger performance without speech.
    case triggers
    /// Music cue (theme, bed, sting).
    case music
    /// Sound effect cue (applause, chime…).
    case effect
    /// Silence.
    case pause
}

public enum SegmentStatus: String, Codable, Sendable {
    case pending, generated, approved, failed, removed
}

public enum MusicCue: String, Codable, Sendable {
    case openingTheme, closingTheme, sting, bed
}

public enum SoundEffect: String, Codable, Sendable, CaseIterable {
    case applause, audienceMurmur, chime, buzzer, drumroll, whoosh
    public var displayName: String {
        switch self {
        case .applause: return "Applause (procedural)"
        case .audienceMurmur: return "Audience murmur (procedural, not laughter)"
        case .chime: return "Correct-answer chime"
        case .buzzer: return "Soft buzzer"
        case .drumroll: return "Drumroll"
        case .whoosh: return "Transition whoosh"
        }
    }
    /// Loud effects are excluded from Sleep Mode and ASMR productions.
    public var isLoud: Bool { self == .applause || self == .buzzer || self == .drumroll }
}

public struct ProductionSegment: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: SegmentKind
    public var speakerID: String?
    public var text: String
    public var style: PerformanceStyle
    public var triggers: [TriggerKind]
    public var musicCue: MusicCue?
    public var effect: SoundEffect?
    /// Planned length for non-dialogue segments, or a dialogue estimate.
    public var plannedSeconds: Double
    /// Triggers play under the dialogue instead of after it.
    public var overlapsDialogue: Bool
    public var pan: Float?
    public var panEnd: Float?
    public var distance: Float
    public var gainDB: Float
    public var status: SegmentStatus
    /// File name of the rendered audio inside the production folder.
    public var audioFile: String?
    public var renderedSeconds: Double?
    /// What the listener hears, e.g. "Soft-spoken synthesis (not a true whisper …)".
    public var renderLabel: String?
    public var note: String

    public init(id: UUID = UUID(), kind: SegmentKind, speakerID: String? = nil, text: String = "", style: PerformanceStyle = .conversation,
                triggers: [TriggerKind] = [], musicCue: MusicCue? = nil, effect: SoundEffect? = nil, plannedSeconds: Double = 0,
                overlapsDialogue: Bool = false, pan: Float? = nil, panEnd: Float? = nil, distance: Float = 0, gainDB: Float = 0,
                status: SegmentStatus = .pending, note: String = "") {
        self.id = id; self.kind = kind; self.speakerID = speakerID; self.text = text; self.style = style
        self.triggers = triggers; self.musicCue = musicCue; self.effect = effect; self.plannedSeconds = plannedSeconds
        self.overlapsDialogue = overlapsDialogue; self.pan = pan; self.panEnd = panEnd; self.distance = distance
        self.gainDB = gainDB; self.status = status; self.audioFile = nil; self.renderedSeconds = nil; self.renderLabel = nil
        self.note = note
    }

    public var needsVoice: Bool { kind == .dialogue && status != .removed }
}

public enum EndingBehavior: String, Codable, Sendable, CaseIterable, Identifiable {
    case fadeToAmbience, fadeOut, silentEnding, hardStop
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .fadeToAmbience: return "Fade into ambience until the end"
        case .fadeOut: return "Gentle fade-out"
        case .silentEnding: return "Fade to silence, then quiet"
        case .hardStop: return "Stop when the content ends"
        }
    }
}

public enum ScriptAuthor: String, Codable, Sendable {
    case languageModel = "Written by the on-device language model"
    case template = "Built from ZMF templates (no language model)"
    case mixed = "Language model, with template lines where it returned too few"
    case user = "Written by you"
}

public struct ProductionDocument: Codable, Sendable, Identifiable, Equatable {
    public static let currentSchema = 1

    public var id: UUID
    public var schemaVersion: Int
    public var division: ProductionDivision
    public var title: String
    public var showID: String?
    public var season: Int
    public var episode: Int
    public var topic: String
    public var summary: String
    public var cast: [CastMember]
    public var segments: [ProductionSegment]
    public var mix: MixSettings
    public var ambience: TriggerKind?
    public var ambienceGainDB: Float
    public var musicPreset: MusicPreset?
    public var targetMinutes: Double
    public var ending: EndingBehavior
    /// True when any part is a simulation (fictional interview, celebrity-inspired personality).
    public var isSimulation: Bool
    public var author: ScriptAuthor
    public var stage: PipelineStage
    public var createdAt: Date
    public var updatedAt: Date
    public var exportedFile: String?
    public var exportedSeconds: Double?
    public var artworkSymbol: String
    public var isFavorite: Bool
    public var qaReport: QAReport?
    /// Per-trigger intensity, variation, level and position (ASMR).
    public var triggerSettings: [TriggerSetting]

    public init(id: UUID = UUID(), division: ProductionDivision, title: String, showID: String? = nil, season: Int = 1, episode: Int = 1,
                topic: String, summary: String = "", cast: [CastMember], segments: [ProductionSegment] = [], mix: MixSettings = MixSettings(),
                ambience: TriggerKind? = nil, ambienceGainDB: Float = -18, musicPreset: MusicPreset? = nil, targetMinutes: Double,
                ending: EndingBehavior = .fadeOut, isSimulation: Bool = false, author: ScriptAuthor = .template, artworkSymbol: String = "waveform") {
        self.id = id; self.schemaVersion = Self.currentSchema; self.division = division; self.title = title; self.showID = showID
        self.season = season; self.episode = episode; self.topic = topic; self.summary = summary; self.cast = cast
        self.segments = segments; self.mix = mix; self.ambience = ambience; self.ambienceGainDB = ambienceGainDB
        self.musicPreset = musicPreset; self.targetMinutes = targetMinutes; self.ending = ending; self.isSimulation = isSimulation
        self.author = author; self.stage = .executiveProducer; self.createdAt = Date(); self.updatedAt = Date()
        self.exportedFile = nil; self.exportedSeconds = nil; self.artworkSymbol = artworkSymbol; self.isFavorite = false; self.qaReport = nil
        self.triggerSettings = []
    }

    enum CodingKeys: String, CodingKey {
        case id, schemaVersion, division, title, showID, season, episode, topic, summary, cast, segments, mix, ambience, ambienceGainDB
        case musicPreset, targetMinutes, ending, isSimulation, author, stage, createdAt, updatedAt, exportedFile, exportedSeconds
        case artworkSymbol, isFavorite, qaReport, triggerSettings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        division = try c.decode(ProductionDivision.self, forKey: .division)
        title = try c.decode(String.self, forKey: .title)
        showID = try c.decodeIfPresent(String.self, forKey: .showID)
        season = try c.decodeIfPresent(Int.self, forKey: .season) ?? 1
        episode = try c.decodeIfPresent(Int.self, forKey: .episode) ?? 1
        topic = try c.decodeIfPresent(String.self, forKey: .topic) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        cast = try c.decodeIfPresent([CastMember].self, forKey: .cast) ?? []
        segments = try c.decodeIfPresent([ProductionSegment].self, forKey: .segments) ?? []
        mix = try c.decodeIfPresent(MixSettings.self, forKey: .mix) ?? MixSettings()
        ambience = try c.decodeIfPresent(TriggerKind.self, forKey: .ambience)
        ambienceGainDB = try c.decodeIfPresent(Float.self, forKey: .ambienceGainDB) ?? -18
        musicPreset = try c.decodeIfPresent(MusicPreset.self, forKey: .musicPreset)
        targetMinutes = try c.decodeIfPresent(Double.self, forKey: .targetMinutes) ?? 10
        ending = try c.decodeIfPresent(EndingBehavior.self, forKey: .ending) ?? .fadeOut
        isSimulation = try c.decodeIfPresent(Bool.self, forKey: .isSimulation) ?? false
        author = try c.decodeIfPresent(ScriptAuthor.self, forKey: .author) ?? .template
        stage = try c.decodeIfPresent(PipelineStage.self, forKey: .stage) ?? .executiveProducer
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        exportedFile = try c.decodeIfPresent(String.self, forKey: .exportedFile)
        exportedSeconds = try c.decodeIfPresent(Double.self, forKey: .exportedSeconds)
        artworkSymbol = try c.decodeIfPresent(String.self, forKey: .artworkSymbol) ?? "waveform"
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        qaReport = try c.decodeIfPresent(QAReport.self, forKey: .qaReport)
        triggerSettings = try c.decodeIfPresent([TriggerSetting].self, forKey: .triggerSettings) ?? []
    }

    public func triggerParams(_ k: TriggerKind) -> (TriggerParams, Float) {
        let s = triggerSettings.first { $0.kind == k }
        // Stable across launches (hashValue is randomly seeded per process).
        let seed = id.uuidString.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 }
            &+ UInt64(TriggerKind.allCases.firstIndex(of: k) ?? 0)
        return (TriggerParams(intensity: s?.intensity ?? 0.5, variation: s?.variation ?? 0.5, seed: seed), s?.gainDB ?? 0)
    }

    public func member(_ id: String?) -> CastMember? { cast.first { $0.id == id } }

    public var activeSegments: [ProductionSegment] { segments.filter { $0.status != .removed } }
    public var pendingVoiceSegments: [ProductionSegment] { activeSegments.filter { $0.kind == .dialogue && ($0.status == .pending || $0.status == .failed) } }
    public var voiceProgress: Double {
        let voice = activeSegments.filter { $0.kind == .dialogue }
        guard !voice.isEmpty else { return 1 }
        return Double(voice.filter { $0.status == .generated || $0.status == .approved }.count) / Double(voice.count)
    }

    public var disclosure: String? {
        isSimulation ? "Simulation: this is a fictional, AI-generated conversation. Personalities are original characters; nothing here is a real person's statement or endorsement." : nil
    }

    /// Replaces a segment's text and marks it for regeneration (only that segment).
    public mutating func edit(_ id: UUID, text: String) {
        guard let i = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[i].text = text
        segments[i].status = .pending
        segments[i].audioFile = nil
        segments[i].renderedSeconds = nil
        exportedFile = nil
        updatedAt = Date()
    }

    public mutating func regenerate(_ id: UUID) {
        guard let i = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[i].status = .pending
        segments[i].audioFile = nil
        exportedFile = nil
        updatedAt = Date()
    }

    public mutating func setStatus(_ id: UUID, _ status: SegmentStatus) {
        guard let i = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[i].status = status
        if status == .removed { exportedFile = nil }
        updatedAt = Date()
    }

    public mutating func reassign(_ id: UUID, to speaker: String) {
        guard let i = segments.firstIndex(where: { $0.id == id }), member(speaker) != nil else { return }
        segments[i].speakerID = speaker
        segments[i].status = .pending
        segments[i].audioFile = nil
        exportedFile = nil
        updatedAt = Date()
    }

    /// Spoken content actually generated, separate from ambience and triggers.
    public var generatedVoiceSeconds: Double {
        activeSegments.filter { $0.kind == .dialogue }.compactMap(\.renderedSeconds).reduce(0, +)
    }
}

// MARK: - Timeline

public struct Timeline: Sendable, Equatable {
    public var placements: [Placement]
    public var duration: Double
    public var voiceSeconds: Double
    public var triggerSeconds: Double
    public var ambienceSeconds: Double
    /// Clip names the app must supply (dialogue file names, "trigger:<kind>", "music:<cue>", "fx:<effect>").
    public var requiredClips: Set<String>
}

public enum TimelineBuilder {
    public static func triggerClip(_ k: TriggerKind) -> String { "trigger:" + k.rawValue }
    public static func ambienceClip(_ k: TriggerKind) -> String { "ambience:" + k.rawValue }
    public static func musicClip(_ c: MusicCue) -> String { "music:" + c.rawValue }
    public static func effectClip(_ e: SoundEffect) -> String { "fx:" + e.rawValue }

    /// Lays out the document. Dialogue uses `renderedSeconds`; segments without audio are skipped.
    /// - Parameter extendToTarget: keep ambience running to the target runtime (overnight sessions).
    public static func build(_ doc: ProductionDocument, triggerClipSeconds: Double = 30, gapSeconds: Double = 0.35) -> Timeline {
        var placements: [Placement] = []
        var clips = Set<String>()
        var t: Double = doc.division == .asmr ? 2 : 0.5
        var voice = 0.0, trig = 0.0
        var alternate: Float = -0.7

        for seg in doc.activeSegments {
            switch seg.kind {
            case .dialogue:
                guard let file = seg.audioFile, let secs = seg.renderedSeconds, secs > 0 else { continue }
                let m = doc.member(seg.speakerID)
                let pan = seg.pan ?? m?.pan ?? 0
                placements.append(Placement(clip: file, start: t, duration: secs, gainDB: (m?.gainDB ?? 0) + seg.gainDB, pan: pan,
                                            panEnd: seg.panEnd, distance: seg.distance, fadeIn: 0.01, fadeOut: 0.03, track: "voice"))
                clips.insert(file)
                for k in seg.triggers where k.source == .procedural && seg.overlapsDialogue {
                    placements.append(Placement(clip: triggerClip(k), start: t, duration: secs, loop: true, gainDB: -10,
                                                pan: -pan * 0.8, distance: 0.05, fadeIn: 1, fadeOut: 1.5, track: "triggers"))
                    clips.insert(triggerClip(k))
                    trig += secs
                }
                voice += secs
                t += secs + gapSeconds
            case .triggers:
                let secs = max(5, seg.plannedSeconds)
                let ks = seg.triggers.filter { $0.source == .procedural }
                for (i, k) in ks.enumerated() {
                    let pan: Float
                    if let p = seg.pan { pan = p } else { pan = alternate; alternate = -alternate }
                    let offset = Double(i) * 0.37
                    placements.append(Placement(clip: triggerClip(k), start: t, duration: secs, clipOffset: offset, loop: true,
                                                gainDB: ks.count > 1 ? -3 : 0, pan: pan, panEnd: seg.panEnd, distance: seg.distance,
                                                fadeIn: 1.5, fadeOut: 2, track: "triggers"))
                    clips.insert(triggerClip(k))
                }
                if !ks.isEmpty { trig += secs }
                t += secs + gapSeconds
            case .music:
                guard let cue = seg.musicCue else { continue }
                let secs = max(3, seg.plannedSeconds)
                placements.append(Placement(clip: musicClip(cue), start: t, duration: secs, gainDB: -6 + seg.gainDB, pan: 0,
                                            fadeIn: 0.5, fadeOut: 2, track: "music"))
                clips.insert(musicClip(cue))
                t += secs + (cue == .openingTheme ? 0 : gapSeconds)
            case .effect:
                guard let e = seg.effect else { continue }
                if doc.division == .asmr && e.isLoud { continue }
                let secs = max(0.5, seg.plannedSeconds)
                placements.append(Placement(clip: effectClip(e), start: t, duration: secs, gainDB: -8 + seg.gainDB, pan: seg.pan ?? 0,
                                            fadeIn: 0.05, fadeOut: 0.4, track: "effects"))
                clips.insert(effectClip(e))
                t += secs * 0.6
            case .pause:
                t += max(0.2, seg.plannedSeconds)
            }
        }
        let contentEnd = t + 1
        var duration = contentEnd
        switch doc.ending {
        case .fadeToAmbience, .silentEnding:
            duration = max(contentEnd + 10, doc.targetMinutes * 60)
        case .fadeOut, .hardStop:
            duration = contentEnd + (doc.ending == .fadeOut ? 6 : 0)
        }
        var amb = 0.0
        if let a = doc.ambience {
            let ambEnd = doc.ending == .silentEnding ? min(duration, contentEnd + max(30, (duration - contentEnd) * 0.5)) : duration
            placements.insert(Placement(clip: ambienceClip(a), start: 0, duration: ambEnd, loop: true, gainDB: doc.ambienceGainDB,
                                        pan: 0, distance: 0.3, fadeIn: 4, fadeOut: doc.ending == .hardStop ? 1 : 20, track: "ambience"), at: 0)
            clips.insert(ambienceClip(a))
            amb = ambEnd
        }
        return Timeline(placements: placements, duration: duration, voiceSeconds: voice, triggerSeconds: trig,
                        ambienceSeconds: amb, requiredClips: clips)
    }
}

// MARK: - Quality assurance

public struct QAReport: Codable, Sendable, Equatable {
    public var peakDBFS: Float
    public var silentFraction: Double
    public var durationSeconds: Double
    public var voiceSeconds: Double
    public var missingSegments: Int
    public var issues: [String]
    public var passed: Bool { issues.isEmpty }
}

public enum ProductionQA {
    /// Accumulates statistics block by block while exporting.
    public struct Accumulator: Sendable {
        public var peak: Float = 0
        public var frames = 0
        public var silentFrames = 0
        public init() {}
        public mutating func add(_ b: StereoBlock) {
            frames += b.count
            for i in 0..<b.count {
                let v = max(abs(b.left[i]), abs(b.right[i]))
                peak = max(peak, v)
                if v < 0.0005 { silentFrames += 1 }
            }
        }
    }

    public static func report(_ acc: Accumulator, sampleRate: Int, doc: ProductionDocument, timeline: Timeline) -> QAReport {
        let peakDB = DSP.dbfs(acc.peak)
        let silent = acc.frames > 0 ? Double(acc.silentFrames) / Double(acc.frames) : 1
        let missing = doc.activeSegments.filter { $0.kind == .dialogue && $0.audioFile == nil }.count
        var issues: [String] = []
        if acc.peak <= 0.0005 { issues.append("The export is silent.") }
        if peakDB > doc.mix.ceilingDB + 0.5 { issues.append(String(format: "Peak %.1f dBFS is above the %.1f dBFS ceiling.", peakDB, doc.mix.ceilingDB)) }
        if missing > 0 { issues.append("\(missing) dialogue segment(s) have no audio and were left out.") }
        if silent > 0.5 && doc.ending != .silentEnding && doc.ambience == nil { issues.append(String(format: "%.0f%% of the export is silence.", silent * 100)) }
        return QAReport(peakDBFS: peakDB, silentFraction: silent, durationSeconds: Double(acc.frames) / Double(sampleRate),
                        voiceSeconds: timeline.voiceSeconds, missingSegments: missing, issues: issues)
    }
}
