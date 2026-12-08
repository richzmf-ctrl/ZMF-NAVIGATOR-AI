import SwiftUI
import ZMFCore

/// ZMF After Dark: the ASMR studio home.
struct AfterDarkView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                NavigationLink { ASMRCreatorView(show: nil) } label: {
                    Label("Create a custom ASMR production", systemImage: "plus.circle.fill")
                }
                NavigationLink { TriggerLibraryView() } label: {
                    Label("Trigger library (\(TriggerKind.allCases.filter { $0.source == .procedural }.count) procedural sounds)", systemImage: "hand.tap")
                }
                NavigationLink { ProductionListView(division: .asmr, title: "My ASMR") } label: {
                    Label("My ASMR productions (\(app.productions.productions.filter { $0.division == .asmr }.count))", systemImage: "moon.zzz")
                }
                NavigationLink { SleepModeView(item: nil) } label: { Label("Sleep Mode", systemImage: "bed.double.fill") }
            }
            Section {
                Text("Voices are generated on this iPhone with your authorized voices. Triggers and ambience are synthesized procedurally on device. Whispering is only real whispering when it comes from your own whisper recordings or a model that supports it — otherwise it is labeled as soft-spoken synthesis.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(ASMRCategory.allCases, id: \.self) { cat in
                Section(cat.rawValue) {
                    ForEach(ASMRSlate.shows.filter { $0.category == cat }) { show in
                        NavigationLink { ASMRCreatorView(show: show) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: show.symbol).font(.title3).frame(width: 38, height: 38)
                                    .background(Color.purple.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("\(show.code) · \(show.title)").font(.subheadline.weight(.semibold))
                                        if show.isSimulation { StatusPill(text: "Simulation", color: ZMFTheme.warning) }
                                    }
                                    Text(show.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    Text("\(show.format.displayName) · \(show.runtime.displayName)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("ZMF After Dark")
        .zmfScreen()
    }
}

/// Configure and plan an ASMR production, then open its Final Cut dashboard.
struct ASMRCreatorView: View {
    @Environment(AppModel.self) private var app
    let show: ASMRShowDefinition?
    @State private var config: ASMRConfig
    @State private var performers: [CastMember] = []
    @State private var createdID: UUID?
    @State private var preview: (ProductionDocument, ASMRPlanSummary)?

    init(show: ASMRShowDefinition?) {
        self.show = show
        let c = show?.makeConfig() ?? ASMRConfig(title: "My ASMR Session", format: .solo, environment: .cozyStudio,
                                                 triggers: [TriggerSetting(kind: .woodenTapping), TriggerSetting(kind: .microphoneBrushing)])
        _config = State(initialValue: c)
    }

    private var voices: [VoiceSelection] { app.renderer.availableVoices(for: .asmr) }

    var body: some View {
        Form {
            if config.isSimulation {
                Section { NoticeBanner(symbol: "theatermasks", text: "This show uses original fictional personalities and is labeled as a simulation. No real person's voice, statements or endorsement are used.") }
            }
            Section("Production") {
                TextField("Title", text: $config.title)
                TextField("Topic", text: $config.topic, axis: .vertical)
                TextField("Scenario (optional)", text: $config.scenario, axis: .vertical)
                Picker("Format", selection: $config.format) { ForEach(ASMRFormat.allCases) { Text($0.displayName).tag($0) } }
                Picker("Environment", selection: $config.environment) { ForEach(ASMREnvironment.allCases) { Text($0.displayName).tag($0) } }
                Stepper("Episode \(config.episode)", value: $config.episode, in: 1...999)
            }
            Section("Performance") {
                Picker("Delivery", selection: $config.delivery) { ForEach(ASMRDelivery.allCases) { Text($0.displayName).tag($0) } }
                VStack(alignment: .leading) {
                    Text("Speaking speed").font(.caption)
                    Slider(value: $config.speakingRate, in: 0.2...0.6)
                }
                VStack(alignment: .leading) {
                    Text(String(format: "Talking vs. triggers: %.0f%% spoken", config.conversationFrequency * 100)).font(.caption)
                    Slider(value: $config.conversationFrequency, in: 0...1)
                }
                VStack(alignment: .leading) {
                    Text("Trigger frequency").font(.caption)
                    Slider(value: $config.triggerFrequency, in: 0...1)
                }
                deliveryNote
            }
            Section("Performers (\(performers.count))") {
                ForEach($performers, id: \.id) { $p in
                    VStack(alignment: .leading) {
                        TextField("Name", text: $p.name).font(.subheadline.weight(.semibold))
                        Picker("Voice", selection: $p.voiceID) { ForEach(voices) { Text($0.name).tag($0.id) } }
                        TextField("Character (optional)", text: Binding(get: { p.character ?? "" }, set: { p.character = $0.isEmpty ? nil : $0 }))
                        VStack(alignment: .leading) {
                            Text(p.pan < -0.2 ? "Position: left" : p.pan > 0.2 ? "Position: right" : "Position: center").font(.caption)
                            Slider(value: $p.pan, in: -1...1)
                        }
                    }
                }
                .onDelete { performers.remove(atOffsets: $0) }
                if performers.count < 9 {
                    Button("Add performer") { addPerformer() }
                }
                if voices.count <= 1 {
                    Text("Only the system voice is available for ASMR. Authorize a cloned voice for “ASMR & After Dark” in Voice Studio to use your own voice.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Performers are generated one at a time, each on its own track.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Triggers") {
                ForEach($config.triggers) { $t in
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(t.kind.displayName, isOn: $t.enabled)
                        if t.enabled {
                            HStack { Text("Intensity").font(.caption); Slider(value: $t.intensity, in: 0...1) }
                            HStack { Text("Variation").font(.caption); Slider(value: $t.variation, in: 0...1) }
                            HStack { Text("Level").font(.caption); Slider(value: $t.gainDB, in: -18...6) }
                        }
                    }
                }
                .onDelete { config.triggers.remove(atOffsets: $0) }
                Menu("Add trigger") {
                    ForEach(TriggerKind.allCases.filter { k in k.source == .procedural && !config.triggers.contains { $0.kind == k } }) { k in
                        Button(k.displayName) { config.triggers.append(TriggerSetting(kind: k)) }
                    }
                }
            }
            Section("Soundstage") {
                Picker("Ambience", selection: $config.ambience) {
                    Text("None").tag(TriggerKind?.none)
                    ForEach(TriggerKind.allCases.filter(\.isAmbience)) { Text($0.displayName).tag(Optional($0)) }
                }
                HStack { Text("Ambience level").font(.caption); Slider(value: $config.ambienceGainDB, in: -30...(-6)) }
                Picker("Microphone", selection: $config.mic) { ForEach(MicPreset.allCases) { Text($0.displayName).tag($0) } }
                Picker("Spatial", selection: $config.spatial) { ForEach(SpatialMode.allCases) { Text($0.displayName).tag($0) } }
                Text(config.spatial.disclosure).font(.caption2).foregroundStyle(.secondary)
                Toggle("Alternate ears", isOn: $config.alternateEars)
            }
            Section("Runtime") {
                Picker("Length", selection: $config.runtime) { ForEach(DurationPreset.allCases) { Text($0.displayName).tag($0) } }
                Picker("Ending", selection: $config.ending) { ForEach(EndingBehavior.allCases) { Text($0.displayName).tag($0) } }
                Stepper("New speech up to \(Int(config.maxVoiceMinutes)) min", value: $config.maxVoiceMinutes, in: 2...60, step: 2)
                Text("Long sessions keep generated speech within this limit and fill the rest with the arranged triggers and ambience, so an 8-hour session does not need 8 hours of voice generation.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let s = preview?.1 {
                Section("Plan") {
                    LabeledContent("Total length", value: ProductionDetailView.time(s.targetSeconds))
                    LabeledContent("Show voice (new speech)", value: ProductionDetailView.time(s.plannedVoiceSeconds))
                    LabeledContent("Trigger performance", value: ProductionDetailView.time(s.plannedTriggerSeconds))
                    LabeledContent("Extended ambience", value: ProductionDetailView.time(s.extendedAmbienceSeconds))
                    LabeledContent("Voice segments", value: "\(s.dialogueSegments)")
                }
            }
            Section {
                Button("Preview plan") { preview = plan() }
                Button("Create production") { create() }
                    .buttonStyle(PrimaryButtonStyle(color: .purple))
                    .disabled(config.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle(show.map { "\($0.code) · \($0.title)" } ?? "Custom ASMR")
        .navigationBarTitleDisplayMode(.inline)
        .zmfScreen()
        .onAppear { if performers.isEmpty { seedPerformers() } }
        .navigationDestination(item: $createdID) { ProductionDetailView(id: $0) }
    }

    @ViewBuilder private var deliveryNote: some View {
        let style = config.delivery.style
        let caps = performers.compactMap { m -> String? in
            let sel = app.renderer.selection(for: m.voiceID)
            guard let pid = sel.profileID, let p = app.voices.profile(pid) else { return "\(m.name): system voice — soft-spoken synthesis" }
            return "\(m.name): " + p.plan(style).label
        }
        VStack(alignment: .leading, spacing: 2) {
            Text("What you will hear (\(style.displayName))").font(.caption.weight(.semibold))
            ForEach(caps, id: \.self) { Text($0).font(.caption2).foregroundStyle(.secondary) }
        }
    }

    private func seedPerformers() {
        let count = max(1, min(show?.performers ?? 1, 9))
        for _ in 0..<count { addPerformer() }
    }

    private func addPerformer() {
        let n = performers.count
        let preferred = voices.first { $0.profileID != nil } ?? voices.first
        let names = ["Zachary", "Nova", "Ellis", "Juniper", "Rowan", "Sage", "Wren", "Atlas", "Luna"]
        let pans: [Float] = [-0.6, 0.6, 0, -0.9, 0.9, -0.3, 0.3, -0.75, 0.75]
        performers.append(CastMember(name: names[n % names.count], role: n == 0 ? .host : .performer,
                                     voiceID: preferred?.id ?? VoiceSelection.systemDefaultID, style: config.delivery.style,
                                     personality: "calm and kind", pan: pans[n % pans.count], isSimulation: config.isSimulation))
    }

    private func plan() -> (ProductionDocument, ASMRPlanSummary) {
        var cast = performers
        for i in cast.indices { cast[i].style = config.delivery.style }
        return ASMRPlanner.plan(config, cast: cast, seed: Int.random(in: 0...1000))
    }

    private func create() {
        var (doc, _) = preview ?? plan()
        doc.artworkSymbol = show?.symbol ?? "moon.zzz"
        app.productions.save(doc)
        createdID = doc.id
    }
}

/// Every trigger with a live on-device preview.
struct TriggerLibraryView: View {
    @State private var intensity: Float = 0.5

    var body: some View {
        List {
            Section {
                HStack { Text("Preview intensity").font(.caption); Slider(value: $intensity, in: 0...1) }
                Text("All procedural triggers are synthesized on this iPhone. No recorded sound packs are bundled; categories marked “voice” are performed by a voice.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Section("Ambience beds") {
                ForEach(TriggerKind.allCases.filter(\.isAmbience)) { row($0) }
            }
            Section("Triggers") {
                ForEach(TriggerKind.allCases.filter { !$0.isAmbience }) { row($0) }
            }
        }
        .navigationTitle("Trigger Library")
        .zmfScreen()
        .onDisappear { PreviewPlayer.shared.stop() }
    }

    private func row(_ k: TriggerKind) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(k.displayName).font(.subheadline)
                Text(k.generatorNote).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if k.source == .procedural {
                Button { play(k) } label: { Image(systemName: "play.circle.fill").font(.title2) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Preview \(k.displayName)")
            } else {
                StatusPill(text: "Voice", color: .purple)
            }
        }
    }

    private func play(_ k: TriggerKind) {
        let p = TriggerParams(intensity: intensity, variation: 0.5, seed: UInt64.random(in: 1...10_000))
        let sr = 44_100
        Task {
            let samples = await Task.detached(priority: .userInitiated) { TriggerSynth.render(k, seconds: 6, sampleRate: sr, params: p) }.value
            PreviewPlayer.shared.play(RenderedAudio(samples: samples, sampleRate: sr))
        }
    }
}

/// OLED-black bedtime player: dim UI, sleep timer with gradual fade, nothing loud.
struct SleepModeView: View {
    @Environment(AppModel.self) private var app
    let item: PlaybackItem?
    @State private var minutes = 60
    @State private var volume: Double = 0.6
    @State private var dimmed = false
    @State private var keepScreenOn = false
    @State private var fade: Double = 60

    private var asmrItems: [PlaybackItem] {
        app.productions.productions.filter { $0.division == .asmr }.compactMap { app.productions.playbackItem($0) }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if dimmed {
                VStack(spacing: 12) {
                    Text(app.audio.current?.title ?? "").font(.footnote).foregroundStyle(.white.opacity(0.18))
                    if let end = app.audio.sleepTimerEnd {
                        Text(end, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.18))
                    }
                    Text("Tap to wake").font(.caption2).foregroundStyle(.white.opacity(0.12))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { dimmed = false }
            } else {
                controls
            }
        }
        .preferredColorScheme(.dark)
        .toolbar(dimmed ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(dimmed)
        .navigationTitle("Sleep Mode")
        .onAppear {
            if let item, app.audio.current?.url != item.url { app.audio.play([item]) }
            volume = 0.6
            app.audio.setVolume(Float(volume))
        }
        .onChange(of: keepScreenOn) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var controls: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image(systemName: "moon.zzz.fill").font(.system(size: 54)).foregroundStyle(.purple.opacity(0.7))
                Text(app.audio.current?.title ?? "Nothing playing").font(.headline).foregroundStyle(.white.opacity(0.75))
                if app.audio.current == nil {
                    if asmrItems.isEmpty {
                        Text("Export an ASMR production first, then play it here.").font(.footnote).foregroundStyle(.white.opacity(0.5))
                    } else {
                        ForEach(asmrItems, id: \.url) { it in
                            Button(it.title) { app.audio.play([it]) }.foregroundStyle(.purple)
                        }
                    }
                }
                HStack(spacing: 40) {
                    Button { app.audio.togglePlayPause() } label: {
                        Image(systemName: app.audio.isPlaying ? "pause.circle" : "play.circle").font(.system(size: 54))
                    }
                    .accessibilityLabel(app.audio.isPlaying ? "Pause" : "Play")
                }
                .foregroundStyle(.white.opacity(0.7))
                VStack(alignment: .leading) {
                    Text("Volume").font(.caption).foregroundStyle(.white.opacity(0.5))
                    Slider(value: $volume, in: 0...0.8) { _ in app.audio.setVolume(Float(volume)) }
                    Text("Capped below full level so nothing is ever loud.").font(.caption2).foregroundStyle(.white.opacity(0.35))
                }
                VStack(alignment: .leading) {
                    Stepper("Sleep timer: \(minutes) min", value: $minutes, in: 5...480, step: 5).foregroundStyle(.white.opacity(0.7))
                    Stepper("Fade-out: \(Int(fade)) s", value: $fade, in: 10...300, step: 10).foregroundStyle(.white.opacity(0.7))
                    HStack {
                        Button("Start timer") {
                            app.audio.sleepFadeSeconds = fade
                            app.audio.sleepTimerEnd = Date().addingTimeInterval(Double(minutes) * 60)
                        }
                        Spacer()
                        if app.audio.sleepTimerEnd != nil { Button("Cancel timer") { app.audio.sleepTimerEnd = nil } }
                    }
                    .buttonStyle(.bordered).tint(.purple)
                    if let end = app.audio.sleepTimerEnd {
                        Text("Stops at \(end.formatted(date: .omitted, time: .shortened)) with a gradual fade.").font(.caption2).foregroundStyle(.white.opacity(0.4))
                    }
                }
                Toggle("Keep screen on (black display)", isOn: $keepScreenOn).foregroundStyle(.white.opacity(0.7)).tint(.purple)
                Text("Audio keeps playing with the screen locked. Locking the phone saves the most battery.").font(.caption2).foregroundStyle(.white.opacity(0.35))
                Button("Dim the screen") { dimmed = true }.buttonStyle(.bordered).tint(.purple)
            }
            .padding(24)
        }
    }
}
