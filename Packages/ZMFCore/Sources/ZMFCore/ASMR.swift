import Foundation

// MARK: - ZMF After Dark: ASMR production planning

public enum ASMRFormat: String, Codable, Sendable, CaseIterable, Identifiable {
    case solo, multiPerformer, whisperedPodcast, softSpokenPodcast, talkShow, rolePlay, triggerOnly
    case bedtimeStory, characterRolePlay, conversationAndTriggers, soundscape, overnight
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .solo: return "Solo ASMR"
        case .multiPerformer: return "Multi-performer ASMR"
        case .whisperedPodcast: return "Whispered podcast"
        case .softSpokenPodcast: return "Soft-spoken podcast"
        case .talkShow: return "ASMR talk show"
        case .rolePlay: return "Role-play scenario"
        case .triggerOnly: return "Trigger-only session"
        case .bedtimeStory: return "Whispered bedtime story"
        case .characterRolePlay: return "Fictional character role-play"
        case .conversationAndTriggers: return "Conversation and triggers"
        case .soundscape: return "Ambient soundscape"
        case .overnight: return "Extended overnight playback"
        }
    }
    /// Share of the content section that is spoken (the rest is trigger performance).
    var defaultConversation: Double {
        switch self {
        case .triggerOnly, .soundscape: return 0
        case .overnight: return 0.15
        case .solo, .conversationAndTriggers, .multiPerformer: return 0.45
        case .rolePlay, .characterRolePlay: return 0.6
        case .whisperedPodcast, .softSpokenPodcast, .talkShow, .bedtimeStory: return 0.8
        }
    }
}

public enum DurationPreset: Int, Codable, Sendable, CaseIterable, Identifiable {
    case m5 = 5, m15 = 15, m30 = 30, m45 = 45, m60 = 60, m90 = 90, h2 = 120, h4 = 240, h8 = 480
    public var id: Int { rawValue }
    public var minutes: Double { Double(rawValue) }
    public var displayName: String { rawValue < 120 ? "\(rawValue) minutes" : "\(rawValue / 60) hours" }
}

public enum ASMRDelivery: String, Codable, Sendable, CaseIterable, Identifiable {
    case whisper, softSpoken
    public var id: String { rawValue }
    public var displayName: String { self == .whisper ? "Whispering" : "Soft speaking" }
    public var style: PerformanceStyle { self == .whisper ? .whispering : .softSpeaking }
}

public enum ASMREnvironment: String, Codable, Sendable, CaseIterable, Identifiable {
    case cozyStudio, hotelSuite, enchantedLibrary, spa, christmasCabin, firstClass, salon, campfire, bedroom, dreamworld, laboratory, rainyWindow
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .cozyStudio: return "Cozy nighttime studio"
        case .hotelSuite: return "Midnight hotel suite"
        case .enchantedLibrary: return "Enchanted library"
        case .spa: return "Multiverse spa"
        case .christmasCabin: return "Christmas cabin"
        case .firstClass: return "First-class cabin"
        case .salon: return "Midnight salon"
        case .campfire: return "Campfire under the stars"
        case .bedroom: return "Quiet bedroom"
        case .dreamworld: return "Dreamworld"
        case .laboratory: return "Trigger laboratory"
        case .rainyWindow: return "Rainy window"
        }
    }
    public var room: RoomPreset {
        switch self {
        case .enchantedLibrary, .dreamworld: return .hall
        case .christmasCabin, .campfire: return .cabin
        case .cozyStudio, .laboratory: return .studio
        default: return .bedroom
        }
    }
    public var ambience: TriggerKind {
        switch self {
        case .cozyStudio: return .rainfall
        case .hotelSuite: return .hotelRoom
        case .enchantedLibrary: return .fireplace
        case .spa: return .flowingWater
        case .christmasCabin: return .snowstorm
        case .firstClass: return .airplaneCabin
        case .salon: return .hotelRoom
        case .campfire: return .fireplace
        case .bedroom: return .rainfall
        case .dreamworld: return .ambientTones
        case .laboratory: return .hotelRoom
        case .rainyWindow: return .rainfall
        }
    }
}

public struct TriggerSetting: Codable, Sendable, Equatable, Identifiable {
    public var kind: TriggerKind
    public var enabled: Bool
    public var gainDB: Float
    public var intensity: Float
    public var variation: Float
    /// Fixed position, or nil to alternate ears.
    public var pan: Float?
    public var id: String { kind.rawValue }
    public init(kind: TriggerKind, enabled: Bool = true, gainDB: Float = 0, intensity: Float = 0.5, variation: Float = 0.5, pan: Float? = nil) {
        self.kind = kind; self.enabled = enabled; self.gainDB = gainDB; self.intensity = intensity; self.variation = variation; self.pan = pan
    }
}

public struct ASMRConfig: Codable, Sendable, Equatable {
    public var title: String
    public var series: String?
    public var episode: Int
    public var format: ASMRFormat
    public var topic: String
    public var scenario: String
    public var environment: ASMREnvironment
    public var delivery: ASMRDelivery
    /// 0.2 (very slow) … 0.6 (normal).
    public var speakingRate: Double
    /// 0 … 1 share of the content that is spoken.
    public var conversationFrequency: Double
    /// 0 … 1 how often trigger blocks occur.
    public var triggerFrequency: Double
    public var triggers: [TriggerSetting]
    public var ambience: TriggerKind?
    public var ambienceGainDB: Float
    public var mic: MicPreset
    public var spatial: SpatialMode
    public var runtime: DurationPreset
    public var ending: EndingBehavior
    public var alternateEars: Bool
    /// Upper bound for newly generated speech, so long sessions stay within device resources.
    public var maxVoiceMinutes: Double
    /// Upper bound for the arranged content section; the rest is extended ambience.
    public var maxContentMinutes: Double
    public var isSimulation: Bool

    public init(title: String, series: String? = nil, episode: Int = 1, format: ASMRFormat, topic: String = "", scenario: String = "",
                environment: ASMREnvironment, delivery: ASMRDelivery = .whisper, speakingRate: Double = 0.38,
                conversationFrequency: Double? = nil, triggerFrequency: Double = 0.5, triggers: [TriggerSetting],
                ambience: TriggerKind? = nil, ambienceGainDB: Float = -16, mic: MicPreset = .stereoASMR, spatial: SpatialMode = .stereo,
                runtime: DurationPreset = .m30, ending: EndingBehavior = .fadeToAmbience, alternateEars: Bool = true,
                maxVoiceMinutes: Double = 20, maxContentMinutes: Double = 60, isSimulation: Bool = false) {
        self.title = title; self.series = series; self.episode = episode; self.format = format; self.topic = topic
        self.scenario = scenario; self.environment = environment; self.delivery = delivery; self.speakingRate = speakingRate
        self.conversationFrequency = conversationFrequency ?? format.defaultConversation; self.triggerFrequency = triggerFrequency
        self.triggers = triggers; self.ambience = ambience ?? environment.ambience; self.ambienceGainDB = ambienceGainDB
        self.mic = mic; self.spatial = spatial; self.runtime = runtime; self.ending = ending; self.alternateEars = alternateEars
        self.maxVoiceMinutes = maxVoiceMinutes; self.maxContentMinutes = maxContentMinutes; self.isSimulation = isSimulation
    }

    public var enabledTriggers: [TriggerSetting] { triggers.filter { $0.enabled && $0.kind.source == .procedural } }
}

public enum ASMRCategory: String, Codable, Sendable, CaseIterable {
    case talk = "Whispered talk shows and podcasts"
    case rolePlay = "Role-play productions"
    case sleep = "Trigger and sleep productions"
}

public struct ASMRShowDefinition: Sendable, Identifiable, Equatable {
    public var code: String
    public var title: String
    public var category: ASMRCategory
    public var summary: String
    public var symbol: String
    public var format: ASMRFormat
    public var environment: ASMREnvironment
    public var triggers: [TriggerKind]
    public var runtime: DurationPreset
    public var performers: Int
    public var isSimulation: Bool
    public var id: String { code }

    public func makeConfig(episode: Int = 1) -> ASMRConfig {
        ASMRConfig(title: title, series: code, episode: episode, format: format, topic: summary, scenario: summary,
                   environment: environment, delivery: format == .softSpokenPodcast ? .softSpoken : .whisper,
                   triggers: triggers.map { TriggerSetting(kind: $0) }, runtime: runtime,
                   ending: runtime.minutes >= 90 ? .fadeToAmbience : .fadeOut, isSimulation: isSimulation)
    }
}

public enum ASMRSlate {
    public static let shows: [ASMRShowDefinition] = [
        .init(code: "A01", title: "Whispers with Zachary", category: .talk, summary: "A quiet late-night chat about the day, travel dreams and small wins.",
              symbol: "moon.stars", format: .whisperedPodcast, environment: .cozyStudio, triggers: [.microphoneBrushing, .pageTurning], runtime: .m30, performers: 1, isSimulation: false),
        .init(code: "A02", title: "The Midnight Couch", category: .talk, summary: "Host and two guests trade gentle stories on a cozy couch, with tapping and brushing between segments.",
              symbol: "sofa", format: .talkShow, environment: .cozyStudio, triggers: [.woodenTapping, .microphoneBrushing, .fabricMovement], runtime: .m60, performers: 3, isSimulation: false),
        .init(code: "A03", title: "Celebrity Whispers", category: .talk, summary: "Original AI guest personalities inspired by entertainment archetypes. Always labeled as a simulation.",
              symbol: "star.bubble", format: .talkShow, environment: .hotelSuite, triggers: [.glassTapping, .softBells], runtime: .m45, performers: 2, isSimulation: true),
        .init(code: "A04", title: "The Sleepover Podcast", category: .talk, summary: "Blanket-fort conversation about favorite movies, snacks and dreams.",
              symbol: "bed.double", format: .whisperedPodcast, environment: .bedroom, triggers: [.blanketMovement, .paperCrinkling], runtime: .m45, performers: 2, isSimulation: false),
        .init(code: "A05", title: "Whispered Confessions", category: .talk, summary: "Fictional, lighthearted confessions about tiny everyday mischief.",
              symbol: "lock.open", format: .whisperedPodcast, environment: .rainyWindow, triggers: [.penWriting, .pageTurning], runtime: .m30, performers: 1, isSimulation: false),
        .init(code: "A06", title: "The ASMR Collaboration Room", category: .talk, summary: "Several performers take turns with their favorite triggers, left and right.",
              symbol: "person.3.sequence", format: .multiPerformer, environment: .cozyStudio, triggers: [.fingertipTapping, .hairBrushing, .handRubbing, .softBells], runtime: .m60, performers: 3, isSimulation: false),
        .init(code: "A07", title: "The Midnight Hotel", category: .rolePlay, summary: "A night concierge checks you in and gets your room ready for sleep.",
              symbol: "key.horizontal", format: .rolePlay, environment: .hotelSuite, triggers: [.keyboardTyping, .paperCrinkling, .softFootsteps], runtime: .m30, performers: 1, isSimulation: false),
        .init(code: "A08", title: "Camp Half-Blood After Dark", category: .rolePlay, summary: "Original demigod-camp counselors tell quiet stories by the campfire (original characters only).",
              symbol: "flame", format: .characterRolePlay, environment: .campfire, triggers: [.fireplace, .forest, .pageTurning], runtime: .m45, performers: 2, isSimulation: false),
        .init(code: "A09", title: "The Enchanted Library", category: .rolePlay, summary: "A gentle librarian helps you find a book that reads itself to sleep.",
              symbol: "books.vertical", format: .rolePlay, environment: .enchantedLibrary, triggers: [.pageTurning, .bookHandling, .pencilWriting], runtime: .m45, performers: 1, isSimulation: false),
        .init(code: "A10", title: "The Multiverse Spa", category: .rolePlay, summary: "A spa attendant from another dimension prepares a calming treatment.",
              symbol: "drop", format: .rolePlay, environment: .spa, triggers: [.liquidPouring, .handRubbing, .softBells], runtime: .m30, performers: 1, isSimulation: false),
        .init(code: "A11", title: "First Class Dreams", category: .rolePlay, summary: "A night flight attendant settles you in for a long, smooth journey.",
              symbol: "airplane", format: .rolePlay, environment: .firstClass, triggers: [.fabricMovement, .liquidPouring, .paperCrinkling], runtime: .m60, performers: 1, isSimulation: false),
        .init(code: "A12", title: "Hollywood Personal Assistant", category: .rolePlay, summary: "Your calm assistant reviews tomorrow's fictional premiere schedule.",
              symbol: "calendar", format: .rolePlay, environment: .hotelSuite, triggers: [.keyboardTyping, .penWriting, .pageTurning], runtime: .m30, performers: 1, isSimulation: false),
        .init(code: "A13", title: "The Christmas Cabin", category: .rolePlay, summary: "Snow outside, a crackling fire inside, and gift-wrapping by the tree.",
              symbol: "snowflake", format: .rolePlay, environment: .christmasCabin, triggers: [.paperCrinkling, .fireplace, .softBells], runtime: .m45, performers: 2, isSimulation: false),
        .init(code: "A14", title: "The Midnight Salon", category: .rolePlay, summary: "A late-night haircut and brushing appointment.",
              symbol: "scissors", format: .rolePlay, environment: .salon, triggers: [.haircut, .hairBrushing, .liquidPouring], runtime: .m30, performers: 1, isSimulation: false),
        .init(code: "A15", title: "Trigger Laboratory", category: .sleep, summary: "A tour of the trigger library, one sound at a time.",
              symbol: "flask", format: .triggerOnly, environment: .laboratory,
              triggers: [.woodenTapping, .glassTapping, .plasticTapping, .fabricScratching, .microphoneBrushing, .paperCrinkling, .softBells], runtime: .m30, performers: 0, isSimulation: false),
        .init(code: "A16", title: "Between Two Whispers", category: .sleep, summary: "Two performers whisper from the left and right ear in turn.",
              symbol: "ear", format: .multiPerformer, environment: .bedroom, triggers: [.handRubbing, .microphoneBrushing], runtime: .m45, performers: 2, isSimulation: false),
        .init(code: "A17", title: "Dreamworld Stories", category: .sleep, summary: "Slow whispered bedtime stories that drift into ambient tones.",
              symbol: "sparkles", format: .bedtimeStory, environment: .dreamworld, triggers: [.ambientTones, .softBells], runtime: .h2, performers: 1, isSimulation: false),
        .init(code: "A18", title: "Eight Hours of Serenity", category: .sleep, summary: "A short whispered welcome, gentle triggers, then rain and wind through the night.",
              symbol: "zzz", format: .overnight, environment: .rainyWindow, triggers: [.rainfall, .gentleWind, .softBells], runtime: .h8, performers: 1, isSimulation: false),
    ]

    public static func show(_ code: String) -> ASMRShowDefinition? { shows.first { $0.code == code } }
}

// MARK: - Template script library (used when no language model is available; labeled as templates)

public enum ASMRScriptLibrary {
    static let openers = [
        "Hi. Welcome in. Get comfortable, and let your shoulders drop a little.",
        "Hey there. It's late, the world is quiet, and you don't have anything left to do tonight.",
        "Welcome back. I saved you the comfy spot. Let's slow everything down together.",
        "Shh, it's okay. You made it to the end of the day. Let's just breathe for a moment.",
    ]
    static let transitions = [
        "Let's try something a little different now.",
        "I'm going to move a little closer for this one.",
        "Just listen. You don't have to do anything at all.",
        "Let's switch sides for a moment.",
        "Nice and slow now.",
    ]
    static let calm = [
        "Breathe in slowly… and let it go.",
        "You did enough today. More than enough.",
        "Let your eyes get heavy. There's nowhere to be.",
        "Notice how warm and heavy your hands feel.",
        "Every sound is a little softer than the one before.",
        "If a thought drifts in, let it drift right back out.",
        "Your only job right now is to rest.",
        "Relax your jaw, your forehead, the space between your eyes.",
    ]
    static let conversation = [
        "So tell me, what was the best little moment of your day?",
        "I keep thinking about road trips at night, when the highway is empty and the music is low.",
        "Do you ever plan a whole trip in your head just to fall asleep? I do that all the time.",
        "My favorite kind of rain is the kind you can hear but not see.",
        "Someday I want to watch the northern lights from a quiet cabin.",
        "Honestly, the best snacks are the ones you eat at midnight.",
        "I think small kindnesses are the ones people remember the longest.",
        "What would your perfect slow morning look like?",
    ]
    static let story = [
        "Once, in a town where the streetlights hummed lullabies, there lived a lighthouse keeper who collected quiet sounds.",
        "Every evening she climbed the spiral stairs, one slow step at a time, counting them in a whisper.",
        "At the top, she opened a small wooden box, and inside were the softest sounds in the world.",
        "There was the sound of snow landing on a mitten, and the sound of a page turning in an empty library.",
        "She would play them for the ships far out at sea, so the sailors could sleep.",
        "And tonight, she saved one just for you.",
    ]
    static let closers = [
        "That's all for tonight. Stay as long as you like. Sleep well.",
        "I'll leave the rain on for you. Goodnight.",
        "Thank you for spending the evening with me. Rest now.",
    ]
    static func triggerIntro(_ k: TriggerKind) -> String {
        switch k {
        case .woodenTapping: return "I found this little wooden box. Listen… tap, tap."
        case .glassTapping: return "Here's a glass. Just the tips of my nails, very gently."
        case .plasticTapping: return "This one is plastic. It's a bit crisper."
        case .fingertipTapping: return "Just my fingertips now. Soft little taps."
        case .pageTurning, .bookHandling: return "Let me find the right page for you."
        case .pencilWriting, .penWriting: return "I'm going to write you a little note while you rest."
        case .microphoneBrushing: return "Now the soft brush, slowly across the microphone."
        case .hairBrushing: return "Let me brush your hair, nice and slow."
        case .haircut: return "Just a tiny trim. Hold still… perfect."
        case .keyboardTyping: return "I'll get you checked in. One moment."
        case .paperCrinkling: return "Let's unwrap this together. Listen to the paper."
        case .liquidPouring: return "I'll pour you something warm."
        case .handRubbing: return "Let me warm my hands first."
        case .softBells: return "A few soft bells to clear the air."
        case .fabricMovement, .blanketMovement: return "Let me fix this blanket for you."
        default: return "Listen to this one."
        }
    }
    static func rolePlay(_ e: ASMREnvironment) -> [String] {
        switch e {
        case .hotelSuite: return ["Good evening, and welcome to the Midnight Hotel. Your room is ready.", "I've turned down the bed and dimmed the lights for you.", "If you need anything at all tonight, I'll be right downstairs."]
        case .enchantedLibrary: return ["Welcome to the library. Everyone else has gone home, so we have it to ourselves.", "This shelf only appears after midnight. The books here read themselves.", "Pick any one you like. Let it whisper to you."]
        case .spa: return ["Welcome to the spa between worlds. Today's treatment is pure calm.", "This oil was made from starlight, or so they tell me.", "Just relax. I'll take care of everything."]
        case .christmasCabin: return ["Come in from the snow. The fire's already going.", "I'm wrapping the last few presents. Want to help me tie the ribbons?", "Listen to the wind outside. We're perfectly warm in here."]
        case .firstClass: return ["Good evening, and welcome aboard. We'll be flying through the night.", "Here's a warm blanket and a pillow for you.", "The cabin lights are going down now. Sleep well, we'll wake you before landing."]
        case .salon: return ["Welcome in. Late appointments are my favorite, it's so quiet.", "Let's start with a gentle brush.", "Just close your eyes. I'll tell you when we're done."]
        case .campfire: return ["Pull up a log. The fire's just right tonight.", "Every counselor here has one favorite story. Here's mine.", "Listen to the forest. Even the crickets are getting sleepy."]
        default: return ["You're safe here. Everything is taken care of.", "Let me get things ready for you.", "There we go. Perfect."]
        }
    }

    static func pick(_ a: [String], _ i: Int) -> String { a[((i % a.count) + a.count) % a.count] }
}

// MARK: - Planner

public struct ASMRPlanSummary: Sendable, Equatable {
    public var targetSeconds: Double
    public var contentSeconds: Double
    public var plannedVoiceSeconds: Double
    public var plannedTriggerSeconds: Double
    public var extendedAmbienceSeconds: Double
    public var dialogueSegments: Int
}

public enum ASMRPlanner {
    /// Speaking speed for whispered / soft delivery, words per minute.
    static func wordsPerMinute(_ rate: Double) -> Double { 70 + 160 * rate }

    public static func estimateSeconds(_ text: String, rate: Double) -> Double {
        Double(text.split { $0.isWhitespace }.count) / wordsPerMinute(rate) * 60 + 0.6
    }

    /// Builds a production document whose dialogue uses template lines. The app can
    /// replace the text with language-model writing before rendering.
    public static func plan(_ c: ASMRConfig, cast: [CastMember], seed: Int = 0) -> (ProductionDocument, ASMRPlanSummary) {
        let target = c.runtime.minutes * 60
        let content = min(target, c.maxContentMinutes * 60)
        let speakers = cast.filter { $0.role != .contestant }
        let voiceShare = speakers.isEmpty ? 0 : min(1, max(0, c.conversationFrequency))
        let voiceBudget = min(content * voiceShare, c.maxVoiceMinutes * 60)
        let triggers = c.enabledTriggers
        let triggerBlock: Double = 40 + 80 * (1 - c.triggerFrequency)   // more frequent = shorter, more numerous blocks
        var segs: [ProductionSegment] = []
        var t = 0.0, voice = 0.0, trig = 0.0
        var lineIndex = seed, speakerIndex = 0, triggerIndex = 0
        var ear: Float = -0.75

        func nextSpeaker() -> CastMember? {
            guard !speakers.isEmpty else { return nil }
            defer { speakerIndex += 1 }
            return speakers[speakerIndex % speakers.count]
        }

        func say(_ text: String, _ who: CastMember?, overlaps: [TriggerKind] = []) {
            guard let who else { return }
            let secs = estimateSeconds(text, rate: c.speakingRate)
            var pan: Float = who.pan
            if c.alternateEars && speakers.count == 1 { pan = ear; ear = -ear }
            segs.append(ProductionSegment(kind: .dialogue, speakerID: who.id, text: text, style: c.delivery.style,
                                          triggers: overlaps, plannedSeconds: secs, overlapsDialogue: !overlaps.isEmpty, pan: pan))
            t += secs + 0.35
            voice += secs
        }

        func triggerBlockSegment(_ preferred: [TriggerKind]) {
            guard !triggers.isEmpty else { return }
            let pool = preferred.isEmpty ? triggers.map(\.kind) : preferred.filter { k in triggers.contains { $0.kind == k } }
            let usable = pool.isEmpty ? triggers.map(\.kind) : pool
            let k = usable[triggerIndex % usable.count]
            triggerIndex += 1
            let setting = triggers.first { $0.kind == k }
            var seg = ProductionSegment(kind: .triggers, triggers: [k], plannedSeconds: triggerBlock, gainDB: setting?.gainDB ?? 0)
            if let p = setting?.pan { seg.pan = p } else if c.alternateEars { seg.pan = ear; seg.panEnd = -ear; ear = -ear }
            segs.append(seg)
            t += triggerBlock + 0.35
            trig += triggerBlock
        }

        // Opening
        if let host = speakers.first, voiceBudget > 0 {
            say(ASMRScriptLibrary.pick(ASMRScriptLibrary.openers, lineIndex), host)
            lineIndex += 1
            if c.format == .rolePlay || c.format == .characterRolePlay {
                for line in ASMRScriptLibrary.rolePlay(c.environment) { say(line, host) }
            }
        }

        // Body: alternate dialogue and triggers until the content section is full.
        var guardCount = 0
        // Stop early enough that the last voice+trigger round still fits in the content window.
        let reserve = triggers.isEmpty ? 25.0 : triggerBlock + 25
        while t < content - reserve && guardCount < 2_000 {
            guardCount += 1
            let wantVoice = voice < voiceBudget && (triggers.isEmpty || voice / max(t, 1) < voiceShare + 0.05)
            if wantVoice, let who = nextSpeaker() {
                let lines: [String]
                switch c.format {
                case .bedtimeStory: lines = [ASMRScriptLibrary.pick(ASMRScriptLibrary.story, lineIndex), ASMRScriptLibrary.pick(ASMRScriptLibrary.story, lineIndex + 1)]
                case .whisperedPodcast, .softSpokenPodcast, .talkShow, .multiPerformer, .conversationAndTriggers:
                    lines = [ASMRScriptLibrary.pick(ASMRScriptLibrary.conversation, lineIndex), ASMRScriptLibrary.pick(ASMRScriptLibrary.calm, lineIndex)]
                default:
                    lines = [ASMRScriptLibrary.pick(ASMRScriptLibrary.calm, lineIndex), ASMRScriptLibrary.pick(ASMRScriptLibrary.transitions, lineIndex)]
                }
                lineIndex += 2
                for l in lines where voice < voiceBudget { say(l, who) }
                if !triggers.isEmpty && voice < voiceBudget {
                    let k = who.preferredTriggers.first { k in triggers.contains { $0.kind == k } } ?? triggers[triggerIndex % triggers.count].kind
                    say(ASMRScriptLibrary.triggerIntro(k), who)
                    triggerBlockSegment(who.preferredTriggers.isEmpty ? [k] : who.preferredTriggers)
                }
            } else if !triggers.isEmpty {
                triggerBlockSegment([])
            } else {
                break
            }
        }
        if let host = speakers.first, voiceBudget > 0 {
            say(ASMRScriptLibrary.pick(ASMRScriptLibrary.closers, seed), host)
        }

        var mix = MixSettings(mic: c.mic, room: c.environment.room, spatial: c.spatial, compression: true, ceilingDB: -6,
                              masterFadeOut: c.ending == .hardStop ? 0 : (target >= 3_600 ? 120 : 10))
        mix.trackGainDB = ["voice": 0, "triggers": -4, "ambience": 0]
        var doc = ProductionDocument(division: .asmr, title: c.title, showID: c.series, episode: c.episode,
                                     topic: c.topic.isEmpty ? c.format.displayName : c.topic,
                                     summary: c.scenario, cast: speakers, segments: segs, mix: mix, ambience: c.ambience,
                                     ambienceGainDB: c.ambienceGainDB, targetMinutes: c.runtime.minutes, ending: c.ending,
                                     isSimulation: c.isSimulation, author: .template, artworkSymbol: "moon.zzz")
        doc.stage = .writersRoom
        doc.triggerSettings = c.triggers
        let extended = max(0, target - t)
        let summary = ASMRPlanSummary(targetSeconds: target, contentSeconds: t, plannedVoiceSeconds: voice,
                                      plannedTriggerSeconds: trig, extendedAmbienceSeconds: c.ending == .fadeToAmbience || c.ending == .silentEnding ? extended : 0,
                                      dialogueSegments: segs.filter { $0.kind == .dialogue }.count)
        return (doc, summary)
    }

    /// Prompt for the on-device language model (Writers' Room) to rewrite template lines.
    public static func writersRoomPrompt(_ c: ASMRConfig, cast: [CastMember], lines: Int) -> String {
        let names = cast.map { "\($0.name)\($0.character.map { " as \($0)" } ?? "") (\($0.personality))" }.joined(separator: "; ")
        return """
        Write \(lines) short lines for a calm, sleepy ASMR \(c.format.displayName.lowercased()) titled "\(c.title)".
        Setting: \(c.environment.displayName). Topic: \(c.topic.isEmpty ? c.scenario : c.topic).
        Performers: \(names).
        Rules: gentle, kind and slow; one or two sentences per line; no sudden excitement, no loud words, no real-person claims.
        Format every line as NAME: text
        """
    }
}

// MARK: - Sound effects (procedural)

public enum EffectSynth {
    public static func render(_ e: SoundEffect, seconds: Double, sampleRate sr: Int, seed: UInt64 = 7) -> [Float] {
        let n = max(1, Int(seconds * Double(sr)))
        var out = [Float](repeating: 0, count: n)
        var rnd = NoiseSource(seed: seed)
        switch e {
        case .applause:
            var bp = Biquad(.bandPass, frequency: 1_800, q: 0.7, sampleRate: sr)
            var impulses = [Float](repeating: 0, count: n)
            for i in 0..<n {
                let x: Float = Float(i) / Float(n)
                let density: Float = (1 - exp(-x * 12)) * (1 - x * 0.8) * 0.02
                if rnd.chance(density) { impulses[i] = rnd.range(0.4...1) }
            }
            var env: Float = 0
            for i in 0..<n {
                env = max(impulses[i], env * 0.996)
                out[i] = bp.process(rnd.white()) * env
            }
        case .audienceMurmur:
            for v in 0..<5 {
                var bp = Biquad(.bandPass, frequency: 350 + Float(v) * 180, q: 2, sampleRate: sr)
                let rate: Float = 3 + Float(v) * 0.7
                let phase: Float = rnd.uniform() * 6
                for i in 0..<n {
                    let t: Float = Float(i) / Float(sr)
                    let am: Float = max(0, sin(2 * Float.pi * rate * t + phase))
                    out[i] += bp.process(rnd.white()) * am * 0.4
                }
            }
        case .chime:
            for (k, f) in [Float(880), 1_318.5].enumerated() {
                let start = Int(Float(k) * 0.12 * Float(sr))
                guard start < n else { continue }
                for i in 0..<(n - start) {
                    let t: Float = Float(i) / Float(sr)
                    out[start + i] += sin(2 * Float.pi * f * t) * exp(-t * 3) * 0.4
                }
            }
        case .buzzer:
            var lp = Biquad(.lowPass, frequency: 900, sampleRate: sr)
            for i in 0..<n {
                let t: Float = Float(i) / Float(sr)
                let sq: Float = sin(2 * Float.pi * 170 * t) > 0 ? 0.3 : -0.3
                let env: Float = min(1, t * 50) * min(1, Float(n - i) / Float(sr) * 20)
                out[i] = lp.process(sq) * env
            }
        case .drumroll:
            var lp = Biquad(.lowPass, frequency: 2_500, sampleRate: sr)
            let hit = Int(0.045 * Float(sr))
            for i in 0..<n {
                let local: Float = Float(i % max(hit, 1)) / Float(sr)
                let cres: Float = 0.3 + 0.7 * Float(i) / Float(n)
                out[i] = lp.process(rnd.white()) * exp(-local * 60) * cres
            }
        case .whoosh:
            var bp = Biquad(.bandPass, frequency: 300, q: 1.5, sampleRate: sr)
            for i in 0..<n {
                let x: Float = Float(i) / Float(n)
                if i % 128 == 0 { bp.set(.bandPass, frequency: 300 + 3_000 * x, q: 1.5, sampleRate: sr) }
                out[i] = bp.process(rnd.white()) * sin(Float.pi * x) * 1.5
            }
        }
        let peak = out.reduce(0) { max($0, abs($1)) }
        if peak > 0 { let g: Float = 0.5 / peak; for i in 0..<n { out[i] *= g } }
        return out
    }
}
