import SwiftUI
import ZMFCore

/// Voice Diagnostics Center: shows the real inputs the generation policy uses and
/// replaces vague failures with actionable findings.
struct VoiceDiagnosticsView: View {
    @Environment(AppModel.self) private var app
    @State private var engine = VoiceEngineStatus(modelFilesPresent: false, encoderPresent: false, engineInitialized: false)
    @State private var engineError: String?
    @State private var engineSuccess: Date?
    @State private var realTimeFactor: Double?
    @State private var findings: [DiagnosticFinding] = []
    @State private var repairLog: [String] = []
    @State private var running = false
    @State private var repairing = false
    @State private var selfTest: String?

    var body: some View {
        let c = app.power.conditions
        @Bindable var s = app.settings
        Form {
            Section {
                Button {
                    Task { await runDiagnostics(selfTest: true) }
                } label: { Label("Run Voice Diagnostics", systemImage: "stethoscope") }
                .disabled(running || repairing)
                Button {
                    Task { await repair() }
                } label: { Label("Repair Voice Engine", systemImage: "wrench.and.screwdriver") }
                .disabled(running || repairing)
                if running || repairing { ProgressView(repairing ? "Repairing… (a download may take several minutes)" : "Checking…") }
            } footer: {
                Text("Repair verifies every model component, downloads anything missing (including the voice encoder), re-downloads damaged files, reloads the engine and runs a short self-test.")
            }

            if !findings.isEmpty {
                Section("Findings") {
                    ForEach(findings) { f in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: icon(f.severity)).foregroundStyle(color(f.severity))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.title).font(.subheadline.weight(.semibold))
                                Text(f.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Power") {
                LabeledContent("Battery", value: c.batteryPercent.map { "\($0)%" } ?? "Battery information is unavailable")
                LabeledContent("Charging", value: c.charge.displayName)
                LabeledContent("Low Power Mode", value: c.lowPowerMode ? "On" : "Off")
                LabeledContent("Thermal state", value: ThermalLevelText.name(c.thermal))
                LabeledContent("Power mode", value: app.power.mode.displayName)
                Text(app.power.mode.explanation).font(.caption).foregroundStyle(.secondary)
            }
            Section("Memory and storage") {
                LabeledContent("Available memory", value: c.availableMemoryMB.map { "\(Int($0)) MB" } ?? "Unknown")
                LabeledContent("Memory pressure", value: pressure(c.availableMemoryMB))
                if let w = app.power.lastMemoryWarning {
                    LabeledContent("Last memory warning", value: w.formatted(date: .omitted, time: .shortened))
                }
                LabeledContent("Free storage", value: AppFiles.format(AppFiles.freeSpaceBytes))
            }
            Section("Voice engine") {
                LabeledContent("Selected inference engine", value: "Pocket TTS · FluidAudio (Core ML)")
                LabeledContent("Model installation", value: engine.modelFilesPresent ? "Installed (\(AppFiles.format(engine.installedBytes)))" : "Not installed")
                if !engine.missingModelFiles.isEmpty {
                    Text("Missing: " + engine.missingModelFiles.joined(separator: ", ")).font(.caption).foregroundStyle(ZMFTheme.warning)
                }
                LabeledContent("Voice encoder", value: engine.encoderPresent ? "Available" : "Missing")
                LabeledContent("Model initialization", value: engine.engineInitialized ? "Loaded" : (engine.initializationError == nil ? "Not loaded yet" : "Failed"))
                LabeledContent("Performance profile", value: app.settings.processingPreset.displayName)
                if let r = realTimeFactor {
                    LabeledContent("Last generation speed", value: String(format: "%.2f× real time", 1 / max(r, 0.001)))
                }
                LabeledContent("Last successful generation", value: engineSuccess.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "None yet")
                if let e = engineError ?? app.resources.lastError {
                    VStack(alignment: .leading) {
                        Text("Last generation error").font(.caption.weight(.semibold))
                        Text(e).font(.caption).foregroundStyle(ZMFTheme.warning)
                    }
                }
                if let s = selfTest { Text(s).font(.caption) }
            }
            if let report = latestReference {
                Section("Reference audio validation") {
                    LabeledContent("Speech", value: String(format: "%.1f s of %.1f s", report.speechSeconds, report.durationSeconds))
                    LabeledContent("Signal-to-noise", value: String(format: "%.0f dB", report.estimatedSNRdB))
                    LabeledContent("Grade", value: report.grade)
                    ForEach(report.issues, id: \.self) { Text($0.message).font(.caption) }
                }
            }
            if !repairLog.isEmpty {
                Section("Repair log") {
                    ForEach(Array(repairLog.enumerated()), id: \.offset) { Text($0.element).font(.caption) }
                }
            }
            Section {
                Stepper("Eco below \(Int(s.powerThresholds.ecoBelow * 100))%", value: $s.powerThresholds.ecoBelow, in: 0.15...0.6, step: 0.05)
                Stepper("Critical below \(Int(s.powerThresholds.criticalBelow * 100))%", value: $s.powerThresholds.criticalBelow, in: 0.05...0.25, step: 0.01)
                Button("Restore defaults") { s.powerThresholds = .default }
            } header: { Text("Battery thresholds") } footer: {
                Text("These are application defaults, not hardware limits. Low Power Mode switches to Eco settings but never blocks voice cloning. Thermal protection cannot be turned off.")
            }
        }
        .navigationTitle("Voice Diagnostics")
        .zmfScreen()
        .task { await runDiagnostics(selfTest: false) }
    }

    private var latestReference: ReferenceAudioReport? {
        app.voiceLab.clips.last?.report ?? app.voices.profiles.last(where: { $0.engine == .pocketTTS })?.quality
    }

    private func pressure(_ mb: Double?) -> String {
        guard let mb else { return "Unknown" }
        if mb < WorkloadKind.voiceCloning.memoryMB { return "High (too little for voice models)" }
        if mb < 1_500 { return "Elevated" }
        return "Normal"
    }

    private func refreshEngine() async {
        let e = PocketTTSEngine.shared
        engine = await e.status()
        engineError = await e.lastError
        engineSuccess = await e.lastSuccess
        realTimeFactor = await e.lastRealTimeFactor
    }

    private func runDiagnostics(selfTest test: Bool) async {
        running = true
        defer { running = false }
        app.power.refresh()
        await refreshEngine()
        if test && engine.modelFilesPresent {
            do {
                let start = Date()
                let s = try await app.resources.run(.speechSynthesis, size: .short, label: "Diagnostics self-test") {
                    try await PocketTTSEngine.shared.synthesize(text: "Diagnostics test.", builtInVoice: "alba")
                }
                selfTest = String(format: "Self-test: %.1f s of speech generated in %.1f s on this iPhone.",
                                  Double(s.count) / Double(PocketTTSEngine.sampleRate), Date().timeIntervalSince(start))
            } catch {
                selfTest = "Self-test failed: " + PocketTTSEngine.explain(error)
            }
            await refreshEngine()
        }
        findings = VoiceDiagnostics.evaluate(engine: engine, conditions: app.power.conditions, reference: latestReference,
                                             preset: app.settings.processingPreset, networkAllowed: app.settings.allowModelDownloads,
                                             thresholds: app.settings.powerThresholds)
    }

    private func repair() async {
        repairing = true
        repairLog = ["Starting repair…"]
        let allow = app.settings.allowModelDownloads
        let log = await PocketTTSEngine.shared.repair(allowDownloads: allow)
        repairLog = log
        repairing = false
        await runDiagnostics(selfTest: false)
    }

    private func icon(_ s: DiagnosticFinding.Severity) -> String {
        switch s {
        case .ok: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .blocking: return "xmark.octagon.fill"
        }
    }

    private func color(_ s: DiagnosticFinding.Severity) -> Color {
        switch s {
        case .ok: return .green
        case .info: return .blue
        case .warning: return .orange
        case .blocking: return .red
        }
    }
}
