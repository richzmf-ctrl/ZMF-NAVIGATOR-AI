import SwiftUI
import ZMFCore

/// Model and Download Manager. A model is reported as installed only when every
/// required file is on disk. Download progress is measured from bytes on disk.
struct ModelManagerView: View {
    @Environment(AppModel.self) private var app
    @State private var engine = VoiceEngineStatus(modelFilesPresent: false, encoderPresent: false, engineInitialized: false)
    @State private var working = false
    @State private var progressBytes: Int64 = 0
    @State private var message: String?
    @State private var sizes: [StorageRow] = []
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Status", value: statusText)
                LabeledContent("Download size", value: "≈ \(PocketTTSEngine.approximateDownloadMB) MB (model + voice encoder)")
                LabeledContent("Installed size", value: AppFiles.format(engine.installedBytes))
                LabeledContent("License", value: PocketTTSEngine.license)
                LabeledContent("Supports", value: "Voice cloning from natural speech, speech generation (English)")
                LabeledContent("Device compatibility", value: "iOS 18+, A17 Pro / A18 class recommended")
                LabeledContent("Storage needed", value: "≈ 1.5 GB free during install")
                LabeledContent("Integrity", value: integrityText)
                if !engine.missingModelFiles.isEmpty {
                    Text("Missing: " + engine.missingModelFiles.joined(separator: ", ")).font(.caption).foregroundStyle(ZMFTheme.warning)
                }
                LabeledContent("Voice encoder (Mimi)", value: engine.encoderPresent ? "Installed" : "Not installed")
                if working {
                    ProgressView(value: min(1, Double(progressBytes) / Double(PocketTTSEngine.approximateDownloadMB * 1_048_576))) {
                        Text("Downloading and loading… \(AppFiles.format(progressBytes)) on disk").font(.caption)
                    }
                }
                Button(engine.modelFilesPresent && engine.encoderPresent ? "Verify and load" : "Install voice model") {
                    Task { await install() }
                }
                .disabled(working || (!app.settings.allowModelDownloads && !(engine.modelFilesPresent && engine.encoderPresent)))
                NavigationLink("Voice Diagnostics & repair") { VoiceDiagnosticsView() }
                Button("Delete model files", role: .destructive) { confirmDelete = true }.disabled(working)
                if let m = message { Text(m).font(.caption) }
            } header: { Text("Voice model · Pocket TTS (Core ML)") } footer: {
                Text("Downloaded once from Hugging Face (FluidInference/pocket-tts-coreml) through FluidAudio. If a download is interrupted, install again: anything incomplete is downloaded again (FluidAudio does not resume a partial file). After installation, cloning and speech work in airplane mode. Your recordings and voices never leave this iPhone.")
            }

            Section("Language model") {
                LabeledContent("Apple Foundation Model", value: app.llm.availability.isAvailable ? "Ready (managed by iOS)" : "Unavailable")
                Text(app.llm.availability.message).font(.caption)
                LabeledContent("Downloadable quantized models (MLX / llama.cpp)", value: "Not implemented")
                Text("When no language model is available, ZMF uses deterministic templates, and they are labeled as templates.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Optional models") {
                LabeledContent("Whisper voice models", value: "None verified")
                LabeledContent("Singing voice models", value: "None verified")
                LabeledContent("Neural music models", value: "None verified")
                Text("No on-device whisper, singing or neural music model has been verified for iPhone with a compatible license, so none is offered. Music uses the built-in composer and synthesizer.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Speech recognition") {
                LabeledContent("On-device recognition", value: app.transcriber.supportsOnDevice ? "Available" : "Not available for this language")
            }
            Section("Maps") {
                LabeledContent("Downloaded map regions", value: "Not implemented")
                LabeledContent("Offline routing data", value: "Not implemented")
                Text("Guidance continues on an already-calculated route without internet. New routes use Apple MapKit online.").font(.caption)
            }
            Section("ASMR sound library") {
                LabeledContent("Trigger sounds", value: "\(TriggerKind.allCases.count) procedural generators")
                LabeledContent("Download size", value: "None — synthesized on this iPhone")
            }
            Section("Your content") {
                ForEach(sizes) { row in LabeledContent(row.name, value: AppFiles.format(row.bytes)) }
                LabeledContent("Free space", value: AppFiles.format(AppFiles.freeSpaceBytes))
                Button("Clear speech cache") { try? FileManager.default.removeItem(at: AppFiles.speechCache); refresh() }
                Button("Clear journey buffer") { try? FileManager.default.removeItem(at: AppFiles.radio); refresh() }
            }
        }
        .navigationTitle("Models & Downloads")
        .zmfScreen()
        .task { refresh() }
        .confirmationDialog("Delete the voice model files? Your voice profiles are kept; cloning and cloned speech need the model again.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete model", role: .destructive) {
                Task {
                    await PocketTTSEngine.shared.unload()
                    try? FileManager.default.removeItem(at: PocketTTSEngine.modelDirectory)
                    refresh()
                }
            }
        }
    }

    private var statusText: String {
        if engine.initializationError != nil { return "Failed to load — run repair" }
        if engine.modelFilesPresent && engine.encoderPresent { return engine.engineInitialized ? "Installed · loaded" : "Installed" }
        if engine.modelFilesPresent { return "Installed · voice encoder missing" }
        return engine.installedBytes > 0 ? "Partially downloaded" : "Not installed"
    }

    private var integrityText: String {
        if engine.modelFilesPresent && engine.encoderPresent { return "All \(PocketTTSEngine.requiredFiles.count + 1) components present" }
        return "\(engine.missingModelFiles.count + (engine.encoderPresent ? 0 : 1)) component(s) missing"
    }

    private func install() async {
        working = true
        message = nil
        let poll = Task { @MainActor in
            while !Task.isCancelled {
                progressBytes = PocketTTSEngine.installedBytes
                try? await Task.sleep(for: .seconds(1))
            }
        }
        do {
            try await PocketTTSEngine.shared.install()
            message = "Voice model installed and loaded. Cloning works offline now."
        } catch {
            message = PocketTTSEngine.explain(error)
        }
        poll.cancel()
        working = false
        refresh()
    }

    private func refresh() {
        Task {
            engine = await PocketTTSEngine.shared.status()
        }
        sizes = [StorageRow(name: "Voice profiles", bytes: AppFiles.size(of: AppFiles.voices)),
                 StorageRow(name: "Productions", bytes: AppFiles.size(of: AppFiles.productions)),
                 StorageRow(name: "Music", bytes: AppFiles.size(of: AppFiles.music)),
                 StorageRow(name: "Audiobooks", bytes: AppFiles.size(of: AppFiles.audiobooks)),
                 StorageRow(name: "Journey buffer", bytes: AppFiles.size(of: AppFiles.radio)),
                 StorageRow(name: "Speech cache", bytes: AppFiles.size(of: AppFiles.speechCache))]
    }
}
