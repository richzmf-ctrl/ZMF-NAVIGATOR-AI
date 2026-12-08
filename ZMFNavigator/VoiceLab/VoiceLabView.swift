import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import ZMFCore

struct StudioView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 14) {
                        tile("J.A.R.V.I.S.", "Your on-device travel co-pilot", "sparkles", JarvisView())
                        tile("Voice Lab", "Clone an authorized voice from natural speech", "person.wave.2.fill", VoiceLabView())
                        tile("Podcast Studio", "1–20 speaker AI podcasts", "mic.fill", PodcastStudioView())
                        tile("Music Studio", "Original procedural instrumentals", "pianokeys", MusicStudioView())
                        tile("Audiobook Studio", "Full-cast audiobooks from your books", "book.fill", AudiobookLibraryView())
                    }
                    .padding()
                }
                if app.isDrivingLockActive {
                    VStack(spacing: 12) {
                        Image(systemName: "car.fill").font(.system(size: 48))
                        Text("Studio is paused while driving").font(.title3.bold())
                        Text("Navigation and pre-rendered audio keep running. Use voice commands for essentials.")
                            .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                    .padding(30)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.ultraThinMaterial)
                    .foregroundStyle(.white)
                }
            }
            .navigationTitle("Studio")
            .zmfScreen()
        }
    }

    private func tile<D: View>(_ title: String, _ subtitle: String, _ symbol: String, _ destination: D) -> some View {
        NavigationLink { destination } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.title).frame(width: 54, height: 54)
                    .background(ZMFTheme.electric.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(ZMFTheme.electric)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.white)
                    Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
            }
            .glassPanel()
        }
    }
}

struct VoiceLabView: View {
    @Environment(AppModel.self) private var app
    @State private var showWizard = false
    @State private var showSystemVoice = false
    @State private var personalStatus = AVSpeechSynthesizer.personalVoiceAuthorizationStatus

    var body: some View {
        let lab = app.voiceLab
        List {
            Section {
                Button { lab.reset(); showWizard = true } label: { Label("Create a cloned voice", systemImage: "plus.circle.fill") }
                Button { showSystemVoice = true } label: { Label("Add an iOS or Personal Voice profile", systemImage: "waveform") }
                NavigationLink { VoiceDiagnosticsView() } label: { Label("Voice Diagnostics", systemImage: "stethoscope") }
                HStack {
                    Text("Apple Personal Voice")
                    Spacer()
                    switch personalStatus {
                    case .authorized: StatusPill(text: "Authorized", color: ZMFTheme.success)
                    case .denied: StatusPill(text: "Denied", color: ZMFTheme.danger)
                    case .unsupported: StatusPill(text: "Unsupported", color: .gray)
                    default:
                        Button("Request") {
                            AVSpeechSynthesizer.requestPersonalVoiceAuthorization { status in
                                Task { @MainActor in personalStatus = status }
                            }
                        }
                    }
                }
            } footer: {
                Text("Cloning runs on this iPhone with Kyutai Pocket TTS (Core ML, via FluidAudio). No phrase to read — speak naturally or import audio/video you're authorized to use. Personal Voice is used only through Apple's permission and is never exported.")
            }
            Section("Profiles") {
                if app.voices.profiles.isEmpty { Text("No voice profiles yet.").foregroundStyle(.secondary) }
                ForEach(app.voices.profiles) { p in
                    NavigationLink { VoiceProfileDetail(profileID: p.id) } label: {
                        HStack {
                            Image(systemName: p.avatarSymbol).foregroundStyle(ZMFTheme.electric).frame(width: 30)
                            VStack(alignment: .leading) {
                                Text(p.displayName).font(.headline)
                                Text("\(p.engine.displayName) · \(p.approved ? "approved" : "not approved")\(p.consent.isActive ? "" : " · consent revoked")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Voice Lab")
        .zmfScreen()
        .sheet(isPresented: $showWizard) { CloneWizard() }
        .sheet(isPresented: $showSystemVoice) { SystemVoicePicker() }
    }
}

struct CloneWizard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var recordingURL: URL?
    @State private var recorder = VoiceRecorder()

    var body: some View {
        @Bindable var lab = app.voiceLab
        NavigationStack {
            Form {
                switch lab.step {
                case .consent: consent(lab)
                case .samples: samples(lab)
                case .build: build(lab)
                case .review: review(lab)
                }
                if !lab.status.isEmpty { Section { HStack { if lab.isWorking { ProgressView() }; Text(lab.status).font(.caption) } } }
                if let e = lab.error {
                    Section {
                        Text(e).foregroundStyle(ZMFTheme.warning)
                        NavigationLink("Open Voice Diagnostics") { VoiceDiagnosticsView() }
                    }
                }
            }
            .navigationTitle("Voice Lab")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        if lab.step == .review, lab.draft?.approved == false { lab.discard() }
                        dismiss()
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio, .movie, .mpeg4Movie, .quickTimeMovie, .wav, .mp3, .mpeg4Audio], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                Task { for u in urls { await lab.addAudio(from: u, name: u.lastPathComponent) } }
            }
            .interactiveDismissDisabled(lab.isWorking)
        }
    }

    static func metrics(_ r: ReferenceAudioReport) -> String {
        var text = String(format: "%.1f s total · %.1f s speech", r.durationSeconds, r.speechSeconds)
        text += String(format: " · SNR ≈ %.0f dB · peak %.1f dBFS", Double(r.estimatedSNRdB), Double(r.peakDBFS))
        if let p = r.medianPitchHz { text += String(format: " · pitch ≈ %.0f Hz", Double(p)) }
        return text
    }

    @ViewBuilder private func consent(_ lab: VoiceLabModel) -> some View {
        @Bindable var lab = lab
        Section("1 · Consent") {
            Picker("Whose voice is it?", selection: $lab.ownerIsSelf) {
                Text("My own voice").tag(true)
                Text("Someone who gave me permission").tag(false)
            }
            TextField("Voice owner's full name", text: $lab.ownerName)
            Text(ConsentRecord.statementText(owner: lab.ownerName.isEmpty ? "[name]" : lab.ownerName, isSelf: lab.ownerIsSelf))
                .font(.footnote)
            Toggle("I confirm this statement", isOn: $lab.consentConfirmed)
        }
        Section("Authorized uses") {
            ForEach(VoiceUsage.allCases) { u in
                Toggle(u.displayName, isOn: Binding(get: { lab.usages.contains(u) },
                                                     set: { if $0 { lab.usages.insert(u) } else { lab.usages.remove(u) } }))
            }
        }
        Section {
            Button("Continue") { lab.step = .samples }.disabled(!lab.canContinueFromConsent)
        } footer: {
            Text("Cloning someone without permission, or using a voice to deceive or impersonate, isn't allowed. Consent can be revoked at any time; revoking disables the voice everywhere.")
        }
    }

    @ViewBuilder private func samples(_ lab: VoiceLabModel) -> some View {
        @Bindable var lab = lab
        Section("2 · Recording mode") {
            Picker("Mode", selection: $lab.mode) { ForEach(CloneMode.allCases) { Text($0.displayName).tag($0) } }
            Text(lab.mode.guidance).font(.footnote)
            TextField("Profile name (optional)", text: $lab.displayName)
        }
        Section("Samples") {
            HStack {
                Button {
                    if recorder.isRecording {
                        if let url = recorder.stop() { Task { await lab.addAudio(from: url, name: "Recording \(lab.clips.count + 1)") } }
                    } else {
                        Task { do { recordingURL = try await recorder.start() } catch { } }
                    }
                } label: {
                    Label(recorder.isRecording ? "Stop (\(Int(recorder.elapsed)) s)" : "Record", systemImage: recorder.isRecording ? "stop.circle.fill" : "record.circle")
                        .foregroundStyle(recorder.isRecording ? ZMFTheme.danger : ZMFTheme.electric)
                }
                .buttonStyle(.borderless)
                Spacer()
                if recorder.isRecording {
                    Circle().fill(ZMFTheme.danger).frame(width: 10, height: 10).accessibilityLabel("Recording")
                    ProgressView(value: Double(recorder.level)).frame(width: 80)
                }
                Button("Import audio/video") { importing = true }.buttonStyle(.borderless)
            }
            ForEach($lab.clips) { $clip in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(clip.sourceName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Spacer()
                        StatusPill(text: clip.report.grade, color: clip.report.issues.isEmpty ? ZMFTheme.success : ZMFTheme.warning)
                    }
                    Text(Self.metrics(clip.report)).font(.caption2).foregroundStyle(.secondary)
                    ForEach(clip.report.issues, id: \.self) { i in Text("• " + i.message).font(.caption2).foregroundStyle(ZMFTheme.warning) }
                    HStack {
                        Text("Trim").font(.caption)
                        Slider(value: $clip.trimStart, in: 0...max(0.1, clip.duration))
                        Slider(value: $clip.trimEnd, in: 0...max(0.1, clip.duration))
                    }
                    Text(String(format: "Using %.1f–%.1f s", clip.trimStart, clip.trimEnd)).font(.caption2)
                    if lab.mode == .multiEmotion {
                        Picker("Style", selection: $clip.style) {
                            ForEach(["calm", "energetic", "serious", "expressive"], id: \.self) { Text($0.capitalized).tag($0) }
                        }
                    }
                    Button("Play trimmed") { PreviewPlayer.shared.play(RenderedAudio(samples: clip.trimmed, sampleRate: PocketTTSEngine.sampleRate)) }
                        .font(.caption).buttonStyle(.borderless)
                }
            }
            .onDelete { idx in lab.clips.remove(atOffsets: idx) }
        }
        Section {
            Toggle("Enhance (rumble filter + level)", isOn: $lab.enhance)
            Text(String(format: "%.0f s of speech collected (suggested %.0f–%.0f s for %@).", lab.totalSpeechSeconds,
                        lab.mode.suggestedSeconds.lowerBound, lab.mode.suggestedSeconds.upperBound, lab.mode.displayName)).font(.caption)
            Button("Continue") { lab.step = .build }.disabled(lab.clips.isEmpty || recorder.isRecording)
        } footer: {
            Text("Pocket TTS conditions on up to 10 seconds of reference audio, so ZMF picks the cleanest window. Longer recordings help selection; they don't train a bigger model.")
        }
    }

    @ViewBuilder private func build(_ lab: VoiceLabModel) -> some View {
        Section("3 · Build on device") {
            if !PocketTTSEngine.isFullyInstalled {
                NoticeBanner(symbol: "arrow.down.circle", text: "First use downloads the Pocket TTS Core ML models and voice encoder (~770 MB) from Hugging Face. After that, cloning and speech work offline. Inference never leaves this iPhone.")
            }
            Button {
                Task { await lab.buildProfile() }
            } label: {
                Label("Create voice", systemImage: "wand.and.stars")
            }
            .disabled(lab.isWorking)
            Button("Back") { lab.step = .samples }.disabled(lab.isWorking)
        }
    }

    @ViewBuilder private func review(_ lab: VoiceLabModel) -> some View {
        Section("4 · Review") {
            if let p = lab.draft {
                Text(p.displayName).font(.headline)
                if let q = p.quality {
                    Text(String(format: "Reference: %.1f s speech, SNR ≈ %.0f dB — %@", q.speechSeconds, q.estimatedSNRdB, q.grade)).font(.caption)
                }
            }
            if let url = lab.previewURL { Button("Play preview") { PreviewPlayer.shared.play(url) } }
            Button("Approve") { lab.approve(); dismiss() }
            Button("Generate another preview") { Task { await lab.retry() } }.disabled(lab.isWorking)
            Button("Delete", role: .destructive) { lab.discard(); dismiss() }
        }
    }
}

struct VoiceProfileDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let profileID: UUID

    var body: some View {
        if let p = app.voices.profile(profileID) {
            Form {
                Section("Profile") {
                    LabeledContent("Engine", value: p.engine.displayName)
                    LabeledContent("Model", value: p.engineVersion)
                    LabeledContent("Mode", value: p.cloneMode.displayName)
                    LabeledContent("Created", value: p.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Storage", value: AppFiles.format(app.voices.storageBytes(p.id)))
                    if !p.conditioningFiles.isEmpty { LabeledContent("Styles", value: p.conditioningFiles.keys.sorted().joined(separator: ", ")) }
                }
                Section("Consent") {
                    LabeledContent("Voice owner", value: p.consent.voiceOwnerName)
                    Text(p.consent.statement).font(.footnote)
                    LabeledContent("Granted", value: p.consent.grantedAt.formatted(date: .abbreviated, time: .shortened))
                    if let r = p.consent.revokedAt { LabeledContent("Revoked", value: r.formatted(date: .abbreviated, time: .shortened)) }
                    Text("Uses: " + p.consent.grantedUsages.map(\.displayName).sorted().joined(separator: ", ")).font(.caption)
                }
                if let q = p.quality {
                    Section("Reference quality (measured)") {
                        LabeledContent("Speech", value: String(format: "%.1f s", q.speechSeconds))
                        LabeledContent("SNR estimate", value: String(format: "%.0f dB", q.estimatedSNRdB))
                        LabeledContent("Peak", value: String(format: "%.1f dBFS", q.peakDBFS))
                        LabeledContent("Clipping", value: String(format: "%.2f%%", q.clippedFraction * 100))
                    }
                }
                Section {
                    Button("Preview") { Task { await app.voiceLab.previewProfile(p) } }.disabled(!p.approved)
                    if p.allows(.navigation) {
                        Button(app.settings.navigationVoiceID == "clone:\(p.id.uuidString)" ? "✓ Navigation voice" : "Use for navigation") {
                            app.settings.navigationVoiceID = "clone:\(p.id.uuidString)"
                        }
                    }
                    if p.consent.isActive {
                        Button("Revoke consent", role: .destructive) { app.voices.revokeConsent(p.id) }
                    }
                    Button("Delete voice and all its data", role: .destructive) {
                        if app.settings.navigationVoiceID.contains(p.id.uuidString) { app.settings.navigationVoiceID = VoiceSelection.systemDefaultID }
                        app.voices.delete(p.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle(p.displayName)
            .zmfScreen()
        } else {
            Text("Voice deleted.")
        }
    }
}

struct SystemVoicePicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                Section { TextField("Profile name (e.g. Narrator Nova)", text: $name) }
                Section("Voices on this iPhone") {
                    ForEach(AVSpeechSynthesisVoice.speechVoices().sorted { $0.language < $1.language }, id: \.identifier) { v in
                        Button {
                            let personal = v.voiceTraits.contains(.isPersonalVoice)
                            app.voiceLab.addSystemProfile(name: name.isEmpty ? v.name : name, voice: v, personal: personal)
                            dismiss()
                        } label: {
                            HStack {
                                Text(v.name)
                                if v.voiceTraits.contains(.isPersonalVoice) { StatusPill(text: "Personal Voice") }
                                Spacer()
                                Text(v.language).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add voice")
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}
