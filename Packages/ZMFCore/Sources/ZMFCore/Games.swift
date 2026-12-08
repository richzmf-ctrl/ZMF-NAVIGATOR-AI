import Foundation

// MARK: - Audio mini-game engine
//
// Every game has real rules: rounds, turns, a countdown, an answer check or scoring
// rubric, a score table and a winner. AI contestants answer through the same `submit`
// path as the user, with a seeded skill model, so a game is never a canned conversation.

public enum GameKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case guessTheMovie, celebrityTrivia, wouldYouRather, fiveSecondChallenge, nameThatSound
    case truthOrBluff, wrongAnswersOnly, moviePitchBattle, mysteryGuest, finishTheSentence
    case rapidFire, castingRoom, superpowerShowdown, escapeTheStudio, storyChain
    case characterRoulette, surveyShowdown, finalQuestion, soundtrackChallenge, whisperChallenge
    public var id: String { rawValue }

    public var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    public var displayName: String {
        switch self {
        case .guessTheMovie: return "Guess the Movie"
        case .celebrityTrivia: return "Celebrity Trivia"
        case .wouldYouRather: return "Would You Rather"
        case .fiveSecondChallenge: return "Five Second Challenge"
        case .nameThatSound: return "Name That Sound"
        case .truthOrBluff: return "Truth or Bluff"
        case .wrongAnswersOnly: return "Wrong Answers Only"
        case .moviePitchBattle: return "Movie Pitch Battle"
        case .mysteryGuest: return "Mystery Guest"
        case .finishTheSentence: return "Finish the Sentence"
        case .rapidFire: return "Rapid Fire Questions"
        case .castingRoom: return "The Casting Room"
        case .superpowerShowdown: return "Superpower Showdown"
        case .escapeTheStudio: return "Escape the Studio"
        case .storyChain: return "Story Chain"
        case .characterRoulette: return "Character Roulette"
        case .surveyShowdown: return "Survey Showdown"
        case .finalQuestion: return "The Final Question"
        case .soundtrackChallenge: return "Soundtrack Challenge"
        case .whisperChallenge: return "Whisper Challenge"
        }
    }

    public var symbol: String {
        switch self {
        case .guessTheMovie: return "film"
        case .celebrityTrivia: return "star"
        case .wouldYouRather: return "arrow.left.arrow.right"
        case .fiveSecondChallenge: return "timer"
        case .nameThatSound: return "ear"
        case .truthOrBluff: return "questionmark.diamond"
        case .wrongAnswersOnly: return "xmark.octagon"
        case .moviePitchBattle: return "megaphone"
        case .mysteryGuest: return "person.fill.questionmark"
        case .finishTheSentence: return "text.append"
        case .rapidFire: return "bolt"
        case .castingRoom: return "person.crop.rectangle.stack"
        case .superpowerShowdown: return "bolt.shield"
        case .escapeTheStudio: return "door.left.hand.open"
        case .storyChain: return "link"
        case .characterRoulette: return "dice"
        case .surveyShowdown: return "chart.bar"
        case .finalQuestion: return "flag.checkered"
        case .soundtrackChallenge: return "music.quarternote.3"
        case .whisperChallenge: return "mouth"
        }
    }

    public enum Scoring: String, Sendable { case exact, judged, majority, count, bluff, clues, matchup, chain, survey, wager, similarity }

    public var scoring: Scoring {
        switch self {
        case .guessTheMovie, .celebrityTrivia, .nameThatSound, .rapidFire, .escapeTheStudio, .soundtrackChallenge: return .exact
        case .wrongAnswersOnly, .moviePitchBattle, .finishTheSentence, .castingRoom, .characterRoulette: return .judged
        case .wouldYouRather: return .majority
        case .fiveSecondChallenge: return .count
        case .truthOrBluff: return .bluff
        case .mysteryGuest: return .clues
        case .superpowerShowdown: return .matchup
        case .storyChain: return .chain
        case .surveyShowdown: return .survey
        case .finalQuestion: return .wager
        case .whisperChallenge: return .similarity
        }
    }

    public var rules: String {
        switch self {
        case .guessTheMovie: return "Hear a one-line plot description and name the film. One point per correct answer."
        case .celebrityTrivia: return "Entertainment-industry trivia with verified general answers. No claims about real people. One point each."
        case .wouldYouRather: return "Pick A or B. Everyone who sides with the majority scores a point."
        case .fiveSecondChallenge: return "Name three things in five seconds. Three valid answers scores two points; two scores one."
        case .nameThatSound: return "A sound is synthesized on device. Name it for a point."
        case .truthOrBluff: return "Is the statement true or a bluff? One point for each correct call."
        case .wrongAnswersOnly: return "Give a funny wrong answer. The real answer scores zero; creative wrong answers score up to three."
        case .moviePitchBattle: return "Pitch a film for the prompt. Pitches are scored on using the prompt, a hook and length, up to three points."
        case .mysteryGuest: return "Clues reveal a mystery guest one at a time. Guess early for more points: 3, 2, then 1."
        case .finishTheSentence: return "Finish the sentence. Scored up to three points for fitting the prompt and originality."
        case .rapidFire: return "Quick general-knowledge questions with a short countdown. One point each."
        case .castingRoom: return "Cast the role: describe your take on the character. Up to three points."
        case .superpowerShowdown: return "Pick a power. Each power beats two others and loses to two; beat your opponent for two points."
        case .escapeTheStudio: return "Solve riddles to unlock the studio doors. One point per riddle."
        case .storyChain: return "Add one sentence to the story using the required word for two points."
        case .characterRoulette: return "Answer the question in the character you're assigned. Up to three points."
        case .surveyShowdown: return "Guess the top answers from the ZMF fictional survey of 100 imaginary listeners. Score that answer's points."
        case .finalQuestion: return "Wager any part of your score, then answer one last question."
        case .soundtrackChallenge: return "An original instrumental plays (composed on device, no licensed music). Name its style for a point."
        case .whisperChallenge: return "A phrase is whispered down the line. The last player says what they heard; everyone scores by how much survived."
        }
    }

    /// Seconds on the countdown for one answer.
    public var countdownSeconds: Int {
        switch self {
        case .fiveSecondChallenge: return 5
        case .rapidFire: return 6
        case .moviePitchBattle, .castingRoom, .characterRoulette, .storyChain: return 30
        case .wrongAnswersOnly, .finishTheSentence: return 20
        default: return 15
        }
    }

    public var defaultRounds: Int {
        switch self {
        case .rapidFire: return 8
        case .finalQuestion: return 1
        case .whisperChallenge, .superpowerShowdown, .storyChain: return 3
        default: return 5
        }
    }

    /// Sound effects this game may use.
    public var effects: [SoundEffect] {
        switch scoring {
        case .exact, .bluff, .clues, .survey, .wager: return [.chime, .buzzer, .drumroll, .applause]
        case .count: return [.chime, .buzzer, .whoosh]
        default: return [.chime, .applause, .whoosh]
        }
    }

    /// Answers are typed or picked; true when the game offers fixed options.
    public var hasOptions: Bool { [.wouldYouRather, .truthOrBluff, .superpowerShowdown, .soundtrackChallenge, .nameThatSound].contains(self) }
}

public struct GamePrompt: Codable, Sendable, Equatable {
    public var text: String
    public var answers: [String]
    public var options: [String]
    /// Clues for Mystery Guest, survey point values, or a required word for Story Chain.
    public var extra: [String]
    public var points: [Int]
    public init(_ text: String, answers: [String] = [], options: [String] = [], extra: [String] = [], points: [Int] = []) {
        self.text = text; self.answers = answers; self.options = options; self.extra = extra; self.points = points
    }
}

public struct GamePlayer: Codable, Sendable, Identifiable, Equatable {
    public var id: String
    public var name: String
    public var isUser: Bool
    /// 0…1 chance-of-success for AI contestants.
    public var skill: Double
    public init(id: String, name: String, isUser: Bool = false, skill: Double = 0.6) {
        self.id = id; self.name = name; self.isUser = isUser; self.skill = skill
    }
}

public struct GameEvent: Codable, Sendable, Equatable {
    public var round: Int
    public var playerID: String
    public var answer: String
    public var points: Int
    public var correct: Bool?
    public var note: String
}

public struct Judgement: Sendable, Equatable {
    public var points: Int
    public var correct: Bool?
    public var note: String
}

public struct GameSession: Codable, Sendable, Equatable {
    public enum Phase: String, Codable, Sendable { case answering, roundComplete, finished }

    public var kind: GameKind
    public var players: [GamePlayer]
    public var prompts: [GamePrompt]
    public var round: Int
    public var turn: Int
    public var scores: [String: Int]
    public var events: [GameEvent]
    public var phase: Phase
    public var wagers: [String: Int]
    /// Whisper Challenge: the phrase as it currently travels down the line.
    public var chain: String
    var rngState: UInt64

    public init(kind: GameKind, players: [GamePlayer], rounds: Int? = nil, seed: UInt64 = 1) {
        self.kind = kind
        self.players = players
        var rng = SeededRandom(seed: seed)
        let bank = GameContent.prompts(kind).shuffled(using: &rng)
        let n = max(1, min(rounds ?? kind.defaultRounds, bank.count))
        prompts = Array(bank.prefix(n))
        round = 0; turn = 0
        scores = Dictionary(uniqueKeysWithValues: players.map { ($0.id, 0) })
        events = []; phase = .answering; wagers = [:]
        chain = prompts.first?.answers.first ?? ""
        rngState = rng.next()
    }

    public var currentPrompt: GamePrompt? { prompts.indices.contains(round) ? prompts[round] : nil }
    public var currentPlayer: GamePlayer? { players.indices.contains(turn) ? players[turn] : nil }
    public var roundCount: Int { prompts.count }

    public var standings: [(player: GamePlayer, score: Int)] {
        players.map { (player: $0, score: scores[$0.id] ?? 0) }.sorted { $0.score > $1.score }
    }
    public var winners: [GamePlayer] {
        let top = scores.values.max() ?? 0
        return players.filter { scores[$0.id] == top }
    }

    static func normalize(_ s: String) -> String {
        let lowered = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        let words = lowered.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && !["the", "a", "an"].contains($0) }
        return words.joined(separator: " ")
    }

    static func matches(_ answer: String, _ accepted: [String]) -> Bool {
        let a = normalize(answer)
        guard !a.isEmpty else { return false }
        return accepted.contains { acc in
            let n = normalize(acc)
            return a == n || (n.count >= 4 && a.contains(n)) || (a.count >= 5 && n.contains(a))
        }
    }

    static func words(_ s: String) -> [String] { normalize(s).split(separator: " ").map(String.init) }

    /// Scores one answer from the current player and moves to the next turn.
    @discardableResult
    public mutating func submit(_ answer: String, wager: Int? = nil) -> Judgement {
        guard phase == .answering, let prompt = currentPrompt, let player = currentPlayer else {
            return Judgement(points: 0, correct: nil, note: "The game is not waiting for an answer.")
        }
        let j = judge(answer, prompt: prompt, player: player, wager: wager)
        scores[player.id, default: 0] += j.points
        events.append(GameEvent(round: round, playerID: player.id, answer: answer, points: j.points, correct: j.correct, note: j.note))
        turn += 1
        if turn >= players.count { finishRound() }
        return j
    }

    private mutating func finishRound() {
        guard let prompt = currentPrompt else { return }
        let roundEvents = events.indices.filter { events[$0].round == round }
        switch kind.scoring {
        case .majority:
            // Score everyone on the majority side.
            let picks = roundEvents.map { Self.normalize(events[$0].answer) }
            let counts = Dictionary(picks.map { ($0, 1) }, uniquingKeysWith: +)
            if let best = counts.values.max(), counts.values.filter({ $0 == best }).count == 1,
               let side = counts.first(where: { $0.value == best })?.key {
                for i in roundEvents where Self.normalize(events[i].answer) == side {
                    events[i].points = 1; events[i].correct = true; events[i].note = "Sided with the majority."
                    scores[events[i].playerID, default: 0] += 1
                }
            } else {
                for i in roundEvents { events[i].note = "Split decision: nobody scores." }
            }
        case .similarity:
            // The final player's version is compared to the original phrase.
            let original = Set(Self.words(prompt.answers.first ?? ""))
            if let last = roundEvents.last {
                let heard = Set(Self.words(events[last].answer))
                let share = original.isEmpty ? 0 : Double(original.intersection(heard).count) / Double(original.count)
                let pts = Int((share * 3).rounded())
                for i in roundEvents {
                    events[i].points = pts
                    events[i].note = String(format: "%.0f%% of the phrase survived.", share * 100)
                    scores[events[i].playerID, default: 0] += pts
                }
            }
        case .matchup:
            // Every pick plays every other pick; two points per win.
            for i in roundEvents {
                var wins = 0
                for k in roundEvents where k != i {
                    if GameContent.beats(events[i].answer, events[k].answer) { wins += 1 }
                }
                events[i].points = wins * 2
                events[i].note = "Won \(wins) matchup\(wins == 1 ? "" : "s")."
                scores[events[i].playerID, default: 0] += wins * 2
            }
        default: break
        }
        phase = .roundComplete
    }

    /// Starts the next round, or finishes the game.
    public mutating func nextRound() {
        guard phase == .roundComplete else { return }
        round += 1
        turn = 0
        if round >= prompts.count { phase = .finished } else {
            phase = .answering
            chain = prompts[round].answers.first ?? ""
        }
    }

    private mutating func judge(_ raw: String, prompt: GamePrompt, player: GamePlayer, wager: Int?) -> Judgement {
        let answer = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind.scoring {
        case .exact:
            let ok = Self.matches(answer, prompt.answers)
            return Judgement(points: ok ? 1 : 0, correct: ok, note: ok ? "Correct!" : "The answer was \(prompt.answers.first ?? "").")
        case .bluff:
            let truth = prompt.answers.first ?? "true"
            let said = Self.normalize(answer)
            let callTrue = said.contains("true") || said.contains("truth")
            let ok = callTrue == (truth == "true")
            return Judgement(points: ok ? 1 : 0, correct: ok, note: "It's \(truth == "true" ? "true" : "a bluff").")
        case .count:
            let separators = answer.replacingOccurrences(of: " and ", with: ",")
            let parts: [String] = separators.components(separatedBy: CharacterSet(charactersIn: ",;\n"))
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            var seen = Set<String>()
            for p in parts where Self.matches(p, prompt.answers) { seen.insert(Self.normalize(p)) }
            let valid = min(3, seen.count)
            let pts = valid >= 3 ? 2 : valid == 2 ? 1 : 0
            return Judgement(points: pts, correct: valid >= 3, note: "\(valid) valid answer\(valid == 1 ? "" : "s").")
        case .clues:
            // Points depend on how many clues were heard (turn order = clue order).
            let ok = Self.matches(answer, prompt.answers)
            let pts = ok ? max(1, 3 - turn) : 0
            return Judgement(points: pts, correct: ok, note: ok ? "Got it after \(min(turn + 1, prompt.extra.count)) clue(s)." : "Not quite.")
        case .survey:
            for (i, a) in prompt.answers.enumerated() where Self.matches(answer, [a]) {
                let p = prompt.points.indices.contains(i) ? prompt.points[i] : 1
                return Judgement(points: p, correct: true, note: "On the board for \(p)!")
            }
            return Judgement(points: 0, correct: false, note: "Not on the board.")
        case .wager:
            let have = scores[player.id] ?? 0
            let w = max(0, min(wager ?? 0, have))
            wagers[player.id] = w
            let ok = Self.matches(answer, prompt.answers)
            return Judgement(points: ok ? max(w, 1) : -w, correct: ok, note: ok ? "Correct! +\(max(w, 1))" : "Wrong: −\(w). It was \(prompt.answers.first ?? "").")
        case .chain:
            let required = prompt.extra.indices.contains(turn) ? prompt.extra[turn] : (prompt.extra.first ?? "")
            let used = Self.words(answer).contains(Self.normalize(required))
            let sentence = Self.words(answer).count >= 4
            let pts = (used ? 1 : 0) + (sentence ? 1 : 0)
            return Judgement(points: pts, correct: used, note: used ? "Used “\(required)”." : "Missed the word “\(required)”.")
        case .judged:
            return judgeCreative(answer, prompt: prompt)
        case .majority, .matchup:
            return Judgement(points: 0, correct: nil, note: "Scored when everyone has picked.")
        case .similarity:
            chain = answer
            return Judgement(points: 0, correct: nil, note: "Passed it on.")
        }
    }

    /// Transparent rubric for open answers: on-topic, specific, and not a repeat.
    private func judgeCreative(_ answer: String, prompt: GamePrompt) -> Judgement {
        let w = Self.words(answer)
        guard !w.isEmpty else { return Judgement(points: 0, correct: nil, note: "No answer.") }
        if kind == .wrongAnswersOnly && Self.matches(answer, prompt.answers) {
            return Judgement(points: 0, correct: false, note: "That's the real answer, so it scores zero!")
        }
        var pts = 1
        var notes = ["Answered"]
        let keywords = Set(Self.words(prompt.text).filter { $0.count >= 5 })
        if !keywords.isDisjoint(with: w) || kind == .wrongAnswersOnly { pts += 1; notes.append("on topic") }
        let earlier = events.filter { $0.round == round }.map { Set(Self.words($0.answer)) }
        let unique = earlier.allSatisfy { prev in
            let inter = prev.intersection(w).count
            return Double(inter) / Double(max(1, Set(w).count)) < 0.6
        }
        if unique && w.count >= 5 { pts += 1; notes.append("original") }
        return Judgement(points: pts, correct: nil, note: notes.joined(separator: ", ") + ".")
    }

    // MARK: AI contestants

    mutating func random() -> Double {
        var r = SeededRandom(seed: rngState)
        rngState = r.next()
        return Double(r.next() % 10_000) / 10_000
    }

    /// The answer an AI contestant gives this turn (skill decides how often it is right).
    public mutating func aiAnswer() -> (answer: String, wager: Int?) {
        guard let p = currentPrompt, let player = currentPlayer else { return ("", nil) }
        let good = random() < player.skill
        let pick = random()
        func choose(_ a: [String]) -> String { a.isEmpty ? "" : a[Int(pick * Double(a.count)) % a.count] }
        switch kind.scoring {
        case .exact, .clues, .survey:
            return (good ? choose(p.answers) : choose(GameContent.decoys(kind)), nil)
        case .wager:
            let have = scores[player.id] ?? 0
            return (good ? choose(p.answers) : choose(GameContent.decoys(kind)), Int(Double(have) * (0.3 + 0.5 * player.skill)))
        case .bluff:
            let truth = p.answers.first ?? "true"
            let right = truth == "true" ? "True" : "Bluff"
            return (good ? right : (right == "True" ? "Bluff" : "True"), nil)
        case .count:
            let n = good ? 3 : (pick < 0.5 ? 2 : 1)
            return (Array(p.answers.shuffledDeterministic(seed: rngState).prefix(n)).joined(separator: ", "), nil)
        case .majority, .matchup:
            return (choose(p.options), nil)
        case .chain:
            let word = p.extra.indices.contains(turn) ? p.extra[turn] : (p.extra.first ?? "")
            let s = choose(GameContent.storyStarters)
            return (good ? s.replacingOccurrences(of: "{w}", with: word) : s.replacingOccurrences(of: "{w}", with: "thing"), nil)
        case .judged:
            return (choose(GameContent.creativeAnswers(kind, prompt: p)), nil)
        case .similarity:
            return (GameContent.garble(chain, keep: 0.55 + 0.4 * player.skill, seed: rngState), nil)
        }
    }

    /// Plays a whole game with AI contestants (used for episodes and previews).
    public static func autoPlay(_ kind: GameKind, players: [GamePlayer], rounds: Int? = nil, seed: UInt64 = 1) -> GameSession {
        var s = GameSession(kind: kind, players: players, rounds: rounds, seed: seed)
        var guardSteps = 0
        while s.phase != .finished && guardSteps < 1_000 {
            guardSteps += 1
            if s.phase == .roundComplete { s.nextRound(); continue }
            let a = s.aiAnswer()
            s.submit(a.answer, wager: a.wager)
        }
        return s
    }
}

extension Array {
    func shuffledDeterministic(seed: UInt64) -> [Element] {
        var r = SeededRandom(seed: seed)
        return shuffled(using: &r)
    }
}

/// Turns a finished game into host and contestant lines plus permitted effects.
public enum GameScriptLine: Sendable, Equatable {
    case say(String, String)
    case effect(SoundEffect)
}

public enum GameScript {
    public static func lines(_ s: GameSession, hostID: String) -> [GameScriptLine] {
        var out: [GameScriptLine] = []
        let names = Dictionary(s.players.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        for (r, prompt) in s.prompts.enumerated() {
            out.append(.say(hostID, "Round \(r + 1). " + prompt.text + (prompt.options.isEmpty ? "" : " Options: " + prompt.options.joined(separator: ", ") + ".")))
            for e in s.events where e.round == r {
                out.append(.say(e.playerID, e.answer.isEmpty ? "Pass." : e.answer))
                if let c = e.correct { out.append(.effect(c ? .chime : .buzzer)) }
            }
            if s.kind.scoring == .exact || s.kind.scoring == .bluff, let a = prompt.answers.first {
                out.append(.say(hostID, s.kind == .truthOrBluff ? "That one was \(a == "true" ? "true" : "a bluff")." : "The answer: \(a)."))
            }
        }
        let w = s.winners.map { names[$0.id] ?? $0.name }
        let table = s.standings.map { "\($0.player.name) \($0.score)" }.joined(separator: ", ")
        out.append(.effect(.drumroll))
        out.append(.say(hostID, "Final scores: \(table). " + (w.count == 1 ? "Our winner is \(w[0])!" : "It's a tie between \(w.joined(separator: " and "))!")))
        out.append(.effect(.applause))
        return out
    }
}

// MARK: - Original game content (verified general facts, fictional surveys, original prompts)

public enum GameContent {
    static let powers = ["Flight", "Invisibility", "Super strength", "Time freeze", "Teleportation"]

    /// Each power beats the next two in the circle (rock-paper-scissors-lizard-Spock style).
    public static func beats(_ a: String, _ b: String) -> Bool {
        guard let i = powers.firstIndex(where: { GameSession.normalize($0) == GameSession.normalize(a) }),
              let j = powers.firstIndex(where: { GameSession.normalize($0) == GameSession.normalize(b) }), i != j else { return false }
        let d = (j - i + powers.count) % powers.count
        return d == 1 || d == 2
    }

    public static func prompts(_ k: GameKind) -> [GamePrompt] {
        switch k {
        case .guessTheMovie: return [
            .init("A great white shark terrorizes a summer beach town.", answers: ["Jaws"]),
            .init("A cowboy doll feels replaced when a space-ranger toy arrives.", answers: ["Toy Story"]),
            .init("A girl from Kansas is swept by a tornado into a magical land and follows a yellow brick road.", answers: ["The Wizard of Oz", "Wizard of Oz"]),
            .init("Scientists clone dinosaurs for a theme park, and things go wrong.", answers: ["Jurassic Park"]),
            .init("A clownfish father crosses the ocean to find his son.", answers: ["Finding Nemo"]),
            .init("A teenager travels back to 1955 in a time-traveling DeLorean.", answers: ["Back to the Future"]),
            .init("A lion cub flees his kingdom after his father's death and returns to reclaim it.", answers: ["The Lion King", "Lion King"]),
            .init("A princess with ice powers runs away and her sister goes after her.", answers: ["Frozen"]),
            .init("An ill-fated ocean liner sinks on its maiden voyage in 1912 as a romance unfolds aboard.", answers: ["Titanic"]),
            .init("A boy befriends a stranded alien and helps him phone home.", answers: ["E.T.", "ET", "E.T. the Extra-Terrestrial"]),
        ]
        case .celebrityTrivia: return [
            .init("What color carpet is traditionally rolled out for movie premieres and awards nights?", answers: ["Red"]),
            .init("Which award honors American television: the Emmy, the Tony or the Grammy?", answers: ["Emmy", "The Emmy"]),
            .init("The Tony Awards celebrate achievement in what?", answers: ["Theatre", "Theater", "Broadway"]),
            .init("Which award honors music recordings: the Oscar, the Grammy or the Emmy?", answers: ["Grammy"]),
            .init("In which city is the famous Hollywood Sign?", answers: ["Los Angeles", "LA", "Hollywood"]),
            .init("On a film crew, what is the gaffer in charge of?", answers: ["Lighting", "Lights", "Electrical"]),
            .init("How many frames per second is the classic standard for theatrical film?", answers: ["24", "Twenty-four"]),
            .init("What do you call the person who stands in for an actor during dangerous scenes?", answers: ["Stunt double", "Stuntman", "Stunt performer", "Stuntwoman"]),
            .init("What's the name for a film released straight after a hit, continuing its story?", answers: ["Sequel"]),
        ]
        case .wouldYouRather: return [
            .init("Would you rather always have to sing instead of speak, or dance everywhere you walk?", options: ["Sing", "Dance"]),
            .init("Would you rather explore the deep ocean or outer space?", options: ["Ocean", "Space"]),
            .init("Would you rather have a rewind button or a pause button for your life?", options: ["Rewind", "Pause"]),
            .init("Would you rather live in a treehouse or a houseboat?", options: ["Treehouse", "Houseboat"]),
            .init("Would you rather road trip forever or never leave your favorite city?", options: ["Road trip", "Favorite city"]),
            .init("Would you rather talk to animals or speak every human language?", options: ["Animals", "Every language"]),
        ]
        case .fiveSecondChallenge: return [
            .init("Name three fruits that are red.", answers: ["Strawberry", "Strawberries", "Cherry", "Cherries", "Apple", "Raspberry", "Raspberries", "Watermelon", "Pomegranate", "Cranberry"]),
            .init("Name three planets.", answers: ["Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn", "Uranus", "Neptune"]),
            .init("Name three things you pack for a road trip.", answers: ["Snacks", "Water", "Map", "Charger", "Sunglasses", "Pillow", "Blanket", "Music", "Phone", "Jacket"]),
            .init("Name three musical instruments.", answers: ["Guitar", "Piano", "Drums", "Violin", "Trumpet", "Flute", "Saxophone", "Cello", "Harp", "Bass"]),
            .init("Name three ocean animals.", answers: ["Shark", "Whale", "Dolphin", "Octopus", "Jellyfish", "Seal", "Turtle", "Crab", "Squid", "Starfish"]),
            .init("Name three colors of the rainbow.", answers: ["Red", "Orange", "Yellow", "Green", "Blue", "Indigo", "Violet"]),
        ]
        case .nameThatSound:
            let ks: [TriggerKind] = [.rainfall, .woodenTapping, .pageTurning, .fireplace, .oceanWaves, .keyboardTyping, .softBells, .paperCrinkling, .liquidPouring]
            return ks.map { k in
                let opts = ([k] + ks.filter { $0 != k }.shuffledDeterministic(seed: UInt64(k.rawValue.count)).prefix(3)).map(\.displayName)
                return GamePrompt("Name that sound!", answers: [k.displayName], options: opts.sorted(), extra: [k.rawValue])
            }
        case .truthOrBluff: return [
            .init("Octopuses have three hearts.", answers: ["true"], options: ["True", "Bluff"]),
            .init("The Great Wall of China is easy to see with the naked eye from the Moon.", answers: ["bluff"], options: ["True", "Bluff"]),
            .init("Botanically, bananas are berries.", answers: ["true"], options: ["True", "Bluff"]),
            .init("Lightning never strikes the same place twice.", answers: ["bluff"], options: ["True", "Bluff"]),
            .init("A group of flamingos is called a flamboyance.", answers: ["true"], options: ["True", "Bluff"]),
            .init("Humans only use ten percent of their brains.", answers: ["bluff"], options: ["True", "Bluff"]),
            .init("A day on Venus is longer than a year on Venus.", answers: ["true"], options: ["True", "Bluff"]),
            .init("Goldfish only have a three-second memory.", answers: ["bluff"], options: ["True", "Bluff"]),
        ]
        case .wrongAnswersOnly: return [
            .init("What is the capital of France?", answers: ["Paris"]),
            .init("What do bees make?", answers: ["Honey"]),
            .init("What do you use a toothbrush for?", answers: ["Brushing teeth", "Teeth"]),
            .init("What is the largest planet in our solar system?", answers: ["Jupiter"]),
            .init("What do you call a baby cat?", answers: ["Kitten"]),
            .init("What color is the sky on a clear day?", answers: ["Blue"]),
        ]
        case .moviePitchBattle: return [
            .init("Pitch a heist movie set in a library."),
            .init("Pitch a romantic comedy about two rival food trucks."),
            .init("Pitch a space adventure starring a retired lighthouse keeper."),
            .init("Pitch a holiday movie that takes place on a highway rest stop."),
            .init("Pitch a mystery where the detective is a talking parrot."),
        ]
        case .mysteryGuest: return [
            .init("Who is our mystery guest?", answers: ["Lighthouse keeper"], extra: ["I work by the sea.", "My job is mostly at night.", "I keep a very bright light turning."]),
            .init("Who is our mystery guest?", answers: ["Astronaut"], extra: ["My office has an amazing view.", "I trained for years to float.", "I've seen Earth from orbit."]),
            .init("Who is our mystery guest?", answers: ["Pilot"], extra: ["I wear a uniform with wings.", "I talk to a control tower.", "I fly passengers across the world."]),
            .init("Who is our mystery guest?", answers: ["Chef"], extra: ["I wear a tall white hat.", "I'm always tasting.", "I run a busy kitchen."]),
            .init("Who is our mystery guest?", answers: ["Librarian"], extra: ["I love quiet.", "I know where every book belongs.", "I'll stamp your due date."]),
        ]
        case .finishTheSentence: return [
            .init("The best part of a road trip is…"),
            .init("If my car could talk, it would say…"),
            .init("The secret ingredient in my holiday cookies is…"),
            .init("Nobody believes me, but last night I saw…"),
            .init("My superhero name would be…"),
        ]
        case .rapidFire: return [
            .init("What is seven times eight?", answers: ["56", "Fifty-six"]),
            .init("What is the capital of Japan?", answers: ["Tokyo"]),
            .init("How many continents are there?", answers: ["7", "Seven"]),
            .init("What gas do plants take in from the air?", answers: ["Carbon dioxide", "CO2"]),
            .init("What is the largest ocean on Earth?", answers: ["Pacific", "Pacific Ocean"]),
            .init("How many sides does a hexagon have?", answers: ["6", "Six"]),
            .init("What is frozen water called?", answers: ["Ice"]),
            .init("Which planet is known as the Red Planet?", answers: ["Mars"]),
            .init("How many minutes are in an hour?", answers: ["60", "Sixty"]),
            .init("What is the capital of Italy?", answers: ["Rome"]),
        ]
        case .castingRoom: return [
            .init("Cast the role: a grumpy wizard who runs a coffee shop."),
            .init("Cast the role: a nervous detective afraid of the dark."),
            .init("Cast the role: a cheerful villain who loves gardening."),
            .init("Cast the role: a robot learning to tell jokes."),
            .init("Cast the role: a pirate captain on a road trip."),
        ]
        case .superpowerShowdown: return [
            .init("Choose your power for round one.", options: powers),
            .init("Choose your power for round two.", options: powers),
            .init("Choose your power for the final round.", options: powers),
        ]
        case .escapeTheStudio: return [
            .init("Door one: What has keys but can't open locks?", answers: ["Piano", "Keyboard"]),
            .init("Door two: What gets wetter the more it dries?", answers: ["Towel"]),
            .init("Door three: What has hands but can't clap?", answers: ["Clock"]),
            .init("Door four: What can you catch but not throw?", answers: ["Cold", "A cold"]),
            .init("Door five: What has a neck but no head?", answers: ["Bottle"]),
            .init("Door six: What goes up but never comes down?", answers: ["Age", "Your age"]),
        ]
        case .storyChain: return [
            .init("Our story begins at a quiet gas station at midnight.", extra: ["moonlight", "pickle", "trumpet", "umbrella", "dragon", "map", "pancake", "suitcase"]),
            .init("Our story begins on the last train out of the city.", extra: ["owl", "sandwich", "secret", "violin", "rocket", "hat", "puddle", "key"]),
            .init("Our story begins in a library where the books whisper.", extra: ["candle", "penguin", "staircase", "cookie", "comet", "mirror", "ladder", "ribbon"]),
        ]
        case .characterRoulette: return [
            .init("As a medieval knight: what do you think of smartphones?"),
            .init("As a sleepy cat: describe your perfect Monday."),
            .init("As a game-show host: explain how to boil an egg."),
            .init("As a time traveler from 1920: review a drive-through."),
            .init("As a pirate: give directions to the grocery store."),
        ]
        case .surveyShowdown: return [
            .init("Our fictional survey asked 100 imaginary listeners: name something you bring to the beach.",
                  answers: ["Towel", "Sunscreen", "Umbrella", "Cooler", "Book"], points: [35, 25, 18, 12, 10]),
            .init("Our fictional survey asked 100 imaginary listeners: name a reason you'd stop on a road trip.",
                  answers: ["Gas", "Bathroom", "Food", "Coffee", "Photos"], points: [32, 28, 20, 12, 8]),
            .init("Our fictional survey asked 100 imaginary listeners: name something people do before bed.",
                  answers: ["Brush teeth", "Read", "Check phone", "Shower", "Set alarm"], points: [34, 22, 20, 14, 10]),
            .init("Our fictional survey asked 100 imaginary listeners: name a popular pizza topping.",
                  answers: ["Pepperoni", "Cheese", "Mushrooms", "Sausage", "Pineapple"], points: [38, 22, 16, 14, 10]),
        ]
        case .finalQuestion: return [
            .init("For everything you wagered: what is the longest river in South America?", answers: ["Amazon", "Amazon River"]),
            .init("For everything you wagered: what is the smallest planet in our solar system?", answers: ["Mercury"]),
            .init("For everything you wagered: how many strings does a standard violin have?", answers: ["4", "Four"]),
        ]
        case .soundtrackChallenge:
            let styles: [MusicPreset] = [.christmas, .cinematic, .electronic, .country, .ambient, .roadTrip, .broadway, .world]
            return styles.map { p in
                let opts = ([p] + styles.filter { $0 != p }.shuffledDeterministic(seed: UInt64(p.rawValue.count)).prefix(3)).map(\.displayName)
                return GamePrompt("Name the style of this original instrumental.", answers: [p.displayName], options: opts.sorted(), extra: [p.rawValue])
            }
        case .whisperChallenge: return [
            .init("Pass the whisper down the line.", answers: ["The purple penguin packed pancakes for the picnic"]),
            .init("Pass the whisper down the line.", answers: ["Seven sleepy sailors sang softly under silver stars"]),
            .init("Pass the whisper down the line.", answers: ["Grandma's green van got lost near the giant donut"]),
            .init("Pass the whisper down the line.", answers: ["The moon borrowed my umbrella and never gave it back"]),
        ]
        }
    }

    static func decoys(_ k: GameKind) -> [String] {
        switch k {
        case .guessTheMovie: return ["Space Camp Mystery", "The Big Parade", "Ocean Avenue"]
        case .mysteryGuest: return ["Plumber", "Dentist", "Farmer"]
        case .surveyShowdown: return ["Piano", "Ladder", "Snow boots"]
        case .soundtrackChallenge: return ["Pop", "Relaxation"]
        case .nameThatSound: return ["Footsteps", "Wind"]
        default: return ["I'm not sure", "Pass", "Maybe twelve?"]
        }
    }

    static let storyStarters = [
        "Suddenly a {w} rolled across the parking lot and everyone gasped.",
        "Nobody expected the {w} to start humming our favorite song.",
        "I grabbed the {w} and we ran toward the flickering lights.",
        "The old map said the {w} would show us the way home.",
    ]

    static func creativeAnswers(_ k: GameKind, prompt: GamePrompt) -> [String] {
        let subject = prompt.text.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "?", with: "")
        switch k {
        case .wrongAnswersOnly: return ["Definitely a very confused llama named Steve.", "Obviously it's a waffle iron.", "Pretty sure the answer is Tuesday.", "A haunted trampoline, of course."]
        case .moviePitchBattle: return ["\(subject): two strangers, one impossible plan, and a twist nobody sees coming.", "Picture it: \(subject.lowercased()), but every clue is hidden in a song.", "\(subject), told backwards over one wild night."]
        case .finishTheSentence: return ["\(subject) a talking raccoon with a passion for jazz.", "\(subject) the snack aisle at a twenty-four-hour gas station.", "\(subject) whatever my grandmother says it is."]
        case .castingRoom: return ["\(subject) — I'd play it with a gravelly voice and secretly soft heart.", "\(subject) — big energy, tiny attention span, and a catchphrase.", "\(subject) — calm, mysterious, and always holding a teacup."]
        case .characterRoulette: return ["Hark! This glowing rectangle holds a thousand tiny bards.", "Ugh. Monday. I shall nap on the warm laptop and judge everyone.", "Ladies and gentlemen, the egg goes IN the water! Spin the wheel!"]
        default: return ["Something wonderful."]
        }
    }

    /// Drops or swaps words to simulate mishearing a whisper.
    static func garble(_ phrase: String, keep: Double, seed: UInt64) -> String {
        var r = SeededRandom(seed: seed)
        let swaps = ["banana", "parade", "pickle", "rocket", "sock", "tuba", "noodle"]
        return phrase.split(separator: " ").map { w -> String in
            let x = Double(r.next() % 1000) / 1000
            if x < keep { return String(w) }
            return swaps[Int(r.next() % UInt64(swaps.count))]
        }.joined(separator: " ")
    }
}
