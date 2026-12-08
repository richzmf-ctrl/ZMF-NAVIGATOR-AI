import Foundation
import AVFoundation
import Observation
import CryptoKit
import ZMFCore

struct PerformedAudio {
    var audio: RenderedAudio
    var plan: PerformancePlan
}

struct RenderedAudio {
    var samples: [Float]
    var sampleRate: Int
    var seconds: Double { Double(samples.count) / Double(max(sampleRate, 1)) }

    func resampled(to rate: Int) -> RenderedAudio {
        rate == sampleRate ? self : RenderedAudio(samples: DSP.resample(samples, from: sampleRate, to: rate), sampleRate: rate)
    }

    static func silence(_ seconds: Double, rate: Int) -> RenderedAudio {
        RenderedAudio(samples: [Float](repeating: 0, count: Int(seconds * Double(rate))), sampleRate: rate)
    }

    func writeWAV(to url: URL) throws {
        try WAV.encode(samples: samples, sampleRate: sampleRate).write(to: url, options: .atomic)
    }
}

enum SpeechError: LocalizedError {
    case voiceNotAuthorized(String)
    case profileMissing
    case noAudio
    case unsupportedStyle(String)
    var errorDescription: String? {
        switch self {
        case .voiceNotAuthorized(let use): return "This voice is not authorized for \(use)."
        case .profileMissing: return "Voice profile not found."
        case .noAudio: return "The speech engine produced no audio."
        case .unsupportedStyle(let m): return m
        }
    }
}

/// Persists voice profiles. Reference audio, voice conditioning and consent are encrypted.
@MainActor
@Observable
final class VoiceProfileStore {
    private(set) var profiles: [VoiceProfile] = []
    /// Set when the index exists but some or all records could not be read. The
    /// original file is preserved and never overwritten with an empty list.
    private(set) var loadWarning: String?
    @ObservationIgnored private var readOnly = false
    private let indexName = "voices.index"

    init() { load() }

    private var indexURL: URL { AppFiles.voices.appendingPathComponent(indexName) }

    /// Decodes each record on its own so one damaged entry cannot hide the others.
    private struct Lenient: Decodable {
        var value: VoiceProfile?
        init(from decoder: Decoder) throws { value = try? VoiceProfile(from: decoder) }
    }

    func load() {
        loadWarning = nil
        readOnly = false
        guard FileManager.default.fileExists(atPath: indexURL.path) else { profiles = []; return }
        guard let data = try? SecureStore.readEncrypted(indexURL),
              let list = try? JSONDecoder().decode([Lenient].self, from: data) else {
            profiles = []
            readOnly = true
            backup(suffix: "unreadable")
            loadWarning = "Your voice index could not be read. It was preserved (not deleted) and voice files remain on this iPhone. Use Voice Diagnostics or contact support before creating new voices."
            return
        }
        profiles = list.compactMap(\.value)
        if profiles.count < list.count {
            backup(suffix: "partial")
            loadWarning = "\(list.count - profiles.count) voice record(s) could not be read and were kept in a backup."
        }
        if profiles.contains(where: { $0.schemaVersion < VoiceProfile.currentSchema }) {
            // Versioned migration: back up the V0.1 index, then rewrite in the V0.2 format.
            backup(suffix: "v\(profiles.map(\.schemaVersion).min() ?? 1)")
            for i in profiles.indices { profiles[i].schemaVersion = VoiceProfile.currentSchema }
            persist()
        }
    }

    private func backup(suffix: String) {
        let dest = AppFiles.voices.appendingPathComponent("\(indexName).\(suffix)-\(Int(Date().timeIntervalSince1970)).bak")
        try? FileManager.default.copyItem(at: indexURL, to: dest)
    }

    private func persist() {
        guard !readOnly, let data = try? JSONEncoder().encode(profiles) else { return }
        try? SecureStore.writeEncrypted(data, to: indexURL)
    }

    func upsert(_ p: VoiceProfile) {
        if let i = profiles.firstIndex(where: { $0.id == p.id }) { profiles[i] = p } else { profiles.append(p) }
        persist()
    }

    func update(_ id: UUID, _ change: (inout VoiceProfile) -> Void) {
        guard var p = profile(id) else { return }
        change(&p)
        upsert(p)
    }

    func rename(_ id: UUID, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        update(id) { $0.displayName = n }
    }

    func toggleFavorite(_ id: UUID) { update(id) { $0.isFavorite.toggle() } }
    func setArchived(_ id: UUID, _ archived: Bool) { update(id) { $0.isArchived = archived } }

    /// Copies every file of a profile into a new profile (same consent record).
    @discardableResult
    func duplicate(_ id: UUID) -> VoiceProfile? {
        guard var p = profile(id) else { return nil }
        let newID = UUID()
        let src = p.folder
        p.id = newID
        p.displayName = "Copy of " + p.displayName
        p.createdAt = Date()
        p.isFavorite = false
        if FileManager.default.fileExists(atPath: src.path) {
            do { try FileManager.default.copyItem(at: src, to: p.folder) } catch { return nil }
        }
        upsert(p)
        return p
    }

    /// Changes the authorized uses after the owner re-confirms consent.
    func updateUsages(_ id: UUID, _ usages: Set<VoiceUsage>) {
        update(id) {
            $0.consent.grantedUsages = usages
            $0.consent.grantedAt = Date()
        }
    }

    func profile(_ id: UUID) -> VoiceProfile? { profiles.first { $0.id == id } }

    /// Removes every file belonging to the profile, including caches, then the record.
    func delete(_ id: UUID) {
        if let p = profile(id) {
            try? FileManager.default.removeItem(at: p.folder)
            Task { await PocketTTSEngine.shared.forget(cacheKey: id.uuidString) }
        }
        SpeechCache.purge(profileID: id)
        profiles.removeAll { $0.id == id }
        persist()
    }

    func revokeConsent(_ id: UUID) {
        guard var p = profile(id) else { return }
        p.consent.revokedAt = Date()
        p.approved = false
        upsert(p)
    }

    func writeFile(_ data: Data, name: String, profile: UUID) throws {
        let folder = AppFiles.voices.appendingPathComponent(profile.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try SecureStore.writeEncrypted(data, to: folder.appendingPathComponent(name))
    }

    func readFile(_ name: String, profile: UUID) throws -> Data {
        try SecureStore.readEncrypted(AppFiles.voices.appendingPathComponent(profile.uuidString).appendingPathComponent(name))
    }

    func storageBytes(_ id: UUID) -> Int64 { AppFiles.size(of: AppFiles.voices.appendingPathComponent(id.uuidString)) }
}

/// Disk cache of rendered prompts (e.g. maneuver audio), keyed by voice and text.
enum SpeechCache {
    static func key(voiceID: String, text: String) -> String {
        let digest = SHA256.hash(data: Data((voiceID + "|" + text).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func url(voiceID: String, text: String) -> URL {
        let safe = voiceID.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        let dir = AppFiles.speechCache.appendingPathComponent(safe, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(key(voiceID: voiceID, text: text) + ".wav")
    }

    static func purge(profileID: UUID) {
        let dir = AppFiles.speechCache.appendingPathComponent("clone_" + profileID.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }
}

/// Renders text to audio with any voice selection. All engines run on-device.
@MainActor
final class SpeechRenderer {
    let store: VoiceProfileStore
    private var activeSynths: [AVSpeechSynthesizer] = []

    init(store: VoiceProfileStore) { self.store = store }

    /// Every selectable voice, filtered to profiles authorized for `usage`.
    func availableVoices(for usage: VoiceUsage) -> [VoiceSelection] {
        var out: [VoiceSelection] = [.systemDefault]
        for p in store.profiles where p.allows(usage) {
            out.append(VoiceSelection(id: "clone:\(p.id.uuidString)", name: p.displayName, engine: p.engine, profileID: p.id,
                                      systemIdentifier: p.systemVoiceIdentifier))
        }
        if AVSpeechSynthesizer.personalVoiceAuthorizationStatus == .authorized {
            for v in AVSpeechSynthesisVoice.speechVoices() where v.voiceTraits.contains(.isPersonalVoice) {
                out.append(VoiceSelection(id: "personal:\(v.identifier)", name: "\(v.name) (Personal Voice)", engine: .personalVoice,
                                          profileID: nil, systemIdentifier: v.identifier))
            }
        }
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        let system = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(lang) && !$0.voiceTraits.contains(.isPersonalVoice) }
            .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
        out += system.prefix(12).map(VoiceSelection.system)
        return out
    }

    func selection(for id: String) -> VoiceSelection {
        if id.hasPrefix("clone:"), let uuid = UUID(uuidString: String(id.dropFirst(6))), let p = store.profile(uuid) {
            return VoiceSelection(id: id, name: p.displayName, engine: p.engine, profileID: uuid, systemIdentifier: p.systemVoiceIdentifier)
        }
        if id.hasPrefix("personal:") {
            let ident = String(id.dropFirst(9))
            return VoiceSelection(id: id, name: AVSpeechSynthesisVoice(identifier: ident)?.name ?? "Personal Voice", engine: .personalVoice,
                                  profileID: nil, systemIdentifier: ident)
        }
        if id.hasPrefix("system:") && id != VoiceSelection.systemDefaultID {
            let ident = String(id.dropFirst(7))
            if let v = AVSpeechSynthesisVoice(identifier: ident) { return .system(v) }
        }
        return .systemDefault
    }

    func render(_ text: String, voice: VoiceSelection, usage: VoiceUsage, rate: Double = 0.5) async throws -> RenderedAudio {
        try await renderOne(text, voice: voice, usage: usage, rate: rate, conditioningKey: nil)
    }

    /// Renders `text` as a requested performance. The returned plan says exactly what
    /// was produced (native style, labeled substitute, or the owner's recordings).
    func perform(_ text: String, voice: VoiceSelection, usage: VoiceUsage, style: PerformanceStyle,
                 rate: Double = 0.5, chunkCharacters: Int = 300, preferRecordedWhisper: Bool = false) async throws -> PerformedAudio {
        let plan: PerformancePlan
        var profile: VoiceProfile?
        if let id = voice.profileID, let p = store.profile(id) {
            guard p.allows(usage) else { throw SpeechError.voiceNotAuthorized(usage.displayName) }
            profile = p
            plan = p.plan(style, preferRecordedWhisper: preferRecordedWhisper)
        } else {
            let caps: EngineCapabilities = voice.engine == .personalVoice ? .personalVoice : .appleSystem
            plan = PerformanceResolver.plan(style, capabilities: caps, availableKeys: [], hasWhisperRecordings: false)
        }
        switch plan.rendering {
        case .unavailable:
            throw SpeechError.unsupportedStyle(plan.label)
        case .recordedClips:
            guard let p = profile else { throw SpeechError.profileMissing }
            var samples: [Float] = []
            for f in p.whisperRecordingFiles {
                let data = try store.readFile(f, profile: p.id)
                let d = try WAV.decode(data)
                samples += DSP.resample(d.mono, from: d.sampleRate, to: PocketTTSEngine.sampleRate)
                samples += [Float](repeating: 0, count: PocketTTSEngine.sampleRate / 2)
            }
            guard !samples.isEmpty else { throw SpeechError.noAudio }
            return PerformedAudio(audio: RenderedAudio(samples: samples, sampleRate: PocketTTSEngine.sampleRate), plan: plan)
        case .synthesize(let key):
            var out: [Float] = []
            var outRate = 0
            let pause = 0.18 * plan.prosody.pauseScale
            let adjustedRate = min(0.85, max(0.15, rate * plan.prosody.rate))
            for chunk in TextChunker.chunks(text, maxCharacters: chunkCharacters) {
                try Task.checkCancellation()
                var a = try await renderOne(chunk, voice: voice, usage: usage, rate: adjustedRate, conditioningKey: key)
                if outRate == 0 { outRate = a.sampleRate } else if a.sampleRate != outRate { a = a.resampled(to: outRate) }
                out += a.samples
                out += [Float](repeating: 0, count: Int(pause * Double(outRate)))
            }
            guard !out.isEmpty else { throw SpeechError.noAudio }
            if plan.prosody.gainDB < 0 { out = PerformanceDSP.soften(out, sampleRate: outRate, gainDB: plan.prosody.gainDB) }
            return PerformedAudio(audio: RenderedAudio(samples: out, sampleRate: outRate), plan: plan)
        }
    }

    private func renderOne(_ text: String, voice: VoiceSelection, usage: VoiceUsage, rate: Double, conditioningKey: String?) async throws -> RenderedAudio {
        switch voice.engine {
        case .pocketTTS:
            guard let id = voice.profileID, let p = store.profile(id) else { throw SpeechError.profileMissing }
            guard p.allows(usage) else { throw SpeechError.voiceNotAuthorized(usage.displayName) }
            let chosen = conditioningKey.flatMap { p.conditioningFiles[$0] }
            guard let file = chosen ?? p.conditioningFiles["default"] ?? p.conditioningFiles.values.first else { throw SpeechError.profileMissing }
            let conditioning = try store.readFile(file, profile: id)
            let samples = try await PocketTTSEngine.shared.synthesize(text: text, conditioning: conditioning, cacheKey: id.uuidString + "|" + file)
            guard !samples.isEmpty else { throw SpeechError.noAudio }
            return RenderedAudio(samples: samples, sampleRate: PocketTTSEngine.sampleRate)
        case .system, .personalVoice:
            if let id = voice.profileID, let p = store.profile(id), !p.allows(usage) {
                throw SpeechError.voiceNotAuthorized(usage.displayName)
            }
            return try await renderSystem(text, identifier: voice.systemIdentifier, rate: rate)
        }
    }

    /// Uses AVSpeechSynthesizer.write to capture on-device speech into PCM.
    private func renderSystem(_ text: String, identifier: String?, rate: Double) async throws -> RenderedAudio {
        let utterance = AVSpeechUtterance(string: text)
        if let identifier, let v = AVSpeechSynthesisVoice(identifier: identifier) {
            utterance.voice = v
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        }
        utterance.rate = Float(AVSpeechUtteranceMinimumSpeechRate + (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate) * Float(rate))
        let synth = AVSpeechSynthesizer()
        activeSynths.append(synth)
        defer { activeSynths.removeAll { $0 === synth } }

        final class Collector: @unchecked Sendable {
            var samples: [Float] = []
            var rate = 22_050
            var finished = false
        }
        let box = Collector()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            synth.write(utterance) { buffer in
                guard !box.finished else { return }
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    box.finished = true
                    cont.resume()
                    return
                }
                box.rate = Int(pcm.format.sampleRate)
                let n = Int(pcm.frameLength)
                if let f = pcm.floatChannelData {
                    box.samples.append(contentsOf: UnsafeBufferPointer(start: f[0], count: n))
                } else if let i = pcm.int16ChannelData {
                    box.samples.append(contentsOf: UnsafeBufferPointer(start: i[0], count: n).map { Float($0) / 32768 })
                } else if let i = pcm.int32ChannelData {
                    box.samples.append(contentsOf: UnsafeBufferPointer(start: i[0], count: n).map { Float($0) / 2_147_483_648 })
                }
            }
        }
        let collected = (samples: box.samples, rate: box.rate)
        guard !collected.samples.isEmpty else { throw SpeechError.noAudio }
        return RenderedAudio(samples: collected.samples, sampleRate: collected.rate)
    }

    /// Renders with a disk cache (used for navigation prompts).
    func renderCached(_ text: String, voice: VoiceSelection, usage: VoiceUsage, rate: Double) async throws -> URL {
        let cacheVoiceID = voice.profileID.map { "clone_" + $0.uuidString } ?? voice.id
        let url = SpeechCache.url(voiceID: cacheVoiceID, text: "\(Int(rate * 100))|" + text)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let audio = try await render(text, voice: voice, usage: usage, rate: rate)
        try audio.writeWAV(to: url)
        return url
    }
}
