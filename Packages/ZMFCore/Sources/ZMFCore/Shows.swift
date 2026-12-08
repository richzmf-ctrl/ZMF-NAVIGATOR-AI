import Foundation

// MARK: - ZMF Originals: talk shows and podcasts

public enum ShowGenre: String, Codable, Sendable, CaseIterable, Identifiable {
    case lateNight, entertainment, sciFi, conversation, gameShow, holiday, interview, travel, music, film, world, comedy
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .lateNight: return "Late night"
        case .entertainment: return "Entertainment"
        case .sciFi: return "Sci-fi & fantasy"
        case .conversation: return "Conversation"
        case .gameShow: return "Game show"
        case .holiday: return "Holiday"
        case .interview: return "Interview"
        case .travel: return "Travel"
        case .music: return "Music"
        case .film: return "Film & TV"
        case .world: return "World culture"
        case .comedy: return "Comedy"
        }
    }
}

/// A recurring guest personality. Celebrity-inspired guests are original characters and always simulations.
public struct GuestProfile: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var personality: String
    public var expertise: String
    public var isSimulation: Bool
    public init(id: String = UUID().uuidString, name: String, personality: String, expertise: String, isSimulation: Bool = false) {
        self.id = id; self.name = name; self.personality = personality; self.expertise = expertise; self.isSimulation = isSimulation
    }
}

public struct ShowDefinition: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var summary: String
    public var genre: ShowGenre
    public var symbol: String
    public var hostName: String
    public var hostPersonality: String
    public var guests: [GuestProfile]
    public var runtimeMinutes: Double
    public var theme: MusicPreset
    public var hasStudioAudience: Bool
    /// A game played during each episode, if any.
    public var game: GameKind?
    public var isUserCreated: Bool

    public init(id: String, title: String, summary: String, genre: ShowGenre, symbol: String, hostName: String = "Zachary",
                hostPersonality: String = "warm, quick-witted and curious", guests: [GuestProfile], runtimeMinutes: Double = 20,
                theme: MusicPreset, hasStudioAudience: Bool = true, game: GameKind? = nil, isUserCreated: Bool = false) {
        self.id = id; self.title = title; self.summary = summary; self.genre = genre; self.symbol = symbol
        self.hostName = hostName; self.hostPersonality = hostPersonality; self.guests = guests
        self.runtimeMinutes = runtimeMinutes; self.theme = theme; self.hasStudioAudience = hasStudioAudience
        self.game = game; self.isUserCreated = isUserCreated
    }

    public var isSimulation: Bool { guests.contains(where: \.isSimulation) }
}

public enum ShowSlate {
    static func g(_ name: String, _ personality: String, _ expertise: String, sim: Bool = false) -> GuestProfile {
        GuestProfile(id: "guest-" + name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name,
                     personality: personality, expertise: expertise, isSimulation: sim)
    }

    public static let shows: [ShowDefinition] = [
        .init(id: "S01", title: "Late Night with Zachary", summary: "Monologue, desk interviews and a closing game, every night.",
              genre: .lateNight, symbol: "moon.stars.fill",
              guests: [g("Marlowe Quinn", "deadpan comedian who loves tangents", "stand-up comedy"),
                       g("Dr. Ivy Ramos", "enthusiastic science explainer", "space and physics")],
              runtimeMinutes: 25, theme: .pop, game: .wouldYouRather),
        .init(id: "S02", title: "Hollywood Insider", summary: "Film and TV talk built only on facts you provide; everything else is labeled opinion.",
              genre: .entertainment, symbol: "film.stack",
              guests: [g("Sloane Avery", "sharp, polished entertainment reporter", "film industry analysis"),
                       g("Theo Brandt", "box-office numbers nerd", "release strategy")],
              runtimeMinutes: 20, theme: .cinematic, hasStudioAudience: false),
        .init(id: "S03", title: "Beyond the Multiverse", summary: "Fan theories, alternate timelines and sci-fi thought experiments.",
              genre: .sciFi, symbol: "atom",
              guests: [g("Captain Orion Vale", "dramatic starship captain (original character)", "space travel", sim: true),
                       g("Professor Lena Kade", "patient quantum theorist (original character)", "multiverse theory", sim: true)],
              runtimeMinutes: 25, theme: .electronic, hasStudioAudience: false),
        .init(id: "S04", title: "The Midnight Conversations", summary: "Slow, honest late-night talks about life, dreams and the road ahead.",
              genre: .conversation, symbol: "moon.haze",
              guests: [g("Nora Bell", "thoughtful night-shift nurse", "everyday courage"),
                       g("Jasper Lee", "soft-spoken long-haul trucker", "life on the road")],
              runtimeMinutes: 30, theme: .ambient, hasStudioAudience: false),
        .init(id: "S05", title: "Celebrity Game Night", summary: "Original celebrity-style personalities compete in party games. Always a simulation.",
              genre: .gameShow, symbol: "gamecontroller.fill",
              guests: [g("Vivienne Star", "glamorous award-show diva (original character)", "red carpets", sim: true),
                       g("Rex Hammer", "over-the-top action hero (original character)", "stunts", sim: true),
                       g("Kiki Lark", "chaotic pop idol (original character)", "pop music", sim: true)],
              runtimeMinutes: 25, theme: .pop, game: .celebrityTrivia),
        .init(id: "S06", title: "Christmas with Zachary", summary: "A cozy holiday special with stories, carols-free cheer and gift-giving games.",
              genre: .holiday, symbol: "gift.fill",
              guests: [g("Holly Winters", "jolly holiday baker", "cookies and traditions"),
                       g("Grandpa Gus", "storytelling grandfather (original character)", "Christmas memories")],
              runtimeMinutes: 25, theme: .christmas, game: .finishTheSentence),
        .init(id: "S07", title: "The Celebrity Couch", summary: "Long-form sit-down interviews with original celebrity-inspired personalities. Labeled simulation.",
              genre: .interview, symbol: "sofa.fill",
              guests: [g("Monroe Vance", "reflective award-winning actor (original character)", "acting craft", sim: true)],
              runtimeMinutes: 30, theme: .romantic, hasStudioAudience: false),
        .init(id: "S08", title: "The Road Trip Club", summary: "Route stories, roadside oddities and dream itineraries.",
              genre: .travel, symbol: "car.fill",
              guests: [g("Dakota Miles", "roadside-attraction hunter", "American road trips"),
                       g("Priya Shah", "budget backpacker", "cheap travel hacks")],
              runtimeMinutes: 20, theme: .roadTrip, hasStudioAudience: false, game: .rapidFire),
        .init(id: "S09", title: "The Music Lounge", summary: "Talk about songwriting, genres and the stories behind music, with original instrumentals.",
              genre: .music, symbol: "music.mic",
              guests: [g("Cass Monroe", "warm session guitarist", "songwriting"),
                       g("DJ Lumen", "upbeat electronic producer", "music production")],
              runtimeMinutes: 25, theme: .acoustic, hasStudioAudience: false, game: .soundtrackChallenge),
        .init(id: "S10", title: "The Director's Chair", summary: "How stories get made: pitching, casting, shooting and editing.",
              genre: .film, symbol: "video.fill",
              guests: [g("Ava Kurosawa-Hill", "meticulous indie director (original character)", "directing"),
                       g("Benny Cutts", "funny film editor", "editing")],
              runtimeMinutes: 25, theme: .cinematic, hasStudioAudience: false, game: .moviePitchBattle),
        .init(id: "S11", title: "Around the World", summary: "Food, festivals and customs from a different country each episode.",
              genre: .world, symbol: "globe.americas.fill",
              guests: [g("Marco Ferri", "food-obsessed travel writer", "world cuisine"),
                       g("Amara Okafor", "cheerful cultural historian", "festivals and traditions")],
              runtimeMinutes: 25, theme: .world, hasStudioAudience: false),
        .init(id: "S12", title: "The Improv Room", summary: "Improvised scenes, story chains and wrong answers only.",
              genre: .comedy, symbol: "theatermasks.fill",
              guests: [g("Pip Rocket", "fearless improviser", "scene work"),
                       g("Gwen Hart", "quick, dry improviser", "character comedy")],
              runtimeMinutes: 20, theme: .pop, game: .storyChain),
    ]

    public static func show(_ id: String) -> ShowDefinition? { shows.first { $0.id == id } }
}

/// Remembers what earlier episodes covered so new episodes can reference them.
public struct EpisodeMemory: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public var season: Int
        public var episode: Int
        public var topic: String
        public var guests: [String]
        public var date: Date
        public init(season: Int, episode: Int, topic: String, guests: [String], date: Date = Date()) {
            self.season = season; self.episode = episode; self.topic = topic; self.guests = guests; self.date = date
        }
    }
    public var showID: String
    public var entries: [Entry]
    public init(showID: String, entries: [Entry] = []) { self.showID = showID; self.entries = entries }

    public mutating func record(_ e: Entry) {
        entries.removeAll { $0.season == e.season && $0.episode == e.episode }
        entries.append(e)
        entries.sort { ($0.season, $0.episode) < ($1.season, $1.episode) }
    }

    /// Next free episode number in a season.
    public func nextEpisode(season: Int) -> Int { (entries.filter { $0.season == season }.map(\.episode).max() ?? 0) + 1 }
    public var latestSeason: Int { entries.map(\.season).max() ?? 1 }

    /// Guests who appeared more than once.
    public var recurringGuests: [String] {
        let counts = Dictionary(entries.flatMap(\.guests).map { ($0, 1) }, uniquingKeysWith: +)
        return counts.filter { $0.value > 1 }.keys.sorted()
    }

    /// Short context for the writers: the last few episodes.
    public func context(limit: Int = 3) -> String {
        let recent = entries.suffix(limit)
        guard !recent.isEmpty else { return "" }
        return "Previously: " + recent.map { "S\($0.season)E\($0.episode) covered \($0.topic) with \($0.guests.joined(separator: ", "))" }
            .joined(separator: "; ") + "."
    }
}

public enum TalkShowPlanner {
    static let wordsPerMinute = 150.0

    static func estimate(_ text: String) -> Double {
        Double(text.split { $0.isWhitespace }.count) / wordsPerMinute * 60 + 0.4
    }

    /// Builds an episode with template dialogue (labeled) the Writers' Room can replace.
    /// `facts` are user-supplied, verified notes; the planner never invents news.
    public static func plan(_ show: ShowDefinition, topic: String, cast: [CastMember], season: Int, episode: Int,
                            minutes: Double? = nil, facts: String = "", memory: EpisodeMemory? = nil, seed: Int = 0) -> ProductionDocument {
        let target = (minutes ?? show.runtimeMinutes) * 60
        let host = cast.first { $0.role == .host } ?? cast.first
        let guests = cast.filter { $0.id != host?.id }
        var segs: [ProductionSegment] = []
        var t = 0.0
        func say(_ m: CastMember?, _ text: String, style: PerformanceStyle = .conversation) {
            guard let m else { return }
            let s = ProductionSegment(kind: .dialogue, speakerID: m.id, text: text, style: style, plannedSeconds: estimate(text))
            segs.append(s)
            t += s.plannedSeconds + 0.35
        }
        func effect(_ e: SoundEffect, _ secs: Double) {
            segs.append(ProductionSegment(kind: .effect, effect: e, plannedSeconds: secs))
            t += secs * 0.6
        }

        segs.append(ProductionSegment(kind: .music, musicCue: .openingTheme, plannedSeconds: 12))
        t += 12
        if show.hasStudioAudience { effect(.applause, 4) }
        let hostName = host?.name ?? show.hostName
        say(host, "Welcome to \(show.title)! I'm \(hostName). Tonight we're talking about \(topic).", style: .excitement)
        if let last = memory?.entries.last {
            say(host, "Last time we talked about \(last.topic). Tonight we're going somewhere new.")
        }
        if !facts.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            say(host, "A quick note before we start: here's what we actually know. " + String(facts.prefix(300)))
        }
        if show.isSimulation {
            say(host, "Quick reminder: our guests tonight are original characters, and this whole conversation is a simulation.")
        }

        let questions = [
            "So, what first got you interested in %@?",
            "What's something about %@ that most people get wrong?",
            "If you could change one thing about %@, what would it be?",
            "What's the funniest thing that ever happened to you because of %@?",
            "Where do you think %@ is headed next?",
            "Give us one tip about %@ that people can use tomorrow.",
        ]
        let answers = [
            "Honestly, it started by accident. I was curious, I kept asking questions, and suddenly it was my whole life.",
            "People think it's glamorous. Most of it is patience, practice and a lot of coffee.",
            "I'd make it more welcoming. The best ideas come from people who just showed up curious.",
            "Oh, I have a story. Let's just say it involved a wrong turn, a borrowed costume and a very confused audience.",
            "I think it gets more personal. Smaller, stranger, more honest. I'm excited about that.",
            "Start small and stay consistent. Ten minutes a day beats one heroic weekend.",
        ]
        let followUps = ["Wait, really? Tell me more.", "I did not expect that.", "Okay, that's fantastic.", "Ha! I love that."]
        let gameReserve: Double = show.game == nil ? 0 : min(240, target * 0.2)
        let closingReserve = 30.0
        var q = seed
        var round = 0
        while t < target - gameReserve - closingReserve && !guests.isEmpty && round < 150 {
            let gst = guests[round % guests.count]
            if round < guests.count {
                if show.hasStudioAudience { effect(.applause, 3) }
                say(host, "Please welcome \(gst.name)! \(gst.character.map { "Playing \($0). " } ?? "")")
                say(gst, "Thanks for having me. I've been looking forward to this.")
            }
            let subject = topic.isEmpty ? "your work" : topic
            say(host, String(format: questions[q % questions.count], subject))
            say(gst, answers[(q + round) % answers.count])
            say(host, followUps[(q + round) % followUps.count], style: .comedy)
            if show.hasStudioAudience && round % 3 == 2 { effect(.audienceMurmur, 2) }
            q += 1
            round += 1
        }
        if let game = show.game, !guests.isEmpty {
            effect(.drumroll, 2)
            say(host, "It's game time! Tonight's game: \(game.displayName). \(game.rules)", style: .excitement)
            let session = GameSession.autoPlay(game, players: guests.map { GamePlayer(id: $0.id, name: $0.name, skill: 0.6) },
                                               rounds: 3, seed: UInt64(seed + episode))
            for line in GameScript.lines(session, hostID: host?.id ?? "") {
                switch line {
                case .say(let who, let text): say(cast.first { $0.id == who }, text, style: who == host?.id ? .excitement : .conversation)
                case .effect(let e): effect(e, e == .applause ? 3 : 1.2)
                }
            }
        }
        say(host, "That's our show! Thank you to \(guests.map(\.name).joined(separator: " and ")). Goodnight, everybody!", style: .excitement)
        if show.hasStudioAudience { effect(.applause, 4) }
        segs.append(ProductionSegment(kind: .music, musicCue: .closingTheme, plannedSeconds: 12))

        var doc = ProductionDocument(division: .talkShow, title: "\(show.title) — S\(season)E\(episode)", showID: show.id,
                                     season: season, episode: episode, topic: topic, summary: show.summary, cast: cast, segments: segs,
                                     musicPreset: show.theme, targetMinutes: target / 60, ending: .fadeOut,
                                     isSimulation: show.isSimulation || cast.contains(where: \.isSimulation), author: .template,
                                     artworkSymbol: show.symbol)
        doc.mix.room = .studio
        return doc
    }

    public static func writersPrompt(_ show: ShowDefinition, topic: String, facts: String, memory: EpisodeMemory?) -> String {
        var s = "Show: \(show.title). \(show.summary) Topic: \(topic)."
        if !facts.isEmpty { s += " Verified facts supplied by the producer (use only these as facts): \(facts)" }
        if let m = memory?.context(), !m.isEmpty { s += " " + m }
        return s
    }
}
