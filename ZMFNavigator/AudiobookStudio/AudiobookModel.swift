import Foundation
import Observation
import PDFKit
import Compression
import UniformTypeIdentifiers
import ZMFCore

enum AudiobookMode: String, Codable, CaseIterable, Identifiable {
    case singleNarrator, multiVoice, fullCast, cinematic
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .singleNarrator: return "Mode 01 — Single narrator"
        case .multiVoice: return "Mode 02 — Multi-voice narration"
        case .fullCast: return "Mode 03 — Full-cast audio drama"
        case .cinematic: return "Mode 04 — Cinematic audiobook"
        }
    }
}

struct Bookmark: Codable, Equatable, Identifiable {
    var id = UUID()
    var chapter: Int
    var fraction: Double
    var note: String
}

struct Audiobook: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var chapters: [Chapter]
    var narratorVoice: String = VoiceSelection.systemDefaultID
    var characterVoices: [String: String] = [:]
    var mode: AudiobookMode = .singleNarrator
    /// chapter index → rendered file name
    var rendered: [Int: String] = [:]
    var bookmarks: [Bookmark] = []
    var lastChapter = 0
    var importedAt = Date()
}

enum BookImporter {
    static let types: [UTType] = [.plainText, .utf8PlainText, .text, .pdf, .epub, UTType(filenameExtension: "md") ?? .plainText]

    /// Raw DEFLATE via Apple's Compression framework (COMPRESSION_ZLIB is raw RFC 1951).
    static let inflater: ZipArchive.Inflater = { compressed, size in
        let capacity = max(size, 1)
        var out = Data(count: capacity)
        let written = out.withUnsafeMutableBytes { dst in
            compressed.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                          src.bindMemory(to: UInt8.self).baseAddress!, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 || size == 0 else { throw ZipArchive.ZipError.corrupt }
        return out.prefix(written)
    }

    static func load(url: URL) throws -> (title: String, text: String) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        switch url.pathExtension.lowercased() {
        case "pdf":
            guard let doc = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
            if doc.isEncrypted && doc.isLocked { throw NSError(domain: "ZMF", code: 10, userInfo: [NSLocalizedDescriptionKey: "This PDF is locked."]) }
            let text = doc.string ?? ""
            guard text.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 else {
                throw NSError(domain: "ZMF", code: 11, userInfo: [NSLocalizedDescriptionKey: "No selectable text found (scanned PDF). OCR import isn't available in v0.1."])
            }
            return (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String ?? name, text)
        case "epub":
            let zip = try ZipArchive(data: Data(contentsOf: url), inflater: inflater)
            do {
                let book = try EPUBReader.read(zip)
                return (book.title ?? name, book.text)
            } catch EPUBReader.EPUBError.drmProtected {
                throw NSError(domain: "ZMF", code: 12, userInfo: [NSLocalizedDescriptionKey: "This EPUB is DRM-protected and can't be imported."])
            }
        case "md", "markdown":
            return (name, ManuscriptParser.stripMarkdown(try String(contentsOf: url, encoding: .utf8)))
        default:
            let data = try Data(contentsOf: url)
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            return (name, text)
        }
    }
}

@MainActor
@Observable
final class AudiobookModel {
    private(set) var books: [Audiobook] = []
    private(set) var status = ""
    private(set) var progress: Double = 0
    private(set) var isRendering = false
    private(set) var error: String?
    @ObservationIgnored private var job: Task<Void, Never>?

    let renderer: SpeechRenderer
    let audio: AudioCoordinator
    let resources: AIResourceManager
    let settings: AppSettings

    init(renderer: SpeechRenderer, audio: AudioCoordinator, resources: AIResourceManager, settings: AppSettings) {
        self.renderer = renderer
        self.audio = audio
        self.resources = resources
        self.settings = settings
        reload()
    }

    func reload() { books = JSONStore.load([Audiobook].self, from: "audiobooks.json") ?? [] }
    private func persist() { JSONStore.save(books, to: "audiobooks.json") }

    func book(_ id: UUID) -> Audiobook? { books.first { $0.id == id } }

    func update(_ b: Audiobook) {
        if let i = books.firstIndex(where: { $0.id == b.id }) { books[i] = b } else { books.insert(b, at: 0) }
        persist()
    }

    func importFile(_ url: URL) {
        error = nil
        do {
            let (title, text) = try BookImporter.load(url: url)
            addBook(title: title, text: text)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func addBook(title: String, text: String) {
        let chapters = ManuscriptParser.chapters(in: text)
        guard !chapters.isEmpty else { error = "No readable text found."; return }
        update(Audiobook(title: title, chapters: chapters))
    }

    func delete(_ b: Audiobook) {
        try? FileManager.default.removeItem(at: folder(b))
        books.removeAll { $0.id == b.id }
        persist()
    }

    func folder(_ b: Audiobook) -> URL {
        let u = AppFiles.audiobooks.appendingPathComponent(b.id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func characters(in b: Audiobook, chapter: Int) -> [(name: String, lines: Int)] {
        guard b.chapters.indices.contains(chapter) else { return [] }
        return ManuscriptParser.characters(in: ManuscriptParser.segments(b.chapters[chapter].body))
    }

    func allCharacters(in b: Audiobook) -> [String] {
        var counts: [String: Int] = [:]
        for c in b.chapters.prefix(30) {
            for (name, n) in ManuscriptParser.characters(in: ManuscriptParser.segments(c.body)) { counts[name, default: 0] += n }
        }
        return counts.sorted { $0.value > $1.value }.prefix(20).map(\.key)
    }

    func cancel() { job?.cancel(); job = nil; isRendering = false; status = "Paused — rendering resumes where it stopped." }

    func render(bookID: UUID, chapter: Int, thenPlay: Bool = true) {
        job?.cancel()
        job = Task { await runRender(bookID: bookID, chapter: chapter, thenPlay: thenPlay) }
    }

    private func runRender(bookID: UUID, chapter index: Int, thenPlay: Bool) async {
        guard var b = book(bookID), b.chapters.indices.contains(index) else { return }
        isRendering = true
        error = nil
        defer { isRendering = false }
        let ch = b.chapters[index]
        let segments = ManuscriptParser.segments(ch.body)
        var lines: [ProductionRenderer.Line] = [
            .init(speaker: "Narrator", text: ch.title, voiceID: b.narratorVoice, pauseAfter: 1.0)
        ]
        for seg in segments {
            let voice: String
            if b.mode != .singleNarrator, seg.kind == .dialogue, let sp = seg.speaker, let v = b.characterVoices[sp] { voice = v }
            else { voice = b.narratorVoice }
            for chunk in ManuscriptParser.chunks(seg.text, maxCharacters: 280) {
                lines.append(.init(speaker: seg.speaker ?? "Narrator", text: chunk, voiceID: voice, pauseAfter: seg.kind == .dialogue ? 0.35 : 0.45))
            }
        }
        let out = folder(b).appendingPathComponent(String(format: "chapter-%03d.wav", index + 1))
        do {
            try await ProductionRenderer(renderer: renderer, resources: resources, settings: settings)
                .render(lines, usage: b.mode == .fullCast ? .audioDrama : .audiobook,
                        jobFolder: folder(b).appendingPathComponent("job-\(index)"), output: out) { d, t in
                    self.progress = Double(d) / Double(t)
                    self.status = "\(ch.title): \(d)/\(t) passages"
                }
            if b.mode == .fullCast || b.mode == .cinematic {
                status = "Adding background score…"
                try await addMusicBed(to: out, preset: b.mode == .cinematic ? .cinematic : .ambient)
            }
            b.rendered[index] = out.lastPathComponent
            update(b)
            status = "Chapter ready."
            if thenPlay { play(bookID: bookID, chapter: index) }
        } catch is CancellationError {
            status = "Paused — rendering resumes where it stopped."
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Mixes a quiet procedural score under the narration (music at about −22 dB).
    private func addMusicBed(to url: URL, preset: MusicPreset) async throws {
        let decoded = try WAV.decode(Data(contentsOf: url))
        let speech = decoded.mono
        let seconds = Double(speech.count) / Double(decoded.sampleRate)
        let rate = decoded.sampleRate
        let mixed: [Float] = await Task.detached(priority: .utility) {
            let c = ProceduralComposer.compose(CompositionRequest(preset: preset, seed: 11, targetSeconds: seconds, title: "Score"))
            let stereo = MusicRenderer.render(c, sampleRate: rate, mix: .init(masterGain: 0.6, reverb: 0.4, brightness: 0.3))
            var out = speech
            for i in 0..<min(out.count, stereo.count / 2) {
                out[i] += 0.08 * (stereo[2 * i] + stereo[2 * i + 1]) * 0.5
            }
            return DSP.normalize(out, targetDBFS: -1.5)
        }.value
        try WAV.encode(samples: mixed, sampleRate: rate).write(to: url, options: .atomic)
    }

    func play(bookID: UUID, chapter: Int) {
        guard var b = book(bookID) else { return }
        let items: [PlaybackItem] = b.chapters.indices.filter { $0 >= chapter }.compactMap { i in
            guard let f = b.rendered[i] else { return nil }
            return PlaybackItem(title: b.chapters[i].title, subtitle: b.title, url: folder(b).appendingPathComponent(f), artworkSymbol: "book.fill")
        }
        guard !items.isEmpty else { render(bookID: bookID, chapter: chapter); return }
        b.lastChapter = chapter
        update(b)
        audio.play(items)
    }

    /// "Read the next chapter of my audiobook."
    func playNextChapter() -> String {
        guard let b = books.first else { return "No audiobooks yet. Import one in Studio ▸ Audiobooks." }
        let next = min(b.lastChapter + 1, b.chapters.count - 1)
        play(bookID: b.id, chapter: next)
        return "Playing \(b.chapters[next].title) of \(b.title)."
    }

    func addBookmark(bookID: UUID, note: String) {
        guard var b = book(bookID) else { return }
        b.bookmarks.append(Bookmark(chapter: b.lastChapter, fraction: audio.progress, note: note))
        update(b)
    }

    func deleteRenders(bookID: UUID) {
        guard var b = book(bookID) else { return }
        for f in b.rendered.values { try? FileManager.default.removeItem(at: folder(b).appendingPathComponent(f)) }
        b.rendered = [:]
        update(b)
    }
}
