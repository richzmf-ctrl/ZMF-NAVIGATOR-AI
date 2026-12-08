import Foundation

// MARK: - StoryWorld collections (original stories only)

public struct StarterStory: Sendable, Identifiable, Equatable {
    public var id: String { title }
    public var title: String
    public var chapters: [(title: String, body: String)]
    public static func == (a: StarterStory, b: StarterStory) -> Bool { a.title == b.title }

    /// Manuscript text with "Chapter N" headings, ready for the audiobook importer.
    public var manuscript: String {
        chapters.enumerated().map { "Chapter \($0.offset + 1): \($0.element.title)\n\n\($0.element.body)" }.joined(separator: "\n\n")
    }
}

public struct StoryCollection: Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var summary: String
    public var symbol: String
    public var genreDirection: String
    public var ambience: TriggerKind?
    public var music: MusicPreset
    public var starter: StarterStory
    public var isInteractive: Bool
    public static func == (a: StoryCollection, b: StoryCollection) -> Bool { a.id == b.id }

    /// Prompt for the on-device model to outline an original book in this collection.
    public func outlinePrompt(idea: String, chapters: Int) -> String {
        "Outline an original \(title) story in exactly \(chapters) chapters. \(genreDirection) Idea: \(idea.isEmpty ? "your choice" : idea). " +
        "Return one line per chapter formatted as: Chapter N: Title — one sentence summary."
    }

    public func chapterPrompt(bookTitle: String, outline: [String], index: Int, words: Int) -> String {
        "Write chapter \(index + 1) of the original story \"\(bookTitle)\". \(genreDirection) Outline: \(outline.joined(separator: " | ")). " +
        "This chapter: \(outline.indices.contains(index) ? outline[index] : ""). About \(words) words. Use quotation marks for dialogue and name who speaks."
    }
}

public enum StoryWorld {
    public static let collections: [StoryCollection] = [
        .init(id: "originals", title: "StoryWorld Originals", summary: "Original stories from the ZMF universe.", symbol: "sparkles",
              genreDirection: "Warm, surprising, family-friendly.", ambience: nil, music: .cinematic,
              starter: StarterStory(title: "The Map That Drew Itself", chapters: [
                ("A Blank Page", "Wren found the map folded inside a library book about weather. It was completely blank, except for a single dot labeled \"You are here.\" When she walked to the window, the dot moved with her. \"That's not possible,\" she whispered. The map rustled, and a thin line of ink crept across the paper toward the river."),
                ("The River Road", "She followed the line down to the water, where an old ferryman was eating a sandwich. \"You've got one of those maps,\" he said, without looking up. \"It only draws roads for people who are brave enough to walk them.\" Wren looked down. The ink had already drawn the ferry, and a tiny island no one in town had ever mentioned."),
              ]), isInteractive: false),
        .init(id: "fantasy", title: "StoryWorld Fantasy", summary: "Dragons, quiet magic and hidden kingdoms.", symbol: "wand.and.stars",
              genreDirection: "High fantasy with original creatures and places.", ambience: .fireplace, music: .orchestral,
              starter: StarterStory(title: "The Dragon Who Collected Lullabies", chapters: [
                ("Embers", "In the mountains above Kestrel Vale lived a dragon named Ashwick who could not sleep. He had tried counting sheep, but he kept eating them. So every night he flew low over the village and listened at the windows, where parents sang their children to sleep."),
                ("The Bargain", "One night a girl named Tamsin climbed onto the roof and sang straight at him. \"If you want a song,\" she called, \"you have to trade for it.\" Ashwick landed so gently that not one shingle cracked. \"What do you want?\" he rumbled. \"A story,\" said Tamsin. \"A true one, about where the stars go in the daytime.\""),
              ]), isInteractive: false),
        .init(id: "romance", title: "StoryWorld Romance", summary: "Slow-burn love stories with warm endings.", symbol: "heart.text.square",
              genreDirection: "Gentle, character-driven romance. No explicit content.", ambience: .rainfall, music: .romantic,
              starter: StarterStory(title: "Second Cup at the Night Café", chapters: [
                ("Closing Time", "The Night Café stayed open until two, which was why Elena kept coming back. The new barista, Theo, wrote a different terrible pun on her cup every night. \"Espresso yourself,\" read Monday's. Tuesday's said, \"You mocha me smile.\" She pretended to roll her eyes and kept every single cup."),
                ("The Last Pun", "On Friday the cup was blank. Elena turned it around twice. \"Out of jokes?\" she asked. Theo set down a second cup, already written on. \"I was saving one,\" he said, suddenly very interested in the counter. It said: \"Would you like to get breakfast sometime? Not here. Somewhere with daylight.\""),
              ]), isInteractive: false),
        .init(id: "christmas", title: "StoryWorld Christmas", summary: "Holiday stories for snowy nights.", symbol: "snowflake",
              genreDirection: "Cozy holiday warmth, snow, family and kindness.", ambience: .snowstorm, music: .christmas,
              starter: StarterStory(title: "The Last Ornament", chapters: [
                ("The Empty Hook", "Every year the Lindqvist family hung exactly one hundred ornaments, and every year there was one empty hook near the top of the tree. Grandpa Gus said it belonged to an ornament that had gone on an adventure. Nobody believed him, until the snowstorm, when something small and silver tapped on the frosted window."),
                ("Home for the Holidays", "It was a tiny glass sleigh, dented and proud, with a ribbon of northern-lights green tied to its runner. \"Told you,\" said Grandpa Gus, lifting it gently onto the empty hook. The whole tree seemed to glow a little brighter, and outside, the snow fell soft and slow, as if it were listening."),
              ]), isInteractive: false),
        .init(id: "adventures", title: "StoryWorld Adventures", summary: "Road trips, treasure hunts and daring escapes.", symbol: "map",
              genreDirection: "Fast-paced original adventure with clever problem-solving.", ambience: .gentleWind, music: .roadTrip,
              starter: StarterStory(title: "Route 66 and the Missing Moon", chapters: [
                ("Mile Zero", "The radio in Cole's old pickup only played one station, and at midnight it said something strange: \"Attention travelers. The moon has been misplaced. Reward offered.\" Cole looked up. The sky above the desert was full of stars and completely, absolutely moonless."),
                ("The Diner at the Edge of the Map", "The only lights for fifty miles belonged to a diner shaped like a coffee pot. Inside, a waitress with a name tag that said \"Luna\" poured him coffee without being asked. \"You're the fourth one tonight looking for it,\" she said. \"The other three went west. I'd go east, if I were you.\""),
              ]), isInteractive: false),
        .init(id: "interactive", title: "StoryWorld Interactive", summary: "You choose what happens next.", symbol: "arrow.triangle.branch",
              genreDirection: "Second-person interactive fiction with meaningful choices.", ambience: .hotelRoom, music: .cinematic,
              starter: StarterStory(title: "The Midnight Hotel Mystery", chapters: [("Check-in", InteractiveStory.midnightHotel.nodes["start"]?.text ?? "")]),
              isInteractive: true),
    ]

    public static func collection(_ id: String) -> StoryCollection? { collections.first { $0.id == id } }

    /// Parses "Chapter N: Title — summary" outline lines from the model.
    public static func parseOutline(_ raw: String) -> [String] {
        raw.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.lowercased().hasPrefix("chapter") || $0.first?.isNumber == true }
    }
}

// MARK: - Interactive stories: a real branching graph

public struct StoryNode: Sendable, Equatable {
    public var id: String
    public var text: String
    public var choices: [(label: String, target: String)]
    public var isEnding: Bool { choices.isEmpty }
    public static func == (a: StoryNode, b: StoryNode) -> Bool { a.id == b.id && a.text == b.text }
}

public struct InteractiveStory: Sendable {
    public var title: String
    public var nodes: [String: StoryNode]
    public var start: String

    /// Every node is reachable and every choice points at an existing node.
    public var isValid: Bool {
        guard nodes[start] != nil else { return false }
        var seen: Set<String> = [start], stack = [start]
        while let id = stack.popLast() {
            for c in nodes[id]?.choices ?? [] {
                guard nodes[c.target] != nil else { return false }
                if seen.insert(c.target).inserted { stack.append(c.target) }
            }
        }
        return seen.count == nodes.count
    }

    public var endings: [String] { nodes.values.filter(\.isEnding).map(\.id).sorted() }

    static func n(_ id: String, _ text: String, _ choices: [(String, String)] = []) -> StoryNode {
        StoryNode(id: id, text: text, choices: choices.map { (label: $0.0, target: $0.1) })
    }

    public static let midnightHotel = InteractiveStory(title: "The Midnight Hotel Mystery", nodes: Dictionary(uniqueKeysWithValues: [
        n("start", "You check into the Midnight Hotel just after twelve. The night clerk slides you a brass key for room 313, then whispers, \"Whatever you hear on the third floor, don't open the linen closet.\"",
          [("Take the elevator", "elevator"), ("Take the stairs", "stairs")]),
        n("elevator", "The elevator hums upward and stops between the second and third floors. A soft knock comes from the ceiling hatch.",
          [("Knock back", "hatch"), ("Press the emergency button", "emergency")]),
        n("stairs", "On the third-floor landing you hear humming from the linen closet. It sounds like a lullaby.",
          [("Open the closet", "closet"), ("Go to your room", "room")]),
        n("hatch", "You knock twice. The hatch opens and a friendly maintenance robot peers down. \"Sorry! I'm stuck too. Want to hear about the closet?\"",
          [("Yes, tell me", "robotStory"), ("No, get me out", "emergency")]),
        n("emergency", "The elevator jolts and opens on the third floor. The night clerk is waiting with a flashlight and a mug of cocoa. \"Long night?\" she asks. You sleep soundly, mystery unsolved. The End."),
        n("closet", "Inside, among the folded towels, a tiny ghost in a bathrobe is folding pillowcases. \"Oh! A guest! Nobody ever helps with the laundry.\"",
          [("Help fold", "helpGhost"), ("Back away slowly", "room")]),
        n("room", "Room 313 is warm and quiet. On the pillow is a chocolate and a note in shaky handwriting: \"Thank you for not opening the closet. Sweet dreams.\" The End."),
        n("robotStory", "\"There's a ghost in there,\" the robot says. \"A nice one. She's been folding the same towel since 1952 because nobody ever thanks her.\"",
          [("Go thank the ghost", "helpGhost")]),
        n("helpGhost", "You fold towels together until dawn. The ghost smiles, says \"Thank you,\" and fades into the morning light, finally at rest. At checkout, your bill says: \"No charge. With gratitude, the staff.\" The End."),
    ].map { ($0.id, $0) }), start: "start")
}

/// Tracks a reader's path through an interactive story.
public struct InteractiveSession: Sendable {
    public let story: InteractiveStory
    public private(set) var current: String
    public private(set) var path: [String]
    public init(_ story: InteractiveStory) { self.story = story; current = story.start; path = [story.start] }
    public var node: StoryNode? { story.nodes[current] }
    @discardableResult
    public mutating func choose(_ index: Int) -> Bool {
        guard let n = node, n.choices.indices.contains(index), story.nodes[n.choices[index].target] != nil else { return false }
        current = n.choices[index].target
        path.append(current)
        return true
    }
    public mutating func restart() { current = story.start; path = [story.start] }
}
