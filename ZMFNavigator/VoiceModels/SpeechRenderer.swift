import Foundation
import AVFoundation
import Observation
import CryptoKit
import ZMFCore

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
    var errorDescription: String? {
        switch self {
        case .voiceNotAuthorized(let use): return "This voice is not authorized for \(use)."
        case .profileMissing: return "Voice profile not found."
        case .noAudio: return "The speech engine produced no audio."
        }
    }
}

/// Persists voice profiles. Reference audio, voice conditioning and consent are encrypted.
@MainActor
@Observable
final class VoiceProfileStore {
    private(set) var profiles: [VoiceProfile] = []
    private let indexName = "voices.index"

    init() { load() }

    private var indexURL: URL { AppFiles.voices.appendingPathComponent(indexName) }

    func load() {
        guard let data = try? SecureStore.readEncrypted(indexURL),
              let list = try? JSONDecoder().decode([VoiceProfile].self, from: data) else { profiles = []; return }
        profiles = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        try? SecureStore.writeEncrypted(data, to: indexURL)
    }

    func upsert(_ p: VoiceProfile) {
        if let i = profiles.firstIndex(where: { $0.id == p.id }) { profiles[i] = p } else { profiles.append(p) }
        persist()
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
        switch voice.engine {
        case .pocketTTS:
            guard let id = voice.profileID, let p = store.profile(id) else { throw SpeechError.profileMissing }
            guard p.allows(usage) else { throw SpeechError.voiceNotAuthorized(usage.displayName) }
            guard let file = p.conditioningFiles["default"] ?? p.conditioningFiles.values.first else { throw SpeechError.profileMissing }
            let conditioning = try store.readFile(file, profile: id)
            let samples = try await PocketTTSEngine.shared.synthesize(text: text, conditioning: conditioning, cacheKey: id.uuidString)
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
