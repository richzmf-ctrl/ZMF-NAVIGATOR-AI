import Foundation
import FluidAudio
import ZMFCore

/// On-device voice cloning and synthesis using Kyutai Pocket TTS through FluidAudio's
/// Core ML runtime. Model files are downloaded once (with the user's permission) into
/// the app's Models folder; synthesis and cloning never leave the device.
///
/// V0.2.0: the voice encoder (Mimi) that cloning needs is a separate download that
/// FluidAudio fetches lazily on the first clone. V0.1 only checked the main model,
/// so the first clone failed offline even with the model "installed". The engine now
/// verifies every required file, prefetches the encoder, and can repair itself.
actor PocketTTSEngine {
    static let shared = PocketTTSEngine()

    enum State: Equatable {
        case notInstalled
        case preparing
        case ready
        case failed(String)
    }

    private(set) var state: State = .notInstalled
    private(set) var lastError: String?
    private(set) var lastSuccess: Date?
    private(set) var lastGenerationSeconds: Double?
    private(set) var lastRealTimeFactor: Double?
    private var manager: PocketTtsManager?
    private var voiceCache: [String: PocketTtsVoiceData] = [:]

    /// FluidAudio's documented limits for cloning input (24 kHz mono, 1–10 s).
    static let sampleRate = 24_000
    static let maxReferenceSeconds = 10.0
    static let minReferenceSeconds = 1.0
    static let engineVersion = "FluidAudio 0.18.6 / Pocket TTS english (v2.1)"
    static let language: PocketTtsLanguage = .english

    static var modelDirectory: URL { AppFiles.models.appendingPathComponent("PocketTTS", isDirectory: true) }

    // MARK: Files and integrity

    /// `<dir>/Models/pocket-tts-coreml`, FluidAudio's cache layout for this repo.
    static var repoDirectory: URL {
        modelDirectory.appendingPathComponent(PocketTtsConstants.defaultModelsSubdirectory, isDirectory: true)
            .appendingPathComponent(Repo.pocketTts.folderName, isDirectory: true)
    }

    static var languageRoot: URL { repoDirectory.appendingPathComponent(language.repoSubdirectory, isDirectory: true) }

    static var requiredFiles: [String] {
        ModelNames.PocketTTS.requiredModels(precision: .fp16, placement: .gpu).sorted()
    }

    static var encoderURL: URL { repoDirectory.appendingPathComponent(ModelNames.PocketTTS.mimiEncoderFile) }

    /// Files that must exist for synthesis, by name; empty when complete.
    static var missingFiles: [String] {
        requiredFiles.filter { !FileManager.default.fileExists(atPath: languageRoot.appendingPathComponent($0).path) }
    }

    static var hasDownloadedFiles: Bool { missingFiles.isEmpty }
    static var hasEncoder: Bool { FileManager.default.fileExists(atPath: encoderURL.path) }
    /// True only when everything needed to clone offline is on disk.
    static var isFullyInstalled: Bool { hasDownloadedFiles && hasEncoder }
    static var installedBytes: Int64 { AppFiles.size(of: modelDirectory) }
    static let approximateDownloadMB = 770
    static let license = "Pocket TTS weights: CC-BY-4.0 (Kyutai). FluidAudio runtime: Apache-2.0."

    func status() -> VoiceEngineStatus {
        var initError: String?
        if case .failed(let m) = state { initError = m }
        return VoiceEngineStatus(modelFilesPresent: Self.hasDownloadedFiles, missingModelFiles: Self.missingFiles,
                                 encoderPresent: Self.hasEncoder, engineInitialized: state == .ready,
                                 initializationError: initError, installedBytes: Self.installedBytes)
    }

    // MARK: Lifecycle

    /// Downloads (first time) and loads the models. Requires network only if files are missing.
    func prepare() async throws {
        if state == .ready, manager != nil { return }
        state = .preparing
        do {
            try FileManager.default.createDirectory(at: Self.modelDirectory, withIntermediateDirectories: true)
            let m = PocketTtsManager(language: Self.language, directory: Self.modelDirectory)
            try await m.initialize()
            manager = m
            state = .ready
        } catch {
            let message = Self.explain(error)
            state = .failed(message)
            lastError = message
            throw VoiceEngineError.initialization(message)
        }
    }

    /// Makes sure the Mimi voice encoder is on disk so cloning works offline later.
    func prefetchEncoder() async throws {
        if Self.hasEncoder { return }
        do {
            _ = try await PocketTtsResourceDownloader.ensureMimiEncoder(directory: Self.modelDirectory)
        } catch {
            let message = "The voice encoder model could not be downloaded: \(Self.explain(error))"
            lastError = message
            throw VoiceEngineError.encoderMissing(message)
        }
    }

    /// Installs everything needed for offline cloning: models, encoder, then loads.
    func install() async throws {
        try await prepare()
        try await prefetchEncoder()
    }

    func unload() async {
        if let m = manager { await m.cleanup() }
        manager = nil
        voiceCache.removeAll()
        state = .notInstalled
    }

    /// Repair Voice Engine: verifies dependencies, re-downloads missing or corrupted
    /// files, reinitializes the engine and runs a short synthesis self-test.
    /// Returns a human-readable log of each step.
    func repair(allowDownloads: Bool) async -> [String] {
        var log: [String] = []
        await unload()
        log.append("Unloaded the voice engine.")
        let missing = Self.missingFiles
        if missing.isEmpty { log.append("All \(Self.requiredFiles.count) model components are present.") }
        else { log.append("Missing model components: \(missing.joined(separator: ", ")).") }
        log.append(Self.hasEncoder ? "Voice encoder is present." : "Voice encoder is missing.")
        if (!missing.isEmpty || !Self.hasEncoder) && !allowDownloads {
            log.append("Model downloads are turned off in Settings ▸ Privacy. Turn them on to repair.")
            return log
        }
        do {
            try await prepare()
            log.append("Engine initialized.")
        } catch {
            log.append("Initialization failed: \(Self.explain(error)).")
            guard allowDownloads else { return log }
            // Files exist but would not load: treat as corrupted, remove and download again.
            log.append("Removing the damaged model files and downloading them again…")
            try? FileManager.default.removeItem(at: Self.languageRoot)
            do {
                try await prepare()
                log.append("Engine initialized after re-download.")
            } catch {
                log.append("Still failing: \(Self.explain(error)). Check the connection and free storage, then try again.")
                return log
            }
        }
        do {
            try await prefetchEncoder()
            log.append("Voice encoder ready (cloning now works offline).")
        } catch {
            log.append(Self.explain(error))
        }
        do {
            let start = Date()
            let s = try await synthesize(text: "Voice engine check complete.", builtInVoice: PocketTtsConstants.defaultVoice)
            let secs = Date().timeIntervalSince(start)
            log.append(String(format: "Self-test generated %.1f s of audio in %.1f s.", Double(s.count) / Double(Self.sampleRate), secs))
        } catch {
            log.append("Self-test synthesis failed: \(Self.explain(error)).")
        }
        return log
    }

    private func ready() async throws -> PocketTtsManager {
        if let m = manager { return m }
        try await prepare()
        guard let m = manager else { throw VoiceEngineError.initialization("The voice engine did not load.") }
        return m
    }

    // MARK: Cloning and synthesis

    /// Builds speaker conditioning from natural speech (no fixed phrase needed).
    /// Returns the conditioning serialized by FluidAudio, which the caller encrypts.
    func cloneVoice(samples24k: [Float]) async throws -> Data {
        let m = try await ready()
        if !Self.hasEncoder { try await prefetchEncoder() }
        do {
            let voice = try await m.cloneVoice(from: samples24k)
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".voice")
            defer { try? FileManager.default.removeItem(at: tmp) }
            try m.saveClonedVoice(voice, to: tmp)
            let data = try Data(contentsOf: tmp)
            lastSuccess = Date()
            lastError = nil
            return data
        } catch {
            let message = Self.explain(error)
            lastError = message
            throw VoiceEngineError.cloning(message)
        }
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
        let start = Date()
        do {
            let voice = try voiceData(from: conditioning, cacheKey: cacheKey, manager: m)
            let wav = try await m.synthesize(text: text, voiceData: voice)
            let out = try WAV.decode(wav).mono
            record(samples: out.count, since: start)
            return out
        } catch {
            lastError = Self.explain(error)
            throw error
        }
    }

    /// Synthesizes with one of Pocket TTS's bundled fictional voices.
    func synthesize(text: String, builtInVoice: String) async throws -> [Float] {
        let m = try await ready()
        let start = Date()
        let wav = try await m.synthesize(text: text, voice: builtInVoice)
        let out = try WAV.decode(wav).mono
        record(samples: out.count, since: start)
        return out
    }

    private func record(samples: Int, since start: Date) {
        let elapsed = Date().timeIntervalSince(start)
        let audioSeconds = Double(samples) / Double(Self.sampleRate)
        lastGenerationSeconds = elapsed
        lastRealTimeFactor = audioSeconds > 0 ? elapsed / audioSeconds : nil
        lastSuccess = Date()
        lastError = nil
    }

    /// Drops cached conditioning for a profile (keys start with the profile id).
    func forget(cacheKey: String) {
        voiceCache = voiceCache.filter { !$0.key.hasPrefix(cacheKey) }
    }

    /// Validates a serialized Pocket TTS voice file (e.g. one exported from
    /// FluidAudio's `saveClonedVoice`) by loading it with the engine.
    func validateVoiceFile(_ data: Data) async throws {
        let m = try await ready()
        let key = "validate-" + UUID().uuidString
        _ = try voiceData(from: data, cacheKey: key, manager: m)
        voiceCache[key] = nil
    }

    func releaseVoiceCache() { voiceCache.removeAll() }

    /// Translates FluidAudio and system errors into actionable language.
    static func explain(_ error: Error) -> String {
        if let e = error as? VoiceEngineError { return e.localizedDescription }
        if let e = error as? PocketTTSError {
            switch e {
            case .downloadFailed(let m): return "The model download failed (\(m)). Check the connection and try Repair Voice Engine."
            case .corruptedModel(let m): return "Model file \(m) is damaged. Repair Voice Engine re-downloads it."
            case .modelNotFound(let m): return "Model \(m) is missing. Repair Voice Engine downloads it."
            case .processingFailed(let m): return "The voice engine could not process this audio (\(m))."
            }
        }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "No internet connection for the one-time model download. Connect once, then everything runs offline." }
        if ns.domain == NSCocoaErrorDomain && (ns.code == CocoaError.Code.fileWriteOutOfSpace.rawValue) { return "Not enough free storage to install the voice model." }
        return error.localizedDescription
    }
}

enum VoiceEngineError: LocalizedError {
    case initialization(String)
    case encoderMissing(String)
    case cloning(String)
    var errorDescription: String? {
        switch self {
        case .initialization(let m): return "Model initialization failed. \(m)"
        case .encoderMissing(let m): return "Voice encoder model is missing. \(m)"
        case .cloning(let m): return "Voice cloning failed. \(m)"
        }
    }
}
