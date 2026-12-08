import Foundation

// MARK: - ZMF Music: on-device library model (no streaming, no radio stations)

public enum TrackSource: String, Codable, Sendable, CaseIterable {
    /// A file the owner imported (MP3, WAV, AAC/M4A, FLAC where iOS can decode it).
    case imported
    /// Original procedural music rendered on this device.
    case original
}

public struct LibraryTrack: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: UUID
    public var title: String
    public var artist: String
    public var album: String
    public var genre: String
    public var trackNumber: Int?
    public var year: Int?
    public var duration: Double
    /// File name inside the music folder.
    public var fileName: String
    public var artworkFile: String?
    public var source: TrackSource
    public var collectionCode: String?
    public var isFavorite: Bool
    public var playCount: Int
    public var lastPlayed: Date?
    public var addedAt: Date
    /// MIDI file for original music.
    public var midiFile: String?

    public init(id: UUID = UUID(), title: String, artist: String = "Unknown Artist", album: String = "Unknown Album", genre: String = "",
                trackNumber: Int? = nil, year: Int? = nil, duration: Double = 0, fileName: String, artworkFile: String? = nil,
                source: TrackSource = .imported, collectionCode: String? = nil, midiFile: String? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.album = album; self.genre = genre
        self.trackNumber = trackNumber; self.year = year; self.duration = duration; self.fileName = fileName
        self.artworkFile = artworkFile; self.source = source; self.collectionCode = collectionCode
        self.isFavorite = false; self.playCount = 0; self.lastPlayed = nil; self.addedAt = Date(); self.midiFile = midiFile
    }

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, genre, trackNumber, year, duration, fileName, artworkFile, source, collectionCode
        case isFavorite, playCount, lastPlayed, addedAt, midiFile
    }

    /// Lenient decoding so an older or partially written index never loses the whole library.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        fileName = try c.decode(String.self, forKey: .fileName)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? fileName
        artist = try c.decodeIfPresent(String.self, forKey: .artist) ?? "Unknown Artist"
        album = try c.decodeIfPresent(String.self, forKey: .album) ?? "Unknown Album"
        genre = try c.decodeIfPresent(String.self, forKey: .genre) ?? ""
        trackNumber = try c.decodeIfPresent(Int.self, forKey: .trackNumber)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        artworkFile = try c.decodeIfPresent(String.self, forKey: .artworkFile)
        source = try c.decodeIfPresent(TrackSource.self, forKey: .source) ?? .imported
        collectionCode = try c.decodeIfPresent(String.self, forKey: .collectionCode)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        playCount = try c.decodeIfPresent(Int.self, forKey: .playCount) ?? 0
        lastPlayed = try c.decodeIfPresent(Date.self, forKey: .lastPlayed)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        midiFile = try c.decodeIfPresent(String.self, forKey: .midiFile)
    }
}

public struct Playlist: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var trackIDs: [UUID]
    public var createdAt: Date
    public var symbol: String
    public init(id: UUID = UUID(), name: String, trackIDs: [UUID] = [], symbol: String = "music.note.list") {
        self.id = id; self.name = name; self.trackIDs = trackIDs; self.createdAt = Date(); self.symbol = symbol
    }
}

public struct AlbumGroup: Sendable, Identifiable, Equatable {
    public var id: String { "\(artist)|\(title)" }
    public var title: String
    public var artist: String
    public var tracks: [LibraryTrack]
    public var artworkFile: String? { tracks.compactMap(\.artworkFile).first }
    public var duration: Double { tracks.map(\.duration).reduce(0, +) }
}

public struct ArtistGroup: Sendable, Identifiable, Equatable {
    public var id: String { name }
    public var name: String
    public var albums: [AlbumGroup]
    public var trackCount: Int { albums.map(\.tracks.count).reduce(0, +) }
}

/// The saved library: tracks plus playlists. Pure value type so it can be tested and migrated.
public struct MusicLibraryIndex: Codable, Sendable, Equatable {
    public static let currentSchema = 1
    public var schemaVersion: Int
    public var tracks: [LibraryTrack]
    public var playlists: [Playlist]

    public init(tracks: [LibraryTrack] = [], playlists: [Playlist] = []) {
        schemaVersion = Self.currentSchema; self.tracks = tracks; self.playlists = playlists
    }

    public func track(_ id: UUID) -> LibraryTrack? { tracks.first { $0.id == id } }

    public static let supportedExtensions: Set<String> = ["mp3", "wav", "m4a", "aac", "flac", "aif", "aiff", "caf"]
    public static func isSupported(_ fileName: String) -> Bool {
        supportedExtensions.contains((fileName as NSString).pathExtension.lowercased())
    }

    public var albums: [AlbumGroup] {
        let groups = Dictionary(grouping: tracks) { "\($0.artist)|\($0.album)" }
        return groups.values.map { ts in
            let sorted = ts.sorted { ($0.trackNumber ?? 9_999, $0.title) < ($1.trackNumber ?? 9_999, $1.title) }
            return AlbumGroup(title: sorted[0].album, artist: sorted[0].artist, tracks: sorted)
        }.sorted { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
    }

    public var artists: [ArtistGroup] {
        Dictionary(grouping: albums, by: \.artist).map { ArtistGroup(name: $0.key, albums: $0.value) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    public var favorites: [LibraryTrack] { tracks.filter(\.isFavorite).sorted { $0.title.lowercased() < $1.title.lowercased() } }
    public var recentlyPlayed: [LibraryTrack] {
        tracks.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }.prefix(50).map { $0 }
    }
    public var recentlyAdded: [LibraryTrack] { Array(tracks.sorted { $0.addedAt > $1.addedAt }.prefix(50)) }

    public func search(_ q: String) -> [LibraryTrack] {
        let t = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return tracks }
        return tracks.filter { [$0.title, $0.artist, $0.album, $0.genre].contains { $0.lowercased().contains(t) } }
    }

    public func tracks(in playlist: Playlist) -> [LibraryTrack] { playlist.trackIDs.compactMap(track) }
    public func tracks(inCollection code: String) -> [LibraryTrack] {
        tracks.filter { $0.collectionCode == code }.sorted { ($0.trackNumber ?? 0) < ($1.trackNumber ?? 0) }
    }

    /// Removes a track everywhere, including playlists.
    public mutating func remove(_ id: UUID) {
        tracks.removeAll { $0.id == id }
        for i in playlists.indices { playlists[i].trackIDs.removeAll { $0 == id } }
    }

    public mutating func markPlayed(_ id: UUID, at date: Date = Date()) {
        guard let i = tracks.firstIndex(where: { $0.id == id }) else { return }
        tracks[i].playCount += 1
        tracks[i].lastPlayed = date
    }

    public mutating func addToPlaylist(_ playlist: UUID, tracks ids: [UUID]) {
        guard let i = playlists.firstIndex(where: { $0.id == playlist }) else { return }
        for id in ids where track(id) != nil && !playlists[i].trackIDs.contains(id) { playlists[i].trackIDs.append(id) }
    }

    public mutating func movePlaylistTrack(_ playlist: UUID, from: Int, to: Int) {
        guard let i = playlists.firstIndex(where: { $0.id == playlist }),
              playlists[i].trackIDs.indices.contains(from) else { return }
        let id = playlists[i].trackIDs.remove(at: from)
        playlists[i].trackIDs.insert(id, at: max(0, min(to, playlists[i].trackIDs.count)))
    }
}

/// Basic metadata guess from a file name like "03 - Artist - Title.mp3" when the file has no tags.
public enum FileNameMetadata {
    public static func parse(_ fileName: String) -> (title: String, artist: String?, track: Int?) {
        var base = (fileName as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
        var track: Int?
        if let r = base.range(of: #"^\d{1,3}[\s.\-]+"#, options: .regularExpression) {
            track = Int(base[r].filter(\.isNumber))
            base.removeSubrange(r)
        }
        let parts = base.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.count >= 2 { return (parts[1...].joined(separator: " - "), parts[0], track) }
        return (base.trimmingCharacters(in: .whitespaces), nil, track)
    }
}

// MARK: - Official ZMF music collections (original procedural music)

public struct MusicCollection: Sendable, Identifiable, Equatable {
    public var code: String
    public var title: String
    public var summary: String
    public var symbol: String
    public var presets: [MusicPreset]
    public var trackTitles: [String]
    /// True when the collection needs something not built yet (e.g. singing models); shown honestly.
    public var note: String?
    public var id: String { code }

    /// Deterministic request for track `index`, so a collection renders the same every time.
    public func request(_ index: Int, seconds: Double = 120) -> CompositionRequest {
        let preset = presets[index % presets.count]
        let seed = UInt64(bitPattern: Int64(code.hashStable &+ index &* 7_919)) | 1
        return CompositionRequest(preset: preset, seed: seed, targetSeconds: seconds, title: trackTitles[index % trackTitles.count])
    }
}

extension String {
    /// Stable across launches (unlike `hashValue`).
    var hashStable: Int {
        var h: UInt64 = 1_469_598_103_934_665_603
        for b in utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        return Int(truncatingIfNeeded: h >> 1)
    }
}

public enum MusicCollections {
    static let instrumentalNote = "Instrumental, procedurally composed on device. No vocals: singing models are not installed."
    public static let all: [MusicCollection] = [
        .init(code: "M01", title: "The Midnight Drive", summary: "Night-highway synths and steady pulses.", symbol: "car.rear.and.tire.marks",
              presets: [.electronic, .roadTrip, .ambient], trackTitles: ["Exit 41", "Neon Overpass", "Dashboard Glow", "After the Toll", "Empty Lanes", "4 A.M. Coast"], note: instrumentalNote),
        .init(code: "M02", title: "ZMF Christmas", summary: "Bells, organ and warm holiday chords.", symbol: "snowflake",
              presets: [.christmas], trackTitles: ["Snowfall on Main Street", "Cocoa Waltz", "Tinsel Lights", "Silent Cabin", "Sleigh Lane", "Midnight Morning"], note: instrumentalNote),
        .init(code: "M03", title: "ZMF Originals", summary: "Themes for ZMF shows and productions.", symbol: "star.circle",
              presets: [.pop, .cinematic, .roadTrip], trackTitles: ["Late Night Theme", "Studio Lights", "Curtain Up", "Applause Sign", "Credits Roll"], note: instrumentalNote),
        .init(code: "M04", title: "ZMF Cinematic", summary: "Strings and big minor progressions.", symbol: "film",
              presets: [.cinematic, .orchestral], trackTitles: ["Opening Shot", "The Long Corridor", "Horizon Line", "Final Reel", "Rising Tide"], note: instrumentalNote),
        .init(code: "M05", title: "The Road Trip Collection", summary: "Upbeat driving music for long highways.", symbol: "map",
              presets: [.roadTrip, .pop, .acoustic], trackTitles: ["Windows Down", "Mile Marker 100", "Gas Station Sunrise", "Scenic Detour", "State Line", "Golden Hour"], note: instrumentalNote),
        .init(code: "M06", title: "ZMF Pop", summary: "Bright, catchy pop instrumentals.", symbol: "sparkles",
              presets: [.pop, .electronic], trackTitles: ["Glow Up", "Weekend Signal", "Neon Heart", "Replay", "Sugar Rush"], note: instrumentalNote),
        .init(code: "M07", title: "ZMF Country", summary: "Plucked strings and front-porch chords.", symbol: "sun.horizon",
              presets: [.country, .acoustic], trackTitles: ["Dirt Road Sunday", "Porch Light", "County Fair", "Two Lane Town", "Barn Dance"], note: instrumentalNote),
        .init(code: "M08", title: "ZMF Broadway", summary: "Show-tune piano and strings.", symbol: "theatermasks",
              presets: [.broadway], trackTitles: ["Overture", "Opening Number", "The Big Finale", "Stage Door", "Curtain Call"], note: instrumentalNote),
        .init(code: "M09", title: "ZMF Collaborations", summary: "Duets and features with authorized voices.", symbol: "person.2.wave.2",
              presets: [.pop, .acoustic], trackTitles: ["Duet Sketch 1", "Duet Sketch 2", "Harmony Study"],
              note: "Backing tracks only. Sung duets need an installed singing model and authorized singing voices; none is installed, so no vocals are generated."),
        .init(code: "M10", title: "ZMF Unplugged", summary: "Acoustic, gentle and close.", symbol: "guitars",
              presets: [.acoustic, .romantic], trackTitles: ["Coffee Shop Corner", "Front Porch", "Open Mic", "Window Seat", "Wooden Floors"], note: instrumentalNote),
        .init(code: "M11", title: "ZMF Heartbreak", summary: "Slow, romantic minor moods.", symbol: "heart.slash",
              presets: [.romantic, .ambient], trackTitles: ["Unsent Letter", "Empty Chair", "Rain on the Glass", "Last Dance", "Letting Go"], note: instrumentalNote),
        .init(code: "M12", title: "ZMF World Music", summary: "Modal colors and bell-like leads.", symbol: "globe",
              presets: [.world], trackTitles: ["Market at Dawn", "Desert Caravan", "Harbor Lanterns", "Mountain Pass", "Island Breeze"], note: instrumentalNote),
        .init(code: "M13", title: "ZMF Soundtracks", summary: "Underscore for travel, stories and ASMR.", symbol: "music.note.tv",
              presets: [.cinematic, .ambient, .orchestral], trackTitles: ["Map Room", "StoryWorld Theme", "After Dark", "Journey Home", "Mystery Destination"], note: instrumentalNote),
        .init(code: "M14", title: "ZMF Dreamscape", summary: "Slow ambient beds for rest and sleep.", symbol: "moon.stars",
              presets: [.ambient, .relaxation], trackTitles: ["Cloud Drift", "Low Tide", "Starfield", "Weightless", "Night Garden"], note: instrumentalNote),
        .init(code: "M15", title: "ZMF Discover", summary: "A new seed every time: fresh original pieces.", symbol: "dice",
              presets: MusicPreset.allCases, trackTitles: ["Discovery"], note: instrumentalNote),
    ]
    public static func collection(_ code: String) -> MusicCollection? { all.first { $0.code == code } }
}
