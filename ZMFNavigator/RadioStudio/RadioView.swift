import SwiftUI
import ZMFCore

struct RadioView: View {
    @Environment(AppModel.self) private var app
    @State private var editing: RadioStation?
    @State private var question = ""

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 12)]

    var body: some View {
        let radio = app.radio
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !app.llm.availability.isAvailable {
                        NoticeBanner(symbol: "cpu", text: "Talk segments need the on-device model: \(app.llm.availability.message) Stations keep playing original procedural music meanwhile.")
                    }
                    if let s = radio.onAir { onAirPanel(s) }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(radio.stations) { s in stationCard(s) }
                        Button { editing = radio.addStation() } label: {
                            VStack(spacing: 8) {
                                Image(systemName: "plus.circle.fill").font(.largeTitle)
                                Text("New station").font(.headline)
                            }
                            .frame(maxWidth: .infinity, minHeight: 150)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22))
                            .overlay(RoundedRectangle(cornerRadius: 22).stroke(ZMFTheme.stroke, style: StrokeStyle(lineWidth: 1, dash: [6])))
                        }
                        .foregroundStyle(ZMFTheme.electric)
                    }
                }
                .padding()
            }
            .navigationTitle("ZMF Radio")
            .zmfScreen()
            .sheet(item: $editing) { s in StationEditor(station: s) }
        }
    }

    private func stationCard(_ s: RadioStation) -> some View {
        let live = app.radio.onAir?.id == s.id
        return Button { app.radio.tuneIn(s) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: s.symbol).font(.title).foregroundStyle(ZMFTheme.electric)
                    Spacer()
                    if live { StatusPill(text: "ON AIR", color: ZMFTheme.danger) }
                    if app.radio.favoriteStationID == s.id { Image(systemName: "star.fill").foregroundStyle(ZMFTheme.warning) }
                }
                Text(s.callsign).font(.caption.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
                Text(s.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                Text(s.tagline).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(2).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .padding(14)
            .background(
                LinearGradient(colors: [ZMFTheme.electric.opacity(live ? 0.35 : 0.15), Color.black.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(live ? ZMFTheme.electric : ZMFTheme.stroke))
        }
        .contextMenu {
            Button("Edit") { editing = s }
            Button("Set as favorite") { app.radio.setFavorite(s) }
            Button("Delete", role: .destructive) { app.radio.delete(s) }
        }
    }

    private func onAirPanel(_ s: RadioStation) -> some View {
        let radio = app.radio
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text("ON AIR · \(s.callsign)").font(.caption.weight(.heavy)).foregroundStyle(ZMFTheme.danger)
                    Text(s.name).font(.title2.weight(.bold))
                }
                Spacer()
                WaveformView(isActive: app.audio.isPlaying).frame(width: 90)
            }
            if radio.isGenerating { HStack { ProgressView().tint(ZMFTheme.electric); Text(radio.status).font(.caption) } }
            if let e = radio.error { Text(e).font(.caption).foregroundStyle(ZMFTheme.warning) }
            Text("Up next: " + radio.schedule.dropFirst(radio.playedBlocks).prefix(4).map(\.kind.displayName).joined(separator: " → "))
                .font(.caption).foregroundStyle(.secondary)
            if app.navigation.isGuiding, let p = app.navigation.progress {
                Button("Fit program to my journey (\(Int(p.timeRemaining / 60)) min)") { radio.adjustForJourney(remainingSeconds: p.timeRemaining) }
                    .font(.caption.weight(.semibold))
            }
            if app.isDrivingLockActive {
                Text("Call-in is disabled while driving.").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack {
                    TextField("Call in: ask the hosts anything", text: $question)
                        .padding(10).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    DictationButton(text: $question)
                    Button {
                        let q = question; question = ""
                        Task { await radio.callIn(q) }
                    } label: { Image(systemName: "paperplane.fill") }
                    .disabled(question.isEmpty)
                }
            }
            HStack {
                Button(role: .destructive) { radio.stopBroadcast() } label: { Label("Stop", systemImage: "stop.fill") }
                Spacer()
                Text("All talk is AI-generated fiction").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.white)
        .glassPanel()
    }
}

struct StationEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var station: RadioStation

    var body: some View {
        NavigationStack {
            Form {
                Section("Station") {
                    TextField("Name", text: $station.name)
                    TextField("Call sign", text: $station.callsign)
                    TextField("Description", text: $station.tagline, axis: .vertical)
                    TextField("Artwork symbol (SF Symbol)", text: $station.symbol)
                    Picker("Music style", selection: $station.musicPreset) {
                        ForEach(MusicPreset.allCases) { Text($0.displayName).tag($0) }
                    }
                }
                Section("Hosts") {
                    ForEach($station.hosts) { $host in
                        VStack(alignment: .leading) {
                            TextField("Host name", text: $host.name).font(.headline)
                            TextField("Personality", text: $host.personality)
                            Picker("Voice", selection: Binding(
                                get: { app.radio.hostVoices[host.name] ?? VoiceSelection.systemDefaultID },
                                set: { app.radio.setVoice($0, forHost: host.name) })) {
                                ForEach(app.renderer.availableVoices(for: .radio)) { v in Text(v.name).tag(v.id) }
                            }
                        }
                    }
                    .onDelete { station.hosts.remove(atOffsets: $0) }
                    Button("Add host") { station.hosts.append(SpeakerPersona(name: "Host \(station.hosts.count + 1)")) }
                }
                Section("Program mix") {
                    ForEach(ProgramBlockKind.allCases.filter { $0 != .arrival && $0 != .stationID && $0 != .audiobook }, id: \.self) { k in
                        Stepper("\(k.displayName): \(Int(station.mix[k] ?? 0))", value: Binding(
                            get: { station.mix[k] ?? 0 }, set: { station.mix[k] = $0 }), in: 0...5)
                    }
                }
                Section { Text("Fictional ads always start with “This is a fictional advertisement.” Newsroom reads only facts you provide.").font(.footnote) }
            }
            .navigationTitle(station.name)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Save") { app.radio.update(station); dismiss() } }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// Push-to-talk dictation using on-device speech recognition.
struct DictationButton: View {
    @Environment(AppModel.self) private var app
    @Binding var text: String

    var body: some View {
        let t = app.transcriber
        Button {
            if t.isListening {
                let result = t.stop()
                if !result.isEmpty { text = result }
            } else {
                Task {
                    guard await t.requestAuthorization() else { return }
                    try? t.start()
                }
            }
        } label: {
            Image(systemName: t.isListening ? "mic.fill" : "mic")
                .foregroundStyle(t.isListening ? ZMFTheme.danger : ZMFTheme.electric)
                .symbolEffect(.pulse, isActive: t.isListening)
        }
        .accessibilityLabel(t.isListening ? "Stop dictation (recording)" : "Dictate")
        .onChange(of: t.liveText) { _, v in if t.isListening { text = v } }
    }
}
