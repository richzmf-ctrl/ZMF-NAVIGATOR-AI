import Foundation
import AVFoundation
import Observation
import UIKit
import ZMFCore

/// The on-device music library: imported files and original procedural music.
/// Everything plays offline from the app's own folder. Nothing is streamed.
@MainActor
@Observable
final class MusicLibraryStore {
    private(set) var index = MusicLibraryIndex()
    private(set) var isImporting = false
    private(set) var renderStatus: String?
    var message: String?

    let audio: AudioCoordinator
    @ObservationIgnored private var renderTask: Task<Void, Never>?

    static var folder: URL { ensure(AppFiles.music.appendingPathComponent("Library", isDirectory: true)) }
    static var artworkFolder: URL { ensure(AppFiles.music.appendingPathComponent("Artwork", isDirectory: true)) }
    private static var indexURL: URL { AppFiles.music.appendingPathComponent("library.json") }

    private static func ensure(_ u: URL) -> URL {
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    init(audio: AudioCoordinator) {
        self.audio = audio
        load()
        adoptStudioRenders()
    }

    // MARK: Persistence

    func load() {
        guard let data = try? Data(contentsOf: Self.indexURL) else { return }
        if let lib = try? JSONDecoder().decode(MusicLibraryIndex.self, from: data) {
            index = lib
        } else {
            // Keep the unreadable index for recovery instead of overwriting it.
            let backup = AppFiles.music.appendingPathComponent("library.unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: Self.indexURL, to: backup)
            message = "The music library index could not be read. A backup was kept; files are re-added from the music folder."
            rescanFolder()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: Self.indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Re-adds files that exist in the library folder but are missing from the index.
    func rescanFolder() {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []
        let known = Set(index.tracks.map(\.fileName))
        for f in files where MusicLibraryIndex.isSupported(f) && !known.contains(f) {
            let m = FileNameMetadata.parse(f)
            index.tracks.append(LibraryTrack(title: m.title, artist: m.artist ?? "Unknown Artist", trackNumber: m.track, fileName: f))
        }
        save()
    }

    /// Music Studio renders from V0.1 lived loose in the music folder: list them as originals.
    private func adoptStudioRenders() {
        let fm = FileManager.default
        let loose = ((try? fm.contentsOfDirectory(atPath: AppFiles.music.path)) ?? []).filter { $0.lowercased().hasSuffix(".wav") }
        guard !loose.isEmpty else { return }
        for f in loose {
            let dest = Self.folder.appendingPathComponent(f)
            if !fm.fileExists(atPath: dest.path) { try? fm.copyItem(at: AppFiles.music.appendingPathComponent(f), to: dest) }
            if !index.tracks.contains(where: { $0.fileName == f }) {
                var t = LibraryTrack(title: (f as NSString).deletingPathExtension, artist: "ZMF Music Studio", album: "Studio Sessions",
                                     genre: "Original", fileName: f, source: .original)
                t.duration = Self.duration(of: dest)
                index.tracks.append(t)
            }
        }
        save()
    }

    func url(_ t: LibraryTrack) -> URL { Self.folder.appendingPathComponent(t.fileName) }
    func artworkURL(_ name: String?) -> URL? { name.map { Self.artworkFolder.appendingPathComponent($0) } }
    func artworkImage(_ name: String?) -> UIImage? { artworkURL(name).flatMap { UIImage(contentsOfFile: $0.path) } }

    // MARK: Import

    func importFiles(_ urls: [URL]) async {
        isImporting = true
        defer { isImporting = false }
        var added = 0
        var skipped: [String] = []
        for src in urls {
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            guard MusicLibraryIndex.isSupported(src.lastPathComponent) else { skipped.append(src.lastPathComponent); continue }
            let name = uniqueName(src.lastPathComponent)
            let dest = Self.folder.appendingPathComponent(name)
            do {
                try FileManager.default.copyItem(at: src, to: dest)
            } catch {
                skipped.append(src.lastPathComponent)
                continue
            }
            let asset = AVURLAsset(url: dest)
            // Confirms iOS can actually decode it (some FLAC variants are not supported).
            guard (try? await asset.load(.isPlayable)) == true else {
                try? FileManager.default.removeItem(at: dest)
                skipped.append("\(src.lastPathComponent) (format not playable on this iPhone)")
                continue
            }
            var track = await Self.readMetadata(asset, fileName: name)
            if let art = await Self.readArtwork(asset) { track.artworkFile = saveArtwork(art) }
            index.tracks.append(track)
            added += 1
        }
        save()
        message = "Imported \(added) track\(added == 1 ? "" : "s")." + (skipped.isEmpty ? "" : " Skipped: " + skipped.joined(separator: ", "))
    }

    private func uniqueName(_ name: String) -> String {
        var candidate = name
        var n = 2
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        while FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent(candidate).path) {
            candidate = "\(base) \(n).\(ext)"
            n += 1
        }
        return candidate
    }

    static func duration(of url: URL) -> Double {
        (try? AVAudioPlayer(contentsOf: url))?.duration ?? 0
    }

    static func readMetadata(_ asset: AVURLAsset, fileName: String) async -> LibraryTrack {
        let guess = FileNameMetadata.parse(fileName)
        var t = LibraryTrack(title: guess.title, artist: guess.artist ?? "Unknown Artist", trackNumber: guess.track, fileName: fileName)
        if let d = try? await asset.load(.duration) { t.duration = d.seconds.isFinite ? d.seconds : 0 }
        let items = (try? await asset.load(.commonMetadata)) ?? []
        for item in items {
            guard let key = item.commonKey else { continue }
            let value = try? await item.load(.stringValue)
            switch key {
            case .commonKeyTitle: if let v = value, !v.isEmpty { t.title = v }
            case .commonKeyArtist: if let v = value, !v.isEmpty { t.artist = v }
            case .commonKeyAlbumName: if let v = value, !v.isEmpty { t.album = v }
            case .commonKeyType: if let v = value, !v.isEmpty { t.genre = v }
            case .commonKeyCreationDate: if let v = value, let y = Int(v.prefix(4)) { t.year = y }
            default: break
            }
        }
        return t
    }

    static func readArtwork(_ asset: AVURLAsset) async -> Data? {
        let items = (try? await asset.load(.commonMetadata)) ?? []
        for item in items where item.commonKey == .commonKeyArtwork {
            if let d = try? await item.load(.dataValue) { return d }
        }
        return nil
    }

    /// Stores artwork as a downscaled JPEG and returns its file name.
    func saveArtwork(_ data: Data) -> String? {
        guard let img = UIImage(data: data) else { return nil }
        let side: CGFloat = 600
        let scale = min(1, side / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpg = resized.jpegData(compressionQuality: 0.85) else { return nil }
        let name = "art-\(UUID().uuidString.prefix(8)).jpg"
        do { try jpg.write(to: Self.artworkFolder.appendingPathComponent(name), options: .atomic) } catch { return nil }
        return name
    }

    // MARK: Editing

    func update(_ t: LibraryTrack) {
        guard let i = index.tracks.firstIndex(where: { $0.id == t.id }) else { return }
        index.tracks[i] = t
        save()
    }

    func setArtwork(_ data: Data, for ids: [UUID]) {
        guard let name = saveArtwork(data) else { message = "That image could not be used."; return }
        for i in index.tracks.indices where ids.contains(index.tracks[i].id) { index.tracks[i].artworkFile = name }
        save()
    }

    func toggleFavorite(_ id: UUID) {
        guard let i = index.tracks.firstIndex(where: { $0.id == id }) else { return }
        index.tracks[i].isFavorite.toggle()
        save()
    }

    func delete(_ id: UUID) {
        guard let t = index.track(id) else { return }
        try? FileManager.default.removeItem(at: url(t))
        if let m = t.midiFile { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(m)) }
        index.remove(id)
        save()
    }

    func createPlaylist(_ name: String, tracks: [UUID] = []) -> UUID {
        let p = Playlist(name: name.isEmpty ? "New Playlist" : name, trackIDs: tracks)
        index.playlists.append(p)
        save()
        return p.id
    }

    func renamePlaylist(_ id: UUID, _ name: String) {
        guard let i = index.playlists.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        index.playlists[i].name = name
        save()
    }

    func deletePlaylist(_ id: UUID) {
        index.playlists.removeAll { $0.id == id }
        save()
    }

    func add(_ tracks: [UUID], to playlist: UUID) {
        index.addToPlaylist(playlist, tracks: tracks)
        save()
    }

    func removeFromPlaylist(_ playlist: UUID, at offsets: IndexSet) {
        guard let i = index.playlists.firstIndex(where: { $0.id == playlist }) else { return }
        index.playlists[i].trackIDs.remove(atOffsets: offsets)
        save()
    }

    func movePlaylist(_ playlist: UUID, from: IndexSet, to: Int) {
        guard let i = index.playlists.firstIndex(where: { $0.id == playlist }) else { return }
        index.playlists[i].trackIDs.move(fromOffsets: from, toOffset: to)
        save()
    }

    // MARK: Playback

    func item(_ t: LibraryTrack) -> PlaybackItem {
        PlaybackItem(title: t.title, subtitle: "\(t.artist) · \(t.album)", url: url(t), artworkSymbol: "music.note",
                     isAIGenerated: t.source == .original, kind: .music, artworkFile: artworkURL(t.artworkFile), trackID: t.id)
    }

    /// Plays `tracks` starting at `start`. Missing files are skipped and reported.
    func play(_ tracks: [LibraryTrack], startAt start: Int = 0, shuffled: Bool = false) {
        let present = tracks.filter { FileManager.default.fileExists(atPath: url($0).path) }
        if present.count < tracks.count { message = "\(tracks.count - present.count) track(s) are missing their audio file and were skipped." }
        guard !present.isEmpty else { return }
        var ordered = present
        if shuffled { ordered.shuffle() } else if let s = tracks[safe: start], let i = present.firstIndex(of: s) {
            ordered = Array(present[i...]) + Array(present[..<i])
        }
        audio.shuffle = shuffled
        audio.play(ordered.map(item))
    }

    func playNext(_ t: LibraryTrack) { audio.playNext(item(t)) }
    func addToQueue(_ t: LibraryTrack) { audio.enqueue(item(t)) }

    func didStart(_ item: PlaybackItem) {
        guard let id = item.trackID else { return }
        index.markPlayed(id)
        save()
    }

    // MARK: Original collections (procedural, rendered on device)

    var isRendering: Bool { renderTask != nil }

    func renderCollection(_ c: MusicCollection, count: Int, resources: AIResourceManager) {
        guard renderTask == nil else { return }
        renderTask = Task { @MainActor in
            defer { renderTask = nil; renderStatus = nil }
            let existing = index.tracks(inCollection: c.code).count
            for i in existing..<(existing + count) {
                if Task.isCancelled { break }
                renderStatus = "Composing \(c.code) track \(i - existing + 1) of \(count)…"
                let req = c.code == "M15"
                    ? CompositionRequest(preset: c.presets.randomElement() ?? .pop, targetSeconds: 120, title: "Discovery \(i + 1)")
                    : c.request(i)
                do {
                    let file = "\(c.code)-\(String(format: "%02d", i + 1))-\(UUID().uuidString.prefix(4)).m4a"
                    let dest = Self.folder.appendingPathComponent(file)
                    let midi = (file as NSString).deletingPathExtension + ".mid"
                    let midiURL = Self.folder.appendingPathComponent(midi)
                    let result = try await resources.run(.musicRendering, size: .standard, label: "Composing \(req.title)") {
                        try await Task.detached(priority: .userInitiated) { () throws -> (Composition, Double) in
                            let comp = ProceduralComposer.compose(req)
                            let pcm = MusicRenderer.render(comp, sampleRate: 44_100)
                            try AudioFileWriter.writeAAC(interleaved: pcm, sampleRate: 44_100, to: dest)
                            try MIDIWriter.write(comp).write(to: midiURL, options: .atomic)
                            return (comp, Double(pcm.count / 2) / 44_100)
                        }.value
                    }
                    var t = LibraryTrack(title: result.0.title, artist: "ZMF Music", album: c.title, genre: result.0.preset.displayName,
                                         trackNumber: i + 1, year: Calendar.current.component(.year, from: Date()),
                                         duration: result.1, fileName: file, source: .original, collectionCode: c.code, midiFile: midi)
                    t.genre = "\(result.0.preset.displayName) · \(result.0.keyName) · \(result.0.tempo) BPM"
                    index.tracks.append(t)
                    save()
                } catch {
                    message = "Composition stopped: \(error.localizedDescription)"
                    break
                }
            }
        }
    }

    func cancelRender() { renderTask?.cancel() }

    /// Adds a Music Studio render (already on disk) to the library.
    func addStudioTrack(wav: URL, midi: URL?, composition c: Composition) {
        let name = uniqueName(wav.lastPathComponent)
        let dest = Self.folder.appendingPathComponent(name)
        do { try FileManager.default.copyItem(at: wav, to: dest) } catch { message = error.localizedDescription; return }
        var midiName: String?
        if let midi {
            let m = (name as NSString).deletingPathExtension + ".mid"
            if (try? FileManager.default.copyItem(at: midi, to: Self.folder.appendingPathComponent(m))) != nil { midiName = m }
        }
        index.tracks.append(LibraryTrack(title: c.title, artist: "ZMF Music Studio", album: "Studio Sessions",
                                         genre: "\(c.preset.displayName) · \(c.keyName) · \(c.tempo) BPM",
                                         duration: c.durationSeconds, fileName: name, source: .original, midiFile: midiName))
        save()
        message = "Saved “\(c.title)” to your library."
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Writes PCM to compressed audio files on device.
enum AudioFileWriter {
    static func writeAAC(interleaved pcm: [Float], sampleRate: Int, to url: URL, bitRate: Int = 192_000) throws {
        let frames = pcm.count / 2
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate,
                                       AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: bitRate]
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 2) else { return }
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        let block = 65_536
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block)), let ch = buf.floatChannelData else { return }
        var start = 0
        while start < frames {
            let n = min(block, frames - start)
            for i in 0..<n {
                ch[0][i] = pcm[2 * (start + i)]
                ch[1][i] = pcm[2 * (start + i) + 1]
            }
            buf.frameLength = AVAudioFrameCount(n)
            try file.write(from: buf)
            start += n
        }
    }
}
