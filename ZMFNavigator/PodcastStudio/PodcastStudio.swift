import SwiftUI
import Observation
import ZMFCore

struct PodcastEpisode: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var topic: String
    var format: PodcastFormat
    var speakers: [String]
    var createdAt = Date()
    var fileName: String
    var script: [ScriptLine]
    var durationSeconds: Double
}

@MainActor
@Observable
final class PodcastModel {
    var topic = ""
    var format: PodcastFormat = .twoPerson
    var minutes: Double = 10
    var speakers: [SpeakerPersona] = [
        SpeakerPersona(name: "Alex", personality: "upbeat, curious host", role: "host"),
        SpeakerPersona(name: "Jordan", personality: "dry wit, loves details", role: "co-host"),
    ]
    /// Voice id per speaker id.
    var voiceFor: [UUID: String] = [:]

    private(set) var episodes: [PodcastEpisode] = []
    private(set) var status = ""
    private(set) var progress: Double = 0
    private(set) var isWorking = false
    private(set) var error: String?
    private(set) var draftScript: [ScriptLine] = []
    @ObservationIgnored private var job: Task<Void, Never>?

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

    func reload() { episodes = JSONStore.load([PodcastEpisode].self, from: "podcasts.json") ?? [] }
    private func persist() { JSONStore.save(episodes, to: "podcasts.json") }

    func addSpeaker() {
        guard speakers.count < 20 else { return }
        speakers.append(SpeakerPersona(name: "Guest \(speakers.count)", personality: "thoughtful guest", role: "guest"))
    }

    func cancel() {
        job?.cancel()
        job = nil
        isWorking = false
        status = "Cancelled."
    }

    func generate() {
        guard !topic.trimmingCharacters(in: .whitespaces).isEmpty else { error = "Enter a topic."; return }
        guard (1...20).contains(speakers.count) else { error = "Use 1–20 speakers."; return }
        error = nil
        job = Task { await run() }
    }

    private func run() async {
        isWorking = true
        progress = 0
        draftScript = []
        defer { isWorking = false }
        do {
            let plan = EpisodePlanner.plan(minutes: minutes)
            status = "Outlining…"
            let outlineRaw = try await resources.run(.languageModel, size: .standard, label: "Writing script") {
                try await llm.generate(instructions: "You plan podcast episodes. Output only the requested list.",
                                       prompt: PromptBuilder.outlinePrompt(topic: topic, format: format, sections: plan.sections), temperature: 0.7)
            }
            var outline = outlineRaw.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "0123456789.-*) "))) }
                .filter { !$0.isEmpty }
            if outline.isEmpty { outline = ["Introduction", "Discussion", "Wrap-up"] }
            outline = Array(outline.prefix(plan.sections))

            var guardrail = RepetitionGuard()
            var script: [ScriptLine] = []
            let names = speakers.map(\.name)
            for (i, _) in outline.enumerated() {
                try Task.checkCancellation()
                status = "Writing section \(i + 1) of \(outline.count)…"
                let prompt = PromptBuilder.sectionPrompt(topic: topic, format: format, speakers: speakers, outline: outline,
                                                         sectionIndex: i, words: plan.wordsPerSection, recent: script)
                let raw = try await resources.run(.languageModel, size: .standard, label: "Writing script") {
                    try await llm.generate(instructions: PromptBuilder.podcastSystemPrompt(), prompt: prompt)
                }
                script += guardrail.filter(ScriptParser.parse(raw, speakers: names))
                draftScript = script
                progress = Double(i + 1) / Double(outline.count) * 0.4
            }
            guard !script.isEmpty else { throw NSError(domain: "ZMF.Podcast", code: 1, userInfo: [NSLocalizedDescriptionKey: "The local model produced no usable dialogue."]) }

            status = "Voicing \(script.count) lines…"
            let id = UUID()
            let safeTitle = String(topic.components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined().prefix(40))
            let fileName = "\(safeTitle) (AI-generated) \(id.uuidString.prefix(6)).wav"
            let out = AppFiles.productions.appendingPathComponent(fileName)
            let byName = Dictionary(speakers.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
            let lines = script.map { l in
                ProductionRenderer.Line(speaker: l.speaker, text: l.text,
                                        voiceID: byName[l.speaker].flatMap { voiceFor[$0] } ?? VoiceSelection.systemDefaultID,
                                        pauseAfter: 0.3)
            }
            try await ProductionRenderer(renderer: renderer, resources: resources, settings: settings)
                .render(lines, usage: .podcast, jobFolder: AppFiles.productions.appendingPathComponent("job-\(id.uuidString)"), output: out) { d, t in
                    self.progress = 0.4 + 0.6 * Double(d) / Double(t)
                    self.status = "Voicing line \(d) of \(t)…"
                }
            let words = script.reduce(0) { $0 + $1.wordCount }
            let ep = PodcastEpisode(id: id, title: topic, topic: topic, format: format, speakers: names, fileName: fileName,
                                    script: script, durationSeconds: EpisodePlanner.estimatedSeconds(words: words))
            episodes.insert(ep, at: 0)
            persist()
            status = "Done — \(script.count) lines."
            progress = 1
        } catch is CancellationError {
            status = "Cancelled."
        } catch {
            self.error = error.localizedDescription
            status = ""
        }
    }

    func play(_ ep: PodcastEpisode) {
        audio.play([PlaybackItem(title: ep.title, subtitle: "\(ep.format.displayName) · \(ep.speakers.joined(separator: ", "))",
                                 url: AppFiles.productions.appendingPathComponent(ep.fileName), artworkSymbol: "mic.fill")])
    }

    func delete(_ ep: PodcastEpisode) {
        try? FileManager.default.removeItem(at: AppFiles.productions.appendingPathComponent(ep.fileName))
        episodes.removeAll { $0.id == ep.id }
        persist()
    }

    func fileURL(_ ep: PodcastEpisode) -> URL { AppFiles.productions.appendingPathComponent(ep.fileName) }
}

struct PodcastStudioView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var m = app.podcasts
        Form {
            Section("Episode") {
                TextField("Topic (e.g. Marvel movies)", text: $m.topic)
                Picker("Format", selection: $m.format) { ForEach(PodcastFormat.allCases) { Text($0.displayName).tag($0) } }
                Picker("Length", selection: $m.minutes) {
                    ForEach([5.0, 10, 15, 25, 45, 60, 90], id: \.self) { Text("\(Int($0)) min").tag($0) }
                }
                Stepper("Custom: \(Int(m.minutes)) min", value: $m.minutes, in: 1...180, step: 1)
            }
            Section {
                ForEach($m.speakers) { $s in
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Name", text: $s.name).font(.headline)
                        TextField("Personality", text: $s.personality)
                        TextField("Role", text: $s.role)
                        TextField("Speaking style", text: $s.speakingStyle)
                        Stepper("Humor \(s.humor)/10", value: $s.humor, in: 0...10)
                        Stepper("~\(s.turnLength) words per turn", value: $s.turnLength, in: 10...150, step: 5)
                        Picker("Voice", selection: Binding(get: { m.voiceFor[s.id] ?? VoiceSelection.systemDefaultID },
                                                           set: { m.voiceFor[s.id] = $0 })) {
                            ForEach(app.renderer.availableVoices(for: .podcast)) { v in Text(v.name).tag(v.id) }
                        }
                    }
                }
                .onDelete { m.speakers.remove(atOffsets: $0) }
                if m.speakers.count < 20 { Button("Add speaker (\(m.speakers.count)/20)") { m.addSpeaker() } }
            } header: { Text("Speakers") } footer: {
                Text("Cloned voices appear only if their owner authorized podcast use. Generated conversations are fiction; cloned speakers did not actually take part.")
            }
            Section {
                if !app.llm.availability.isAvailable {
                    NoticeBanner(symbol: "cpu", text: app.llm.availability.message)
                }
                if m.isWorking {
                    ProgressView(value: m.progress) { Text(m.status).font(.caption) }
                    Button("Cancel", role: .destructive) { m.cancel() }
                } else {
                    Button("Generate podcast") { m.generate() }.disabled(!app.llm.availability.isAvailable)
                    if !m.status.isEmpty { Text(m.status).font(.caption) }
                }
                if let e = m.error { Text(e).foregroundStyle(ZMFTheme.warning).font(.caption) }
            }
            if !m.draftScript.isEmpty && m.isWorking {
                Section("Script so far") {
                    ForEach(Array(m.draftScript.suffix(8).enumerated()), id: \.offset) { _, l in
                        Text("**\(l.speaker):** \(l.text)").font(.caption)
                    }
                }
            }
            Section("Episodes") {
                if m.episodes.isEmpty { Text("No episodes yet.").foregroundStyle(.secondary) }
                ForEach(m.episodes) { ep in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(ep.title).font(.headline)
                            Text("\(ep.format.displayName) · \(ep.speakers.count) speakers · ~\(Int(ep.durationSeconds / 60)) min").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { m.play(ep) } label: { Image(systemName: "play.circle.fill").font(.title2) }.buttonStyle(.borderless)
                        ShareLink(item: m.fileURL(ep)) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.borderless)
                    }
                    .swipeActions { Button("Delete", role: .destructive) { m.delete(ep) } }
                }
            }
        }
        .navigationTitle("Podcast Studio")
        .zmfScreen()
    }
}
