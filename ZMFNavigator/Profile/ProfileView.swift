import SwiftUI
import UIKit
import SwiftData
import Speech
import ZMFCore

struct ProfileView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var s = app.settings
        NavigationStack {
            Form {
                Section("Navigation voice") {
                    Picker("Voice", selection: $s.navigationVoiceID) {
                        ForEach(app.renderer.availableVoices(for: .navigation)) { v in Text(v.name).tag(v.id) }
                    }
                    Picker("Style", selection: $s.announcementStyle) {
                        ForEach(AnnouncementStyle.allCases) { Text($0.displayName).tag($0) }
                    }
                    HStack { Text("Speed"); Slider(value: $s.speechRate, in: 0.2...0.8) }
                    HStack { Text("Volume"); Slider(value: $s.navigationVolume, in: 0.2...1) }
                    Picker("Units", selection: $s.units) {
                        Text("Miles / feet").tag(DistanceUnits.imperial)
                        Text("Kilometers / meters").tag(DistanceUnits.metric)
                    }
                    Button("Preview navigation voice") { app.navigation.previewVoice() }
                    NavigationLink("Custom phrases & pronunciation") { PhrasesEditor() }
                }
                Section("Local AI") {
                    LabeledContent("Language model", value: app.llm.availability.isAvailable ? "Apple on-device model" : "Unavailable")
                    if !app.llm.availability.isAvailable { Text(app.llm.availability.message).font(.caption) }
                    Picker("Processing", selection: $s.processingPreset) {
                        ForEach(ProcessingPreset.allCases) { Text($0.displayName).tag($0) }
                    }
                    Text(s.processingPreset.summary).font(.caption).foregroundStyle(.secondary)
                    ResourceStatusView()
                    NavigationLink("Voice Diagnostics") { VoiceDiagnosticsView() }
                    NavigationLink("Models & Downloads") { ModelManagerView() }
                }
                Section("Privacy") {
                    Toggle("Face ID / passcode lock", isOn: $s.biometricLock)
                    Toggle("Allow internet (maps, routes, links)", isOn: $s.allowNetwork)
                    Toggle("Allow model downloads", isOn: $s.allowModelDownloads)
                    Toggle("Keep recent destinations", isOn: $s.keepLocationHistory)
                    Toggle("J.A.R.V.I.S. memory (encrypted)", isOn: $s.assistantMemory)
                    NavigationLink("Permissions & data") { PrivacyCenterView() }
                }
                Section("About") {
                    NavigationLink("Feature status (v\(FeatureRegistry.version))") { FeatureStatusView() }
                    NavigationLink("Licenses") { LicensesView() }
                    LabeledContent("Version", value: "0.1.0 — The Journey Begins")
                    Text("Founder & owner: Zachary Froelicher · ZMF Studios").font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Profile")
            .zmfScreen()
        }
    }
}

struct ResourceStatusView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let c = app.power.conditions
        let memory = c.availableMemoryMB.map { "≈ \(Int($0)) MB" } ?? "unknown"
        VStack(alignment: .leading, spacing: 4) {
            Text("Power mode: \(app.power.mode.displayName) · \(c.batteryDescription)\(c.lowPowerMode ? " · Low Power Mode" : "")")
            Text("Thermal: \(ThermalLevelText.name(c.thermal)) · Free memory \(memory) · Free storage ≈ \(Int(c.freeStorageMB / 1024)) GB")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .onAppear { app.power.refresh() }
    }
}

struct PhrasesEditor: View {
    @Environment(AppModel.self) private var app
    @State private var written = ""
    @State private var spoken = ""

    var body: some View {
        @Bindable var s = app.settings
        Form {
            Section("Custom phrases") {
                TextField("Start", text: $s.customPhrases.start)
                TextField("Approaching", text: $s.customPhrases.approaching)
                TextField("Arrival", text: $s.customPhrases.arrival)
            }
            Section {
                ForEach(s.pronunciation.entries.keys.sorted(), id: \.self) { k in
                    HStack { Text(k); Spacer(); Text(s.pronunciation.entries[k] ?? "").foregroundStyle(.secondary) }
                }
                .onDelete { idx in
                    let keys = s.pronunciation.entries.keys.sorted()
                    for i in idx { s.pronunciation.entries[keys[i]] = nil }
                }
                HStack {
                    TextField("Written (e.g. Schuylkill)", text: $written)
                    TextField("Say as (SKOO-kill)", text: $spoken)
                    Button("Add") { s.pronunciation.entries[written] = spoken; written = ""; spoken = "" }
                        .disabled(written.isEmpty || spoken.isEmpty)
                }
            } header: { Text("Pronunciation") } footer: {
                Text("Corrections change only how text is spoken. The on-screen instruction from the routing engine is never altered.")
            }
        }
        .navigationTitle("Phrases")
        .zmfScreen()
    }
}

struct StorageRow: Identifiable {
    var id: String { name }
    var name: String
    var bytes: Int64
}

struct PrivacyCenterView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmDelete = false
    @State private var exportURL: URL?

    var body: some View {
        Form {
            Section("Permissions") {
                LabeledContent("Location", value: authText)
                LabeledContent("Speech recognition", value: speechText)
                Button("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Section {
                Text("• No accounts, ads, analytics or tracking.\n• AI runs on device; nothing you create is uploaded.\n• Voice references, voice embeddings, consent records and assistant memory are AES-GCM encrypted with a key kept in the Keychain on this device.\n• Network is used only for Apple Maps, links you open and model downloads.")
                    .font(.footnote)
            } header: { Text("What ZMF does with data") }
            Section("Your data") {
                Button("Export my data") { exportURL = DataExporter.export(app: app) }
                if let url = exportURL { ShareLink("Share export", item: url) }
                Button("Delete all data", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle("Privacy")
        .zmfScreen()
        .confirmationDialog("Delete everything?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete all data", role: .destructive) { app.deleteAllData() }
        } message: {
            Text("Voice profiles, recordings, productions, saved places, settings and the encryption key are permanently removed.")
        }
    }

    private var authText: String {
        switch app.location.authorization {
        case .authorizedAlways: return "Always"
        case .authorizedWhenInUse: return "While using"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        default: return "Not asked"
        }
    }

    private var speechText: String {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return "Allowed (on-device only)"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        default: return "Not asked"
        }
    }
}

/// Exports user data as readable JSON (voice audio is excluded unless decrypted on purpose).
enum DataExporter {
    @MainActor
    static func export(app: AppModel) -> URL? {
        struct Export: Encodable {
            var exportedAt = Date()
            var voiceProfiles: [VoiceProfile]
            var stations: [RadioStation]
            var podcasts: [PodcastEpisode]
            var audiobooks: [String]
            var savedPlaces: [[String: String]]
            var vehicle: VehicleProfile
        }
        let places = (try? app.container.mainContext.fetch(FetchDescriptor<SavedPlace>())) ?? []
        let e = Export(voiceProfiles: app.voices.profiles, stations: app.radio.stations, podcasts: app.podcasts.episodes,
                       audiobooks: app.audiobooks.books.map(\.title),
                       savedPlaces: places.map { ["name": $0.name, "kind": $0.kind, "lat": "\($0.latitude)", "lon": "\($0.longitude)"] },
                       vehicle: app.settings.vehicle)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(e) else { return nil }
        let url = AppFiles.exports.appendingPathComponent("ZMF-Navigator-export.json")
        try? data.write(to: url)
        return url
    }
}

struct FeatureStatusView: View {
    var body: some View {
        List {
            ForEach(Array(Set(FeatureRegistry.entries.map(\.area))).sorted(), id: \.self) { area in
                Section(area) {
                    ForEach(FeatureRegistry.entries.filter { $0.area == area }) { f in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top) {
                                Text(f.name).font(.subheadline)
                                Spacer()
                                StatusPill(text: f.status.rawValue, color: color(f.status))
                            }
                            if !f.note.isEmpty { Text(f.note).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Feature status")
        .zmfScreen()
    }

    private func color(_ s: FeatureStatus) -> Color {
        switch s {
        case .tested, .implemented: return ZMFTheme.success
        case .deviceVerificationRequired, .externalAccessRequired: return ZMFTheme.electric
        case .experimental: return ZMFTheme.warning
        case .notImplemented: return .gray
        }
    }
}

struct LicensesView: View {
    var body: some View {
        List {
            item("FluidAudio 0.18.6", "Apache License 2.0 — FluidInference", "On-device TTS / voice cloning runtime (Core ML).")
            item("Kyutai Pocket TTS model weights", "CC-BY-4.0 — Kyutai Labs", "Downloaded at runtime. Attribution: Kyutai Labs, kyutai.org.")
            item("NemoTextProcessing (via FluidAudio)", "Apache License 2.0", "Text normalization xcframework bundled by FluidAudio.")
            item("Apple frameworks", "Apple SDK license", "SwiftUI, MapKit, AVFoundation, Speech, FoundationModels, CryptoKit, SwiftData.")
            item("ZMFCore", "Proprietary — ZMF Studios", "Navigation math, music engine, parsers in this repository.")
            Text("Full inventory: Documentation/THIRD_PARTY_LICENSES.md").font(.caption)
        }
        .navigationTitle("Licenses")
        .zmfScreen()
    }

    private func item(_ name: String, _ license: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.headline)
            Text(license).font(.subheadline).foregroundStyle(ZMFTheme.electric)
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }
}
