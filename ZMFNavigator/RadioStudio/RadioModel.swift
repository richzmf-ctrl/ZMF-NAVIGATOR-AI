import Foundation
import Observation
import ZMFCore

/// Personal AI radio. Upcoming segments are written by the on-device model, voiced,
/// saved to disk and queued; music blocks come from the procedural music engine.
/// Generation runs while the app is active; completed segments survive suspension.
@MainActor
@Observable
final class RadioModel {
    private(set) var stations: [RadioStation] = []
    var favoriteStationID: UUID?
    private(set) var onAir: RadioStation?
    private(set) var schedule: [ProgramBlock] = []
    private(set) var playedBlocks = 0
    private(set) var status = ""
    private(set) var isGenerating = false
    private(set) var error: String?
    /// Voice id per host name (defaults to the system voice).
    var hostVoices: [String: String] = [:]

    @ObservationIgnored private var producer: Task<Void, Never>?
    let llm: LocalLanguageModel
    let renderer: SpeechRenderer
    let audio: AudioCoordinator
    let resources: AIResourceManager
    let settings: AppSettings

    init(llm: LocalLanguageModel, renderer: SpeechRenderer, audio: AudioCoordinator, resources: AIResourceManager, settings: AppSettings) {
        self.llm = llm
        self.renderer = renderer
        self.audio = audio
        self.resources = resources
        self.settings = settings
        reload()
    }

    func reload() {
        stations = JSONStore.load([RadioStation].self, from: "stations.json") ?? RadioStation.defaults()
        hostVoices = JSONStore.load([String: String].self, from: "hostVoices.json") ?? [:]
        if let s = UserDefaults.standard.string(forKey: "favoriteStation") { favoriteStationID = UUID(uuidString: s) }
    }

    private func persist() {
        JSONStore.save(stations, to: "stations.json")
        JSONStore.save(hostVoices, to: "hostVoices.json")
    }

    func setFavorite(_ s: RadioStation) {
        favoriteStationID = s.id
        UserDefaults.standard.set(s.id.uuidString, forKey: "favoriteStation")
    }

    func update(_ s: RadioStation) {
        if let i = stations.firstIndex(where: { $0.id == s.id }) { stations[i] = s } else { stations.append(s) }
        persist()
    }

    func addStation() -> RadioStation {
        let n = stations.count + 1
        let s = RadioStation(callsign: String(format: "ZMF %02d", n), name: "New Station", tagline: "Your station, your rules.",
                             symbol: "antenna.radiowaves.left.and.right", musicPreset: .pop,
                             hosts: [SpeakerPersona(name: "Host", personality: "friendly")], mix: [.talk: 2, .music: 2, .trivia: 1])
        update(s)
        return s
    }

    func delete(_ s: RadioStation) {
        stations.removeAll { $0.id == s.id }
        persist()
    }

    func setVoice(_ voiceID: String, forHost name: String) {
        hostVoices[name] = voiceID
        persist()
    }

    func play(stationNamed query: String) {
        let q = query.lowercased()
        var match: RadioStation?
        if q == "favorite" {
            match = stations.first(where: { $0.id == favoriteStationID }) ?? stations.first
        } else {
            match = stations.first(where: { $0.name.lowercased().contains(q) || $0.callsign.lowercased().contains(q) })
        }
        if let match { tuneIn(match) }
    }

    // MARK: Broadcasting

    /// Starts a station: plans a program (journey-length if navigating) and begins producing.
    func tuneIn(_ station: RadioStation, journeySeconds: Double? = nil) {
        producer?.cancel()
        audio.stop()
        onAir = station
        playedBlocks = 0
        error = nil
        schedule = JourneyScheduler.plan(durationSeconds: journeySeconds ?? 3600, station: station, seed: UInt64.random(in: 1...UInt64.max))
        producer = Task { await produce() }
    }

    func stopBroadcast() {
        producer?.cancel()
        producer = nil
        onAir = nil
        isGenerating = false
        status = ""
        audio.stop()
    }

    /// Re-plans the remaining program when the journey's ETA changes.
    func adjustForJourney(remainingSeconds: Double) {
        guard let s = onAir else { return }
        schedule = JourneyScheduler.adjust(schedule, playedCount: playedBlocks, newRemainingSeconds: remainingSeconds, station: s)
    }

    private func produce() async {
        guard let station = onAir else { return }
        isGenerating = true
        defer { isGenerating = false }
        var index = playedBlocks
        while index < schedule.count, !Task.isCancelled {
            // Keep about two segments buffered ahead of playback.
            while audio.queue.count >= 2, !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
            let block = schedule[index]
            status = "Producing \(block.kind.displayName)…"
            do {
                if let item = try await produceBlock(block, station: station, index: index) {
                    audio.enqueue(item)
                }
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
                if block.kind.needsLanguageModel && !llm.availability.isAvailable {
                    // Keep the station going with music when no local model is available.
                    if let item = try? await musicBlock(station: station, seconds: block.targetSeconds, index: index) { audio.enqueue(item) }
                }
            }
            index += 1
            playedBlocks = index
        }
        status = Task.isCancelled ? "" : "Program complete."
    }

    private func produceBlock(_ block: ProgramBlock, station: RadioStation, index: Int) async throws -> PlaybackItem? {
        switch block.kind {
        case .music:
            return try await musicBlock(station: station, seconds: block.targetSeconds, index: index)
        case .audiobook:
            return nil // the Audiobook Studio queues its own chapters
        default:
            let script = try await writeScript(block.kind, station: station, context: journeyContext())
            return try await voice(script, title: block.kind.displayName, station: station, index: index)
        }
    }

    private func journeyContext() -> String {
        // Only factual journey data from the navigation engine is passed in.
        ""
    }

    func writeScript(_ kind: ProgramBlockKind, station: RadioStation, context: String) async throws -> [ScriptLine] {
        let prompt = PromptBuilder.radioSegmentPrompt(station: station, kind: kind, hosts: station.hosts, context: context)
        let raw = try await resources.run(.languageModel, size: .standard, label: "Writing script") {
            try await llm.generate(instructions: PromptBuilder.podcastSystemPrompt(), prompt: prompt)
        }
        var guardrail = RepetitionGuard()
        let lines = guardrail.filter(ScriptParser.parse(raw, speakers: station.hosts.map(\.name)))
        guard !lines.isEmpty else { throw NSError(domain: "ZMF.Radio", code: 1, userInfo: [NSLocalizedDescriptionKey: "The local model returned no usable lines."]) }
        return lines
    }

    private func voice(_ lines: [ScriptLine], title: String, station: RadioStation, index: Int) async throws -> PlaybackItem {
        let folder = AppFiles.radio.appendingPathComponent(station.id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let out = folder.appendingPathComponent("block-\(index)-\(UUID().uuidString.prefix(6)).wav")
        let renderLines = lines.map { ProductionRenderer.Line(speaker: $0.speaker, text: $0.text, voiceID: hostVoices[$0.speaker] ?? VoiceSelection.systemDefaultID) }
        try await ProductionRenderer(renderer: renderer, resources: resources, settings: settings)
            .render(renderLines, usage: .radio, jobFolder: folder.appendingPathComponent("job-\(index)"), output: out) { done, total in
                self.status = "Voicing \(title): \(done)/\(total)"
            }
        return PlaybackItem(title: "\(station.callsign) · \(title)", subtitle: station.name, url: out, artworkSymbol: station.symbol)
    }

    private func musicBlock(station: RadioStation, seconds: Double, index: Int) async throws -> PlaybackItem {
        let c = ProceduralComposer.compose(CompositionRequest(preset: station.musicPreset, targetSeconds: min(seconds, 180),
                                                              title: "\(station.name) Original"))
        let pcm = await Task.detached(priority: .utility) { MusicRenderer.render(c, sampleRate: 44_100) }.value
        let url = AppFiles.radio.appendingPathComponent("music-\(index)-\(UUID().uuidString.prefix(6)).wav")
        try WAV.encode(samples: pcm, sampleRate: 44_100, channels: 2).write(to: url)
        return PlaybackItem(title: "\(c.title) — \(c.keyName), \(c.tempo) BPM", subtitle: station.name, url: url, artworkSymbol: "music.note")
    }

    /// Interactive call-in: the listener's question is answered by the hosts.
    func callIn(_ question: String) async {
        guard let station = onAir else { return }
        do {
            let lines = try await writeScript(.talk, station: station,
                                              context: "A listener called in and said: \"\(question)\". The hosts respond directly to the listener, then continue the show.")
            let item = try await voice(lines, title: "Listener call-in", station: station, index: 9_000 + Int.random(in: 0...999))
            audio.play([item] + audio.queue)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
