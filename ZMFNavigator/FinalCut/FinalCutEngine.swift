import Foundation
import AVFoundation
import Observation
import ZMFCore

enum FinalCutError: LocalizedError {
    case notFound, nothingToExport, encoder(String)
    var errorDescription: String? {
        switch self {
        case .notFound: return "Production not found."
        case .nothingToExport: return "Nothing to export yet. Generate the voice segments first."
        case .encoder(let m): return "Audio export failed: \(m)"
        }
    }
}

/// Runs the Final Cut pipeline for any production: Writers' Room (on-device model or
/// labeled templates), sequential voice performance (one model at a time, one file per
/// segment, checkpointed after every segment), sound design, mixing, QA and export.
@MainActor
@Observable
final class FinalCutEngine {
    private(set) var activeID: UUID?
    private(set) var status = ""
    private(set) var progress: Double = 0
    private(set) var error: String?
    private(set) var lastQA: QAReport?
    var isWorking: Bool { activeID != nil }

    let store: ProductionStore
    let renderer: SpeechRenderer
    let resources: AIResourceManager
    let llm: LocalLanguageModel
    let settings: AppSettings
    @ObservationIgnored private var task: Task<Void, Never>?

    static let voiceRate = 24_000

    init(store: ProductionStore, renderer: SpeechRenderer, resources: AIResourceManager, llm: LocalLanguageModel, settings: AppSettings) {
        self.store = store
        self.renderer = renderer
        self.resources = resources
        self.llm = llm
        self.settings = settings
    }

    static func usage(for d: ProductionDivision) -> VoiceUsage {
        switch d {
        case .asmr: return .asmr
        case .talkShow: return .talkShow
        case .podcast: return .podcast
        case .game: return .games
        case .storyWorld: return .audiobook
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        activeID = nil
        status = "Stopped. Finished segments are saved; continue any time."
    }

    private func begin(_ id: UUID, _ work: @escaping @MainActor () async throws -> Void) {
        guard activeID == nil else { error = "Another production is running. Jobs run one at a time."; return }
        activeID = id
        error = nil
        progress = 0
        task = Task { @MainActor in
            do { try await work() }
            catch is CancellationError { }
            catch { self.error = error.localizedDescription; self.status = "" }
            self.activeID = nil
            self.task = nil
        }
    }

    // MARK: Full pipeline

    /// Write (if a language model is available and the script is still the template), render every
    /// pending segment, then mix and export. Safe to call again after an interruption.
    func produce(_ id: UUID, rewriteWithModel: Bool) {
        begin(id) {
            if rewriteWithModel, let d = self.store.doc(id), d.author == .template, d.segments.allSatisfy({ $0.audioFile == nil }) {
                try await self.writersRoom(id)
            }
            try await self.renderPending(id)
            try await self.exportMix(id)
        }
    }

    func renderOnly(_ id: UUID) { begin(id) { try await self.renderPending(id) } }
    func exportOnly(_ id: UUID) { begin(id) { try await self.exportMix(id) } }
    func rewrite(_ id: UUID) { begin(id) { try await self.writersRoom(id) } }

    /// Regenerates one segment only.
    func regenerate(_ id: UUID, segment: UUID) {
        store.update(id) { $0.regenerate(segment) }
        begin(id) { try await self.renderPending(id) }
    }

    // MARK: Writers' Room

    private func writersRoom(_ id: UUID) async throws {
        guard var d = store.doc(id) else { throw FinalCutError.notFound }
        d.stage = .writersRoom
        store.save(d)
        guard llm.availability.isAvailable else {
            status = "On-device language model unavailable: keeping the template script (labeled as templates)."
            return
        }
        let dialogueIdx = d.segments.indices.filter { d.segments[$0].kind == .dialogue && d.segments[$0].status != .removed }
        guard !dialogueIdx.isEmpty else { return }
        let names = d.cast.map(\.name)
        var replaced = 0
        let chunk = 16
        var start = 0
        var guardRep = RepetitionGuard()
        while start < dialogueIdx.count {
            try Task.checkCancellation()
            let slice = Array(dialogueIdx[start..<min(start + chunk, dialogueIdx.count)])
            status = "Writers’ Room: lines \(start + 1)–\(start + slice.count) of \(dialogueIdx.count)"
            progress = Double(start) / Double(dialogueIdx.count)
            let order = slice.map { i in d.member(d.segments[i].speakerID)?.name ?? names.first ?? "Host" }
            let prompt = writersPrompt(d, order: order)
            let raw: String
            do {
                raw = try await resources.run(.languageModel, size: .standard, label: "Writers’ Room") {
                    try await llm.generate(instructions: Self.instructions(for: d), prompt: prompt, temperature: 0.8)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                status = "Language model stopped (\(error.localizedDescription)); remaining lines stay as templates."
                break
            }
            let lines = guardRep.filter(ScriptParser.parse(raw, speakers: names))
            var pool = lines
            for i in slice {
                let who = d.member(d.segments[i].speakerID)?.name
                if let j = pool.firstIndex(where: { $0.speaker == who }) ?? (pool.isEmpty ? nil : 0) {
                    let text = Self.clean(pool.remove(at: j).text)
                    if !text.isEmpty { d.segments[i].text = text; replaced += 1 }
                }
            }
            start += chunk
        }
        d.author = replaced == 0 ? .template : (replaced >= dialogueIdx.count ? .languageModel : .mixed)
        d.stage = .casting
        store.save(d)
        status = "Script ready (\(d.author.rawValue))."
    }

    static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > 400 { t = String(t.prefix(400)) }
        return t
    }

    static func instructions(for d: ProductionDocument) -> String {
        var base = "You write original scripts for ZMF Navigator productions. Never present fiction as fact. Never invent real people's statements, endorsements, private details or announced projects."
        if d.isSimulation { base += " Guests are original fictional personalities; this is a labeled simulation." }
        if d.division == .asmr { base += " The tone is calm, quiet and sleepy." }
        return base
    }

    private func writersPrompt(_ d: ProductionDocument, order: [String]) -> String {
        if d.division == .asmr {
            let cfgLike = d.cast.map { "\($0.name)\($0.character.map { " as \($0)" } ?? "") (\($0.personality))" }.joined(separator: "; ")
            return """
            Write \(order.count) short lines for the calm ASMR production "\(d.title)". Topic: \(d.topic). \(d.summary)
            Performers: \(cfgLike).
            Speakers in this exact order: \(order.joined(separator: ", ")).
            Gentle, kind and slow; one or two sentences per line. Format every line as NAME: text
            """
        }
        let cast = d.cast.map { "\($0.name) (\($0.role.displayName), \($0.personality))" }.joined(separator: "; ")
        return """
        Write \(order.count) lines of natural dialogue for "\(d.title)", a \(d.division.displayName) episode about \(d.topic). \(d.summary)
        Cast: \(cast).
        Speakers in this exact order: \(order.joined(separator: ", ")).
        Keep it conversational and specific, avoid repeating ideas. Format every line as NAME: text
        """
    }

    // MARK: Voice Performance Studio

    private func renderPending(_ id: UUID) async throws {
        guard var d = store.doc(id) else { throw FinalCutError.notFound }
        d.stage = .voicePerformance
        store.save(d)
        let usage = Self.usage(for: d.division)
        let pending = d.pendingVoiceSegments
        let total = max(1, pending.count)
        var failures: [String] = []
        for (n, seg) in pending.enumerated() {
            try Task.checkCancellation()
            guard let member = d.member(seg.speakerID) else { continue }
            status = "Voice Performance: \(member.name), segment \(n + 1) of \(pending.count)"
            if let r = resources.pausedReason { status += " — \(r)" }
            progress = Double(n) / Double(total)
            let voice = renderer.selection(for: member.voiceID)
            let text = settings.pronunciation.apply(to: seg.text)
            do {
                let performed = try await resources.run(.speechSynthesis, size: .production, label: "Voice: \(member.name)") {
                    try await renderer.perform(text, voice: voice, usage: usage, style: seg.style,
                                               rate: settings.speechRate, chunkCharacters: resources.synthesisChunkCharacters)
                }
                let audio = performed.audio.resampled(to: Self.voiceRate)
                let file = try store.writeSegment(audio.samples, sampleRate: Self.voiceRate, production: id, segment: seg.id)
                guard var fresh = store.doc(id), let i = fresh.segments.firstIndex(where: { $0.id == seg.id }) else { continue }
                store.removeFile(fresh.segments[i].audioFile, production: id)
                fresh.segments[i].audioFile = file
                fresh.segments[i].renderedSeconds = audio.seconds
                fresh.segments[i].renderLabel = performed.plan.label
                fresh.segments[i].status = .generated
                fresh.exportedFile = nil
                store.save(fresh)   // checkpoint: an interrupted job resumes from here
                d = fresh
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures.append("\(member.name): \(error.localizedDescription)")
                store.update(id) { doc in
                    if let i = doc.segments.firstIndex(where: { $0.id == seg.id }) {
                        doc.segments[i].status = .failed
                        doc.segments[i].note = error.localizedDescription
                    }
                }
                // Authorization and missing-model errors repeat for every line: stop early.
                if error is SpeechError || error is ResourceError || error is VoiceEngineError { break }
            }
        }
        progress = 1
        if let f = failures.first {
            throw NSError(domain: "ZMF.FinalCut", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "\(failures.count) segment(s) failed. First: \(f). Fix it, then tap Continue — finished segments are kept."])
        }
        status = "All voice segments generated."
    }

    // MARK: Sound design, mixing, QA, export

    private func exportMix(_ id: UUID) async throws {
        guard var d = store.doc(id) else { throw FinalCutError.notFound }
        d.stage = .soundDesign
        store.save(d)
        let timeline = TimelineBuilder.build(d)
        guard !timeline.placements.isEmpty else { throw FinalCutError.nothingToExport }
        let sr = d.mix.sampleRate

        status = "Sound Design: preparing triggers, ambience and music…"
        var clips: [String: [Float]] = [:]
        for name in timeline.requiredClips {
            try Task.checkCancellation()
            if name.hasPrefix("trigger:"), let k = TriggerKind(rawValue: String(name.dropFirst(8))) {
                let (p, _) = d.triggerParams(k)
                clips[name] = await Self.offMain { TriggerSynth.loop(k, seconds: 30, sampleRate: sr, params: p) }
            } else if name.hasPrefix("ambience:"), let k = TriggerKind(rawValue: String(name.dropFirst(9))) {
                let (p, _) = d.triggerParams(k)
                clips[name] = await Self.offMain { TriggerSynth.loop(k, seconds: 90, sampleRate: sr, params: p, crossfade: 6) }
            } else if name.hasPrefix("music:"), let cue = MusicCue(rawValue: String(name.dropFirst(6))) {
                let preset = d.musicPreset ?? .cinematic
                let seconds = cue == .bed ? 60.0 : 14.0
                let seed = UInt64(d.title.unicodeScalars.reduce(7) { $0 &* 31 &+ Int($1.value) } & 0xFFFF) &+ (cue == .closingTheme ? 1 : 0)
                clips[name] = await Self.offMain {
                    let c = ProceduralComposer.compose(CompositionRequest(preset: preset, seed: seed, targetSeconds: seconds, title: cue.rawValue))
                    let st = MusicRenderer.render(c, sampleRate: sr, maxSeconds: seconds)
                    return stride(from: 0, to: st.count - 1, by: 2).map { (st[$0] + st[$0 + 1]) * 0.5 }
                }
            } else if name.hasPrefix("fx:"), let e = SoundEffect(rawValue: String(name.dropFirst(3))) {
                clips[name] = await Self.offMain { EffectSynth.render(e, seconds: e == .applause ? 4 : 1.5, sampleRate: sr) }
            } else {
                let decoded = try store.readSegment(name, production: id)
                let mono = decoded.mono
                let rate = decoded.sampleRate
                clips[name] = await Self.offMain { DSP.resample(mono, from: rate, to: sr) }
            }
        }

        d.stage = .audioEngineering
        store.save(d)
        let fileName = Self.safeFileName(d.title) + ".m4a"
        let folder = ProductionStore.folder(id)
        let tmpURL = folder.appendingPathComponent("export-in-progress.m4a")
        try? FileManager.default.removeItem(at: tmpURL)
        let mix = d.mix
        let placements = timeline.placements
        let duration = timeline.duration
        let bitRate = duration > 7_200 ? 96_000 : 160_000
        status = String(format: "Audio Engineering: mixing %.0f minutes…", duration / 60)

        let acc: ProductionQA.Accumulator = try await resources.run(.audioMixing, size: .production, label: "Mixing \(d.title)") {
            let reporter = ProgressReporter { [weak self] f in self?.progress = f }
            let job = Task.detached(priority: .userInitiated) {
                try Self.mixToFile(clips: clips, placements: placements, duration: duration, settings: mix,
                                   url: tmpURL, bitRate: bitRate, progress: reporter)
            }
            return try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        }
        try Task.checkCancellation()

        d = store.doc(id) ?? d
        d.stage = .qualityAssurance
        let qa = ProductionQA.report(acc, sampleRate: sr, doc: d, timeline: timeline)
        lastQA = qa
        d.qaReport = qa
        let finalURL = folder.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: finalURL)
        try FileManager.default.moveItem(at: tmpURL, to: finalURL)
        try? (finalURL as NSURL).setResourceValue(URLFileProtection.completeUntilFirstUserAuthentication, forKey: .fileProtectionKey)
        d.exportedFile = fileName
        d.exportedSeconds = duration
        d.stage = .finalCut
        store.save(d)
        progress = 1
        status = qa.passed ? "Exported \(fileName). Quality checks passed." : "Exported with notes: " + qa.issues.joined(separator: " ")
    }

    static func safeFileName(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(.init(charactersIn: " -_"))
        let cleaned = String(s.unicodeScalars.filter { allowed.contains($0) })
        return cleaned.isEmpty ? "ZMF Production" : String(cleaned.prefix(60))
    }

    static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated) { work() }.value
    }

    final class ProgressReporter: @unchecked Sendable {
        let report: @MainActor (Double) -> Void
        init(_ report: @escaping @MainActor (Double) -> Void) { self.report = report }
        func send(_ f: Double) { Task { @MainActor in self.report(f) } }
    }

    /// Mixes block by block into an AAC file, so hours of audio never sit in memory.
    nonisolated static func mixToFile(clips: [String: [Float]], placements: [Placement], duration: Double, settings: MixSettings,
                                      url: URL, bitRate: Int, progress: ProgressReporter) throws -> ProductionQA.Accumulator {
        let sr = settings.sampleRate
        let mixer = SoundstageMixer(clips: clips, placements: placements, duration: duration, settings: settings)
        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sr,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: bitRate,
        ]
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(sr), channels: 2) else {
            throw FinalCutError.encoder("unsupported format")
        }
        var acc = ProductionQA.Accumulator()
        do {
            let file = try AVAudioFile(forWriting: url, settings: fileSettings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let block = sr * 5
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block)) else {
                throw FinalCutError.encoder("buffer")
            }
            var lastReport = 0
            while !mixer.isFinished {
                try Task.checkCancellation()
                let b = mixer.renderNext(frames: block)
                guard b.count > 0 else { break }
                acc.add(b)
                buffer.frameLength = AVAudioFrameCount(b.count)
                if let ch = buffer.floatChannelData {
                    b.left.withUnsafeBufferPointer { ch[0].update(from: $0.baseAddress!, count: b.count) }
                    b.right.withUnsafeBufferPointer { ch[1].update(from: $0.baseAddress!, count: b.count) }
                }
                try file.write(from: buffer)
                if acc.frames - lastReport > sr * 30 {
                    lastReport = acc.frames
                    progress.send(Double(acc.frames) / Double(max(mixer.totalFrames, 1)))
                }
            }
        } catch let e as FinalCutError {
            throw e
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: url)
            throw CancellationError()
        } catch {
            throw FinalCutError.encoder(error.localizedDescription)
        }
        return acc
    }

    // MARK: Segment preview

    func previewSegment(_ id: UUID, segment: UUID) {
        guard let d = store.doc(id), let s = d.segments.first(where: { $0.id == segment }), let f = s.audioFile,
              let decoded = try? store.readSegment(f, production: id) else { return }
        PreviewPlayer.shared.play(RenderedAudio(samples: decoded.mono, sampleRate: decoded.sampleRate))
    }
}
