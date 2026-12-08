import Foundation
import AVFoundation
import Observation
import ZMFCore

struct VoiceClip: Identifiable {
    let id = UUID()
    var sourceName: String
    var samples: [Float]          // mono, 24 kHz
    var report: ReferenceAudioReport
    var trimStart: Double = 0
    var trimEnd: Double
    var style: String = "default"

    var duration: Double { Double(samples.count) / Double(PocketTTSEngine.sampleRate) }

    var trimmed: [Float] {
        let r = PocketTTSEngine.sampleRate
        let s = max(0, min(samples.count, Int(trimStart * Double(r))))
        let e = max(s, min(samples.count, Int(trimEnd * Double(r))))
        return Array(samples[s..<e])
    }
}

@MainActor
@Observable
final class VoiceLabModel {
    enum Step: Int, CaseIterable { case consent, samples, build, review }
    /// Reference styles a Multi-Emotion profile can hold. "whisper" is experimental:
    /// Pocket TTS is not verified to reproduce true whispering from it.
    static let styleKeys = ["calm", "energetic", "serious", "expressive", "soft", "whisper"]

    var step: Step = .consent
    // Consent
    var ownerName = ""
    var ownerIsSelf = true
    var consentConfirmed = false
    var usages: Set<VoiceUsage> = [.navigation, .assistant, .radio, .podcast, .audiobook, .audioDrama, .privatePlayback]
    // Profile
    var displayName = ""
    var mode: CloneMode = .instant
    var enhance = true
    var clips: [VoiceClip] = []
    // Progress
    private(set) var status = ""
    private(set) var isWorking = false
    private(set) var error: String?
    private(set) var draft: VoiceProfile?
    private(set) var previewURL: URL?
    /// Optional sentence typed by the user to test the new voice with unseen words.
    var testSentence = ""
    /// Conditioning imported from an existing compatible Pocket TTS voice file.
    private(set) var importedConditioning: Data?
    private(set) var importedName: String?

    let store: VoiceProfileStore
    let renderer: SpeechRenderer
    let resources: AIResourceManager
    let settings: AppSettings

    init(store: VoiceProfileStore, renderer: SpeechRenderer, resources: AIResourceManager, settings: AppSettings) {
        self.store = store
        self.renderer = renderer
        self.resources = resources
        self.settings = settings
    }

    var canContinueFromConsent: Bool {
        consentConfirmed && !ownerName.trimmingCharacters(in: .whitespaces).isEmpty && !usages.isEmpty
    }

    var totalSpeechSeconds: Double { clips.reduce(0) { $0 + $1.report.speechSeconds } }

    func reset() {
        step = .consent
        ownerName = ""; ownerIsSelf = true; consentConfirmed = false
        displayName = ""; clips = []; status = ""; error = nil; draft = nil; previewURL = nil
        testSentence = ""; importedConditioning = nil; importedName = nil
    }

    // MARK: Samples

    func addAudio(from url: URL, name: String) async {
        isWorking = true
        status = "Reading \(name)…"
        error = nil
        defer { isWorking = false }
        do {
            var s = try await AudioImporter.loadMono(url: url, sampleRate: PocketTTSEngine.sampleRate)
            guard s.count > PocketTTSEngine.sampleRate / 2 else { throw AudioImportError.readFailed("recording is too short") }
            s = DSP.removeDC(s)
            status = "Analyzing speech, noise and clipping…"
            let samples = s
            let report = await Task.detached(priority: .userInitiated) {
                ReferenceAudioAnalyzer.analyze(samples, sampleRate: PocketTTSEngine.sampleRate)
            }.value
            var clip = VoiceClip(sourceName: name, samples: s, report: report, trimEnd: Double(s.count) / Double(PocketTTSEngine.sampleRate))
            // Start trimmed to the detected speech, with a little padding.
            if let first = report.speechSegments.first, let last = report.speechSegments.last {
                clip.trimStart = max(0, first.lowerBound - 0.2)
                clip.trimEnd = min(clip.duration, last.upperBound + 0.2)
            }
            if mode == .multiEmotion { clip.style = Self.styleKeys[min(clips.count, Self.styleKeys.count - 1)] }
            clips.append(clip)
            status = "Added \(name)."
        } catch {
            self.error = error.localizedDescription
            status = ""
        }
    }

    func removeClip(_ id: UUID) { clips.removeAll { $0.id == id } }

    // MARK: Build

    /// Picks the best ≤10 s reference from the given clips (Pocket TTS's input limit).
    private func reference(from candidates: [VoiceClip]) -> [Float] {
        var best: [Float] = []
        var bestScore = -Double.infinity
        for c in candidates {
            var x = c.trimmed
            if enhance { x = DSP.normalize(DSP.highPass(x, sampleRate: PocketTTSEngine.sampleRate), targetDBFS: -3) }
            let w = ReferenceAudioAnalyzer.bestWindow(x, sampleRate: PocketTTSEngine.sampleRate, maxSeconds: PocketTTSEngine.maxReferenceSeconds)
            let seg = Array(x[w])
            let r = ReferenceAudioAnalyzer.analyze(seg, sampleRate: PocketTTSEngine.sampleRate)
            let score = r.speechSeconds * 2 + Double(r.estimatedSNRdB) / 5 - Double(r.issues.count) * 3
            if score > bestScore { bestScore = score; best = seg }
        }
        return best
    }

    func buildProfile() async {
        error = nil
        guard !clips.isEmpty || importedConditioning != nil else { error = "Add at least one recording."; return }
        if !PocketTTSEngine.isFullyInstalled && !settings.allowModelDownloads {
            error = PocketTTSEngine.hasDownloadedFiles
                ? "Voice encoder model is missing and model downloads are turned off. Turn on downloads in Settings ▸ Privacy, then run Repair Voice Engine."
                : "The Pocket TTS model isn't installed and model downloads are turned off. Turn on downloads in Settings ▸ Privacy."
            return
        }
        isWorking = true
        defer { isWorking = false }
        let id = draft?.id ?? UUID()
        do {
            let groups: [String: [VoiceClip]] = clips.isEmpty ? [:] : (mode == .multiEmotion ? Dictionary(grouping: clips, by: \.style) : ["default": clips])
            var conditioning: [String: String] = [:]
            var refNames: [String] = []
            var firstReport: ReferenceAudioReport?
            for (style, group) in groups.sorted(by: { $0.key < $1.key }) {
                let ref = reference(from: group)
                guard Double(ref.count) / Double(PocketTTSEngine.sampleRate) >= PocketTTSEngine.minReferenceSeconds else {
                    throw NSError(domain: "ZMF", code: 3, userInfo: [NSLocalizedDescriptionKey: "Not enough clear speech in the \(style) sample."])
                }
                let report = ReferenceAudioAnalyzer.analyze(ref, sampleRate: PocketTTSEngine.sampleRate)
                if firstReport == nil || style == "default" { firstReport = report }
                status = PocketTTSEngine.isFullyInstalled ? "Creating voice conditioning on device (\(style))…"
                    : (PocketTTSEngine.hasDownloadedFiles ? "Downloading the voice encoder (one time)…" : "Downloading Pocket TTS model and voice encoder (one time, ~770 MB)…")
                let data = try await resources.run(.voiceCloning, size: .short, label: "Voice enrollment") {
                    try await PocketTTSEngine.shared.cloneVoice(samples24k: ref)
                }
                let condName = "conditioning-\(style).bin"
                try store.writeFile(data, name: condName, profile: id)
                conditioning[style] = condName
                let refName = "reference-\(style).wav.enc"
                try store.writeFile(WAV.encode(samples: ref, sampleRate: PocketTTSEngine.sampleRate), name: refName, profile: id)
                refNames.append(refName)
            }
            if let imported = importedConditioning, conditioning["default"] == nil {
                try store.writeFile(imported, name: "conditioning-default.bin", profile: id)
                conditioning["default"] = "conditioning-default.bin"
            }
            // Every profile has a default style: prefer calm, then the first recorded style.
            if conditioning["default"] == nil, let fallback = conditioning["calm"] ?? conditioning.values.sorted().first {
                conditioning["default"] = fallback
            }
            let name = displayName.trimmingCharacters(in: .whitespaces).isEmpty ? "\(ownerName)'s voice" : displayName
            var profile = VoiceProfile(
                id: id, displayName: name, avatarSymbol: "person.wave.2.fill", createdAt: Date(),
                consent: ConsentRecord(voiceOwnerName: ownerName, ownerIsAppUser: ownerIsSelf,
                                       statement: ConsentRecord.statementText(owner: ownerName, isSelf: ownerIsSelf),
                                       grantedUsages: usages, grantedAt: Date(), revokedAt: nil),
                engine: .pocketTTS, engineVersion: PocketTTSEngine.engineVersion, language: "en", cloneMode: mode,
                referenceFiles: refNames, conditioningFiles: conditioning, previewFile: nil, quality: firstReport,
                transcript: nil, speed: 1.0, approved: false, systemVoiceIdentifier: nil)
            store.upsert(profile)
            draft = profile
            status = "Generating preview…"
            try await generatePreview(&profile)
            store.upsert(profile)
            draft = profile
            status = "Listen to the preview, then approve, retry or delete."
            step = .review
        } catch {
            self.error = error.localizedDescription
            status = ""
        }
    }

    static let previewSentences = [
        "Hi! This is a preview of my new ZMF voice. Your adventure begins now.",
        "In five hundred feet, turn right. The road ahead looks clear.",
        "Welcome back to ZMF Radio. Let's make this drive one to remember.",
    ]

    private func generatePreview(_ profile: inout VoiceProfile) async throws {
        guard let cond = profile.conditioningFiles["default"] ?? profile.conditioningFiles.values.first else { return }
        let conditioning = try store.readFile(cond, profile: profile.id)
        let custom = testSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = custom.isEmpty ? Self.previewSentences.randomElement()! : custom
        let samples = try await PocketTTSEngine.shared.synthesize(text: text, conditioning: conditioning, cacheKey: profile.id.uuidString)
        let wav = WAV.encode(samples: samples, sampleRate: PocketTTSEngine.sampleRate)
        try store.writeFile(wav, name: "preview.wav.enc", profile: profile.id)
        profile.previewFile = "preview.wav.enc"
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(profile.id).wav")
        try wav.write(to: tmp)
        previewURL = tmp
        PreviewPlayer.shared.play(tmp)
    }

    func approve() {
        guard var p = draft else { return }
        p.approved = true
        store.upsert(p)
        status = "\(p.displayName) is ready to use."
        cleanupTemp()
        reset()
    }

    func retry() async {
        guard var p = draft else { return }
        await PocketTTSEngine.shared.forget(cacheKey: p.id.uuidString)
        do { try await generatePreview(&p); store.upsert(p); draft = p } catch { self.error = error.localizedDescription }
    }

    func discard() {
        if let p = draft { store.delete(p.id) }
        cleanupTemp()
        reset()
    }

    private func cleanupTemp() {
        if let u = previewURL { try? FileManager.default.removeItem(at: u) }
        previewURL = nil
    }

    // MARK: Importing an existing compatible voice

    /// Imports a Pocket TTS voice file saved by FluidAudio (`saveClonedVoice`).
    /// The file is validated by loading it with the engine before it is accepted.
    func importVoiceFile(_ url: URL) async {
        error = nil
        isWorking = true
        defer { isWorking = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard data.count > 1_000, data.count < 50_000_000 else {
                throw NSError(domain: "ZMF", code: 4, userInfo: [NSLocalizedDescriptionKey: "This file isn't a Pocket TTS voice file."])
            }
            status = "Checking the voice file with the engine…"
            try await PocketTTSEngine.shared.validateVoiceFile(data)
            importedConditioning = data
            importedName = url.lastPathComponent
            status = "Imported \(url.lastPathComponent). Continue to build the profile."
        } catch {
            self.error = "This voice file could not be loaded: " + PocketTTSEngine.explain(error)
            status = ""
        }
    }

    // MARK: Whisper recordings (played back as recordings, never relabeled as synthesis)

    func addWhisperRecording(profileID: UUID, from url: URL) async {
        error = nil
        do {
            var s = try await AudioImporter.loadMono(url: url, sampleRate: PocketTTSEngine.sampleRate, maxSeconds: 120)
            s = DSP.removeDC(s)
            let report = ReferenceAudioAnalyzer.analyze(s, sampleRate: PocketTTSEngine.sampleRate)
            if let first = report.speechSegments.first, let last = report.speechSegments.last {
                let a = max(0, Int((first.lowerBound - 0.3) * Double(PocketTTSEngine.sampleRate)))
                let b = min(s.count, Int((last.upperBound + 0.3) * Double(PocketTTSEngine.sampleRate)))
                if b > a { s = Array(s[a..<b]) }
            }
            guard s.count > PocketTTSEngine.sampleRate else { throw AudioImportError.readFailed("the whisper recording is too short") }
            let name = "whisper-\(UUID().uuidString.prefix(8)).wav.enc"
            try store.writeFile(WAV.encode(samples: DSP.normalize(s, targetDBFS: -6), sampleRate: PocketTTSEngine.sampleRate), name: name, profile: profileID)
            store.update(profileID) { $0.whisperRecordingFiles.append(name) }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func removeWhisperRecordings(profileID: UUID) {
        guard let p = store.profile(profileID) else { return }
        for f in p.whisperRecordingFiles { try? FileManager.default.removeItem(at: p.folder.appendingPathComponent(f)) }
        store.update(profileID) { $0.whisperRecordingFiles = [] }
    }

    func setAvatar(profileID: UUID, imageData: Data) {
        do {
            try store.writeFile(imageData, name: "avatar.jpg.enc", profile: profileID)
            store.update(profileID) { $0.avatarImageFile = "avatar.jpg.enc" }
        } catch { self.error = error.localizedDescription }
    }

    /// Speaks a sentence the user typed (new words, not from the reference) in a style.
    func testSpeak(_ p: VoiceProfile, text: String, style: PerformanceStyle) async -> String? {
        error = nil
        let sel = VoiceSelection(id: "clone:\(p.id.uuidString)", name: p.displayName, engine: p.engine, profileID: p.id,
                                 systemIdentifier: p.systemVoiceIdentifier)
        do {
            let r = try await resources.run(.speechSynthesis, size: .short, label: "Voice test") {
                try await renderer.perform(text, voice: sel, usage: .privatePlayback, style: style,
                                           chunkCharacters: resources.synthesisChunkCharacters)
            }
            PreviewPlayer.shared.play(r.audio)
            return r.plan.label
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    // MARK: Non-cloned profiles

    /// Creates a profile that uses an iOS system voice or Apple Personal Voice.
    func addSystemProfile(name: String, voice: AVSpeechSynthesisVoice, personal: Bool) {
        let p = VoiceProfile(
            id: UUID(), displayName: name, avatarSymbol: personal ? "person.crop.circle.badge.checkmark" : "waveform",
            createdAt: Date(),
            consent: ConsentRecord(voiceOwnerName: personal ? "Me (Apple Personal Voice)" : "Apple system voice", ownerIsAppUser: personal,
                                   statement: personal ? "Authorized through Apple's Personal Voice permission." : "Synthetic system voice.",
                                   grantedUsages: personal ? [.navigation, .assistant, .privatePlayback, .audiobook, .radio, .podcast] : Set(VoiceUsage.allCases),
                                   grantedAt: Date(), revokedAt: nil),
            engine: personal ? .personalVoice : .system, engineVersion: "iOS", language: voice.language, cloneMode: .instant,
            referenceFiles: [], conditioningFiles: [:], previewFile: nil, quality: nil, transcript: nil, speed: 1,
            approved: true, systemVoiceIdentifier: voice.identifier)
        store.upsert(p)
    }

    func previewProfile(_ p: VoiceProfile) async {
        do {
            let sel = VoiceSelection(id: "clone:\(p.id.uuidString)", name: p.displayName, engine: p.engine, profileID: p.id,
                                     systemIdentifier: p.systemVoiceIdentifier)
            let audio = try await renderer.render(Self.previewSentences[1], voice: sel, usage: .privatePlayback)
            PreviewPlayer.shared.play(audio)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
