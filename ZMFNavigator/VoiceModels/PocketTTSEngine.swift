import Foundation
import FluidAudio
import ZMFCore

/// On-device voice cloning and synthesis using Kyutai Pocket TTS through FluidAudio's
/// Core ML runtime. Model files are downloaded once (with the user's permission) into
/// the app's Models folder; synthesis and cloning never leave the device.
actor PocketTTSEngine {
    static let shared = PocketTTSEngine()

    enum State: Equatable {
        case notInstalled
        case preparing
        case ready
        case failed(String)
    }

    private(set) var state: State = .notInstalled
    private var manager: PocketTtsManager?
    private var voiceCache: [String: PocketTtsVoiceData] = [:]

    /// FluidAudio's documented limits for cloning input (24 kHz mono, 1–10 s).
    static let sampleRate = 24_000
    static let maxReferenceSeconds = 10.0
    static let minReferenceSeconds = 1.0
    static let engineVersion = "FluidAudio 0.18.6 / PocketTTS english"

    static var modelDirectory: URL { AppFiles.models.appendingPathComponent("PocketTTS", isDirectory: true) }

    static var hasDownloadedFiles: Bool {
        AppFiles.size(of: modelDirectory) > 50_000_000
    }

    /// Downloads (first time) and loads the models. Requires network only if files are missing.
    func prepare() async throws {
        if state == .ready, manager != nil { return }
        state = .preparing
        do {
            try FileManager.default.createDirectory(at: Self.modelDirectory, withIntermediateDirectories: true)
            let m = PocketTtsManager(directory: Self.modelDirectory)
            try await m.initialize()
            manager = m
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    func unload() async {
        if let m = manager { await m.cleanup() }
        manager = nil
        voiceCache.removeAll()
        state = .notInstalled
    }

    private func ready() async throws -> PocketTtsManager {
        if let m = manager { return m }
        try await prepare()
        guard let m = manager else { throw CocoaError(.featureUnsupported) }
        return m
    }

    /// Builds speaker conditioning from natural speech (no fixed phrase needed).
    /// Returns the conditioning serialized by FluidAudio, which the caller encrypts.
    func cloneVoice(samples24k: [Float]) async throws -> Data {
        let m = try await ready()
        let voice = try await m.cloneVoice(from: samples24k)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".voice")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try m.saveClonedVoice(voice, to: tmp)
        return try Data(contentsOf: tmp)
    }

    private func voiceData(from serialized: Data, cacheKey: String, manager m: PocketTtsManager) throws -> PocketTtsVoiceData {
        if let v = voiceCache[cacheKey] { return v }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".voice")
        try serialized.write(to: tmp, options: .completeFileProtection)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let v = try m.loadClonedVoice(from: tmp)
        voiceCache[cacheKey] = v
        return v
    }

    /// Synthesizes with a cloned voice. Returns mono samples at 24 kHz.
    func synthesize(text: String, conditioning: Data, cacheKey: String) async throws -> [Float] {
        let m = try await ready()
        let voice = try voiceData(from: conditioning, cacheKey: cacheKey, manager: m)
        let wav = try await m.synthesize(text: text, voiceData: voice)
        return try WAV.decode(wav).mono
    }

    /// Synthesizes with one of Pocket TTS's bundled fictional voices.
    func synthesize(text: String, builtInVoice: String) async throws -> [Float] {
        let m = try await ready()
        let wav = try await m.synthesize(text: text, voice: builtInVoice)
        return try WAV.decode(wav).mono
    }

    func forget(cacheKey: String) {
        voiceCache[cacheKey] = nil
    }
}
