import SwiftUI
import Observation
import ZMFCore

@MainActor
@Observable
final class MusicStudioModel {
    var preset: MusicPreset = .roadTrip
    var title = "Open Road"
    var seconds: Double = 90
    var tempoOverride: Double = 0          // 0 = preset default
    var keyOverride = -1                   // -1 = random
    var reverb: Double = 0.25
    var brightness: Double = 0.6
    private(set) var composition: Composition?
    private(set) var wavURL: URL?
    private(set) var midiURL: URL?
    private(set) var isRendering = false
    private(set) var lyrics = ""
    private(set) var error: String?

    let audio: AudioCoordinator
    let llm: LocalLanguageModel

    init(audio: AudioCoordinator, llm: LocalLanguageModel) {
        self.audio = audio
        self.llm = llm
    }

    func compose() {
        composition = ProceduralComposer.compose(CompositionRequest(
            preset: preset, tempo: tempoOverride > 0 ? Int(tempoOverride) : nil,
            keyRoot: keyOverride >= 0 ? keyOverride : nil, targetSeconds: seconds, title: title))
        wavURL = nil
        midiURL = nil
    }

    func toggleMute(_ track: String) {
        guard var c = composition, let i = c.tracks.firstIndex(where: { $0.name == track }) else { return }
        c.tracks[i].muted.toggle()
        composition = c
        wavURL = nil
    }

    func setVolume(_ v: Float, track: String) {
        guard var c = composition, let i = c.tracks.firstIndex(where: { $0.name == track }) else { return }
        c.tracks[i].volume = v
        composition = c
        wavURL = nil
    }

    func renderAndPlay() async {
        if composition == nil { compose() }
        guard let c = composition else { return }
        isRendering = true
        defer { isRendering = false }
        let mix = MusicRenderer.Mix(masterGain: 0.85, reverb: Float(reverb), brightness: Float(brightness))
        let pcm = await Task.detached(priority: .userInitiated) { MusicRenderer.render(c, sampleRate: 44_100, mix: mix) }.value
        let base = c.title.replacingOccurrences(of: "/", with: "-")
        let wav = AppFiles.music.appendingPathComponent("\(base).wav")
        let mid = AppFiles.music.appendingPathComponent("\(base).mid")
        do {
            try WAV.encode(samples: pcm, sampleRate: 44_100, channels: 2).write(to: wav, options: .atomic)
            try MIDIWriter.write(c).write(to: mid, options: .atomic)
            wavURL = wav
            midiURL = mid
            audio.play([PlaybackItem(title: c.title, subtitle: "\(c.preset.displayName) · \(c.keyName) · \(c.tempo) BPM",
                                     url: wav, artworkSymbol: "music.note", isAIGenerated: false)])
        } catch {
            self.error = error.localizedDescription
        }
    }

    func writeLyrics() async {
        guard let c = composition else { return }
        do {
            lyrics = try await llm.generate(
                instructions: "You write original song lyrics. Never reuse existing copyrighted lyrics.",
                prompt: "Write short original \(c.preset.displayName.lowercased()) lyrics titled \"\(c.title)\" with labeled sections matching: \(Set(c.sections).sorted().joined(separator: ", ")).")
        } catch {
            self.error = error.localizedDescription
        }
    }

    var library: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: AppFiles.music, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
    }
}

struct MusicStudioView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var m = app.music
        Form {
            Section("Song") {
                TextField("Title", text: $m.title)
                Picker("Style", selection: $m.preset) { ForEach(MusicPreset.allCases) { Text($0.displayName).tag($0) } }
                Stepper("Length: \(Int(m.seconds)) s", value: $m.seconds, in: 20...300, step: 10)
                Stepper(m.tempoOverride == 0 ? "Tempo: style default" : "Tempo: \(Int(m.tempoOverride)) BPM", value: $m.tempoOverride, in: 0...180, step: 2)
                Picker("Key", selection: $m.keyOverride) {
                    Text("Surprise me").tag(-1)
                    ForEach(0..<12, id: \.self) { Text(Composition.noteNames[$0]).tag($0) }
                }
                Button("Compose") { m.compose() }
            }
            if let c = m.composition {
                Section {
                    Text("\(c.keyName) · \(c.tempo) BPM · \(c.bars) bars · \(Int(c.durationSeconds)) s").font(.subheadline)
                    Text(c.sections.enumerated().filter { $0.offset == 0 || c.sections[$0.offset - 1] != $0.element }.map { $0.element }.joined(separator: " → "))
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(c.tracks) { t in
                        HStack {
                            Button { m.toggleMute(t.name) } label: {
                                Image(systemName: t.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            }
                            .buttonStyle(.borderless)
                            Text(t.name).frame(width: 64, alignment: .leading)
                            Slider(value: Binding(get: { Double(t.volume) }, set: { m.setVolume(Float($0), track: t.name) }), in: 0...1)
                            Text("\(t.notes.count)").font(.caption2).foregroundStyle(.secondary).frame(width: 36)
                        }
                    }
                } header: { Text("Multitrack mixer") }
                Section("Master") {
                    HStack { Text("Reverb"); Slider(value: $m.reverb, in: 0...0.8) }
                    HStack { Text("Brightness"); Slider(value: $m.brightness, in: 0.1...1) }
                    Button {
                        Task { await m.renderAndPlay() }
                    } label: {
                        if m.isRendering { ProgressView() } else { Label("Render & play", systemImage: "play.fill") }
                    }
                    if let wav = m.wavURL { ShareLink("Export WAV", item: wav) }
                    if let wav = m.wavURL, let c = m.composition {
                        Button("Save to ZMF Music library") { app.library.addStudioTrack(wav: wav, midi: m.midiURL, composition: c) }
                    }
                    if let mid = m.midiURL { ShareLink("Export MIDI", item: mid) }
                }
                Section {
                    if app.llm.availability.isAvailable {
                        Button("Write original lyrics (local AI)") { Task { await m.writeLyrics() } }
                    } else {
                        Text("Lyrics need the on-device model: \(app.llm.availability.message)").font(.caption)
                    }
                    if !m.lyrics.isEmpty { Text(m.lyrics).font(.callout).textSelection(.enabled) }
                    if !m.lyrics.isEmpty {
                        Text("Lyrics are text only. No singing model is installed, so the instrumental is not sung — this is not a finished song.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } header: { Text("Lyrics") } footer: {
                    Text("Instrumentals come from ZMF's procedural engine (music theory + software synth). Singing synthesis isn't included in v0.1.")
                }
            }
            if let e = m.error { Section { Text(e).foregroundStyle(ZMFTheme.warning) } }
            Section("Library") {
                ForEach(m.library, id: \.self) { url in
                    HStack {
                        Text(url.deletingPathExtension().lastPathComponent)
                        Spacer()
                        Button { app.audio.play([PlaybackItem(title: url.deletingPathExtension().lastPathComponent, subtitle: "ZMF Music Studio", url: url, artworkSymbol: "music.note", isAIGenerated: false)]) } label: {
                            Image(systemName: "play.circle")
                        }
                        .buttonStyle(.borderless)
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.buttonStyle(.borderless)
                    }
                }
            }
        }
        .navigationTitle("Music Studio")
        .zmfScreen()
    }
}
