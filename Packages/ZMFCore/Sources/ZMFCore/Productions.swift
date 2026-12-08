import Foundation

// MARK: - Speakers & podcasts

public struct SpeakerPersona: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    /// Identifier understood by the app's voice router (system voice id, clone profile id…).
    public var voiceID: String
    public var personality: String
    public var speakingStyle: String
    public var humor: Int
    public var role: String
    public var topics: [String]
    public var relationship: String
    /// Preferred words per turn.
    public var turnLength: Int

    public init(id: UUID = UUID(), name: String, voiceID: String = "system", personality: String = "curious and warm",
                speakingStyle: String = "conversational", humor: Int = 5, role: String = "co-host", topics: [String] = [],
                relationship: String = "longtime co-hosts", turnLength: Int = 45) {
        self.id = id
        self.name = name
        self.voiceID = voiceID
        self.personality = personality
        self.speakingStyle = speakingStyle
        self.humor = humor
        self.role = role
        self.topics = topics
        self.relationship = relationship
        self.turnLength = turnLength
    }
}

public enum PodcastFormat: String, Codable, Sendable, CaseIterable, Identifiable {
    case twoPerson, panel, interview, debate, entertainmentNews, filmReview, comedy, educational
    case fictionalRoundtable, roadTrip, storytelling, holidaySpecial
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .twoPerson: return "Two-person conversation"
        case .panel: return "Panel discussion"
        case .interview: return "Interview"
        case .debate: return "Debate"
        case .entertainmentNews: return "Entertainment news"
        case .filmReview: return "Film review"
        case .comedy: return "Comedy"
        case .educational: return "Educational discussion"
        case .fictionalRoundtable: return "Fictional roundtable"
        case .roadTrip: return "Road trip conversation"
        case .storytelling: return "Storytelling"
        case .holidaySpecial: return "Holiday special"
        }
    }

    public var direction: String {
        switch self {
        case .debate: return "Speakers hold clearly different positions and challenge each other's arguments respectfully."
        case .interview: return "The first speaker interviews the others with follow-up questions."
        case .comedy: return "Keep it playful with quick back-and-forth and original jokes."
        case .educational: return "Explain ideas clearly with concrete examples; correct misconceptions."
        case .filmReview: return "Discuss story, performances and craft; give distinct opinions."
        case .entertainmentNews: return "Discuss only facts provided by the user; label speculation as opinion and never invent news."
        default: return "Natural conversation with distinct perspectives."
        }
    }
}

public enum EpisodePlanner {
    public static let wordsPerMinute = 150.0

    public struct Plan: Codable, Sendable, Equatable {
        public var targetMinutes: Double
        public var targetWords: Int
        public var sections: Int
        public var wordsPerSection: Int
    }

    public static func plan(minutes: Double) -> Plan {
        let words = Int(max(1, minutes) * wordsPerMinute)
        let sections = max(2, min(30, Int((minutes / 4).rounded(.up)) + 1))
        return Plan(targetMinutes: minutes, targetWords: words, sections: sections, wordsPerSection: max(80, words / sections))
    }

    public static func estimatedSeconds(words: Int) -> Double { Double(words) / wordsPerMinute * 60 }
}

public struct ScriptLine: Codable, Sendable, Equatable {
    public var speaker: String
    public var text: String
    public var wordCount: Int { text.split { $0.isWhitespace }.count }
}

public enum ScriptParser {
    /// Parses "NAME: line" output and keeps only lines from known speakers.
    public static func parse(_ raw: String, speakers: [String]) -> [ScriptLine] {
        let lookup = Dictionary(speakers.map { ($0.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        var out: [ScriptLine] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: "*-•# "))
            guard let colon = line.firstIndex(of: ":") else {
                // continuation of the previous speaker's turn
                if !line.isEmpty, var last = out.popLast() { last.text += " " + line; out.append(last) }
                continue
            }
            let name = line[..<colon].replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            let text = line[line.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: "* ").union(.whitespaces))
            let key = name.lowercased()
            let match = lookup[key] ?? speakers.first { key.hasPrefix($0.lowercased()) || $0.lowercased().hasPrefix(key) && key.count >= 3 }
            if let m = match, !text.isEmpty {
                out.append(ScriptLine(speaker: m, text: stripStageDirections(text)))
            }
        }
        return out.filter { !$0.text.isEmpty }
    }

    static func stripStageDirections(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"\((?!laughs\)|laughing\))[^)]*\)"#, options: [.caseInsensitive]) else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
            .trimmingCharacters(in: .whitespaces)
    }
}

/// Rejects lines that repeat earlier content or re-introduce the show.
public struct RepetitionGuard: Sendable {
    public var threshold: Double
    private var seen: [Set<String>] = []
    private var introduced = false

    public init(threshold: Double = 0.55) { self.threshold = threshold }

    static func trigrams(_ s: String) -> Set<String> {
        let w = s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard w.count >= 3 else { return Set(w) }
        return Set((0..<(w.count - 2)).map { "\(w[$0]) \(w[$0 + 1]) \(w[$0 + 2])" })
    }

    static let introMarkers = ["welcome to", "welcome back to", "i'm your host", "my name is", "joining me today"]

    public mutating func accept(_ line: ScriptLine) -> Bool {
        let lower = line.text.lowercased()
        if Self.introMarkers.contains(where: { lower.contains($0) }) {
            if introduced { return false }
            introduced = true
        }
        let g = Self.trigrams(line.text)
        if g.count >= 3 {
            for prior in seen {
                let inter = Double(g.intersection(prior).count)
                let uni = Double(g.union(prior).count)
                if uni > 0 && inter / uni >= threshold { return false }
            }
        }
        seen.append(g)
        return true
    }

    public mutating func filter(_ lines: [ScriptLine]) -> [ScriptLine] { lines.filter { accept($0) } }
}

public enum PromptBuilder {
    public static func podcastSystemPrompt() -> String {
        """
        You write scripts for original, clearly fictional AI-generated audio shows. \
        Output only dialogue lines in the form NAME: text. No stage directions except (laughs). \
        Never claim real people said things. Never present invented news as fact. \
        Avoid repeating earlier points, greetings or introductions.
        """
    }

    public static func outlinePrompt(topic: String, format: PodcastFormat, sections: Int) -> String {
        "Create an outline of exactly \(sections) numbered section titles for a \(format.displayName.lowercased()) about: \(topic). One short title per line, no other text."
    }

    public static func sectionPrompt(topic: String, format: PodcastFormat, speakers: [SpeakerPersona], outline: [String],
                                     sectionIndex: Int, words: Int, recent: [ScriptLine]) -> String {
        var p = "Show topic: \(topic)\nFormat: \(format.displayName). \(format.direction)\nSpeakers:\n"
        for s in speakers {
            p += "- \(s.name): \(s.role); personality: \(s.personality); style: \(s.speakingStyle); humor \(s.humor)/10"
            if !s.topics.isEmpty { p += "; interests: \(s.topics.joined(separator: ", "))" }
            p += "; about \(s.turnLength) words per turn.\n"
        }
        if speakers.count > 1 { p += "Relationship: \(speakers[0].relationship).\n" }
        p += "Outline: " + outline.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " ") + "\n"
        p += "Write section \(sectionIndex + 1): \"\(outline[min(sectionIndex, outline.count - 1)])\", about \(words) words total. "
        if sectionIndex == 0 { p += "Open the show once. " } else { p += "Do not greet or re-introduce the show. " }
        if sectionIndex == outline.count - 1 { p += "End with a brief sign-off. " }
        if !recent.isEmpty {
            p += "\nThe conversation so far ended with:\n" + recent.suffix(6).map { "\($0.speaker): \($0.text)" }.joined(separator: "\n")
        }
        return p
    }

    public static func radioSegmentPrompt(station: RadioStation, kind: ProgramBlockKind, hosts: [SpeakerPersona], context: String) -> String {
        var p = "Station: \(station.callsign) — \(station.name). \(station.tagline)\nSegment: \(kind.displayName). \(kind.direction)\n"
        p += "Hosts: " + hosts.map { "\($0.name) (\($0.personality))" }.joined(separator: ", ") + "\n"
        if !context.isEmpty { p += "Context: \(context)\n" }
        p += "Write about \(Int(kind.defaultSeconds / 60 * EpisodePlanner.wordsPerMinute)) words as NAME: text lines."
        return p
    }
}

// MARK: - Radio

public enum ProgramBlockKind: String, Codable, Sendable, CaseIterable {
    case stationID, talk, music, trivia, story, travelUpdate, fictionalAd, landmark, audiobook, arrival

    public var displayName: String {
        switch self {
        case .stationID: return "Station ID"
        case .talk: return "Talk segment"
        case .music: return "Music"
        case .trivia: return "Trivia"
        case .story: return "Audio story"
        case .travelUpdate: return "Journey update"
        case .fictionalAd: return "Fictional ad (labeled)"
        case .landmark: return "Landmark narration"
        case .audiobook: return "Audiobook chapter"
        case .arrival: return "Arrival announcement"
        }
    }

    public var direction: String {
        switch self {
        case .stationID: return "A short, punchy station identification."
        case .talk: return "Hosts discuss the theme with distinct opinions."
        case .trivia: return "Hosts ask the listener three trivia questions with answers after a pause."
        case .story: return "Tell a short original story."
        case .fictionalAd: return "A comedic advertisement for a made-up product. Begin with: 'This is a fictional advertisement.'"
        case .travelUpdate: return "Summarize only the journey facts given in the context."
        case .landmark: return "Describe only the place facts given in the context; do not invent details."
        case .arrival: return "Celebrate arriving at the destination."
        case .music, .audiobook: return ""
        }
    }

    public var defaultSeconds: Double {
        switch self {
        case .stationID: return 15
        case .talk: return 240
        case .music: return 150
        case .trivia: return 120
        case .story: return 300
        case .travelUpdate: return 30
        case .fictionalAd: return 30
        case .landmark: return 60
        case .audiobook: return 900
        case .arrival: return 20
        }
    }

    public var needsLanguageModel: Bool { self != .music && self != .audiobook }
}

public struct RadioStation: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var callsign: String
    public var name: String
    public var tagline: String
    public var symbol: String
    public var musicPreset: MusicPreset
    public var hosts: [SpeakerPersona]
    /// Relative weights for the scheduler.
    public var mix: [ProgramBlockKind: Double]

    public init(id: UUID = UUID(), callsign: String, name: String, tagline: String, symbol: String, musicPreset: MusicPreset,
                hosts: [SpeakerPersona], mix: [ProgramBlockKind: Double]) {
        self.id = id
        self.callsign = callsign
        self.name = name
        self.tagline = tagline
        self.symbol = symbol
        self.musicPreset = musicPreset
        self.hosts = hosts
        self.mix = mix
    }

    public static func defaults() -> [RadioStation] {
        func host(_ n: String, _ p: String) -> SpeakerPersona { SpeakerPersona(name: n, personality: p) }
        let talky: [ProgramBlockKind: Double] = [.talk: 3, .music: 2, .trivia: 1, .fictionalAd: 0.5]
        let musical: [ProgramBlockKind: Double] = [.music: 4, .talk: 1, .stationID: 1]
        return [
            RadioStation(callsign: "ZMF 01", name: "The Midnight Drive", tagline: "Late-night roads, synth and stories.", symbol: "moon.stars.fill", musicPreset: .electronic, hosts: [host("Nova", "calm, poetic night owl")], mix: musical),
            RadioStation(callsign: "ZMF 02", name: "The AI Talk Show", tagline: "Big conversations, zero filler.", symbol: "mic.fill", musicPreset: .pop, hosts: [host("Max", "sharp, witty debater"), host("Rae", "warm, thoughtful skeptic")], mix: talky),
            RadioStation(callsign: "ZMF 03", name: "Christmas FM", tagline: "Holiday cheer all year.", symbol: "snowflake", musicPreset: .christmas, hosts: [host("Holly", "festive and bubbly")], mix: [.music: 4, .story: 1, .stationID: 1]),
            RadioStation(callsign: "ZMF 04", name: "Hollywood Insider", tagline: "Film talk and fictional red-carpet fun.", symbol: "film.fill", musicPreset: .cinematic, hosts: [host("Jax", "film buff"), host("Mira", "critic with strong takes")], mix: talky),
            RadioStation(callsign: "ZMF 05", name: "StoryWorld", tagline: "Original stories for the road.", symbol: "book.fill", musicPreset: .ambient, hosts: [host("Sage", "gentle storyteller")], mix: [.story: 4, .music: 1]),
            RadioStation(callsign: "ZMF 06", name: "Adventure Radio", tagline: "Explore everything.", symbol: "mountain.2.fill", musicPreset: .orchestral, hosts: [host("Rex", "enthusiastic explorer")], mix: [.talk: 2, .landmark: 2, .music: 2, .trivia: 1]),
            RadioStation(callsign: "ZMF 07", name: "Throwback Radio", tagline: "Nostalgic grooves and memories.", symbol: "opticaldisc.fill", musicPreset: .acoustic, hosts: [host("Dee", "nostalgic and funny")], mix: musical),
            RadioStation(callsign: "ZMF 08", name: "ZMF Newsroom", tagline: "Your saved articles, read aloud. No invented headlines.", symbol: "newspaper.fill", musicPreset: .ambient, hosts: [host("Quinn", "precise news anchor")], mix: [.talk: 3, .travelUpdate: 1]),
            RadioStation(callsign: "ZMF 09", name: "Relaxation Radio", tagline: "Breathe, slow down, unwind.", symbol: "leaf.fill", musicPreset: .relaxation, hosts: [host("Luna", "soothing guide")], mix: [.music: 5, .story: 1]),
            RadioStation(callsign: "ZMF 10", name: "Road Trip FM", tagline: "Miles of music, trivia and fun.", symbol: "car.fill", musicPreset: .roadTrip, hosts: [host("Ace", "high-energy road buddy"), host("Kit", "dry humor navigator")], mix: [.music: 3, .talk: 2, .trivia: 2, .travelUpdate: 1, .fictionalAd: 0.5]),
        ]
    }
}

public struct ProgramBlock: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var kind: ProgramBlockKind
    public var targetSeconds: Double
    public init(id: UUID = UUID(), kind: ProgramBlockKind, targetSeconds: Double) {
        self.id = id
        self.kind = kind
        self.targetSeconds = targetSeconds
    }
}

/// Builds a program that approximately fills a journey and adapts when the ETA changes.
public enum JourneyScheduler {
    public static func plan(durationSeconds: Double, station: RadioStation, includeAudiobook: Bool = false,
                            seed: UInt64 = 1) -> [ProgramBlock] {
        var rng = SeededRandom(seed: seed)
        var blocks: [ProgramBlock] = [ProgramBlock(kind: .stationID, targetSeconds: ProgramBlockKind.stationID.defaultSeconds)]
        let arrival = ProgramBlockKind.arrival.defaultSeconds
        var remaining = durationSeconds - blocks[0].targetSeconds - arrival
        var weights = station.mix.filter { $0.value > 0 && $0.key != .arrival && $0.key != .stationID }
        if includeAudiobook { weights[.audiobook] = 1 }
        if weights.isEmpty { weights = [.music: 1] }
        let kinds = weights.keys.sorted { $0.rawValue < $1.rawValue }
        let total = weights.values.reduce(0, +)
        var last: ProgramBlockKind?
        var sinceUpdate = 0.0
        while remaining > 20 {
            if durationSeconds > 1800 && sinceUpdate > 1800 {
                blocks.append(ProgramBlock(kind: .travelUpdate, targetSeconds: 30))
                remaining -= 30; sinceUpdate = 0
                continue
            }
            var pick = kinds[0]
            for _ in 0..<4 {
                var r = Double(rng.next() % 10_000) / 10_000 * total
                for k in kinds {
                    r -= weights[k] ?? 0
                    if r <= 0 { pick = k; break }
                }
                if pick != last || kinds.count == 1 { break }
            }
            let len = min(pick.defaultSeconds, remaining)
            blocks.append(ProgramBlock(kind: pick, targetSeconds: len))
            remaining -= len
            sinceUpdate += len
            last = pick
        }
        blocks.append(ProgramBlock(kind: .arrival, targetSeconds: arrival))
        return blocks
    }

    /// Keeps blocks already played, then re-plans the rest for the new remaining time.
    public static func adjust(_ blocks: [ProgramBlock], playedCount: Int, newRemainingSeconds: Double, station: RadioStation) -> [ProgramBlock] {
        let kept = Array(blocks.prefix(playedCount))
        var tail = plan(durationSeconds: newRemainingSeconds, station: station, seed: UInt64(playedCount + 7))
        tail.removeFirst() // no second station ID mid-journey
        return kept + tail
    }
}
