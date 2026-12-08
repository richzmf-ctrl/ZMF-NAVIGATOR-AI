import Foundation

// MARK: - Power management and adaptive generation policy
//
// V0.2.0 replaces the V0.1 `ResourcePolicy`. Root cause of the V0.1 bug
// "Low battery: only speech synthesis runs": in Balanced mode the old policy
// refused *every* non-speech workload, including voice cloning, whenever Low
// Power Mode was on OR the battery was below 20 %, and it reported both cases
// as "Low battery" (so a full battery with Low Power Mode on showed a
// low-battery error). Eco mode refused cloning unless the phone was charging.
//
// The new policy never refuses work because of Low Power Mode alone, never
// treats an unknown battery reading as 0 %, keeps short jobs (voice enrollment,
// previews) available at every battery level, pauses only long productions on
// a critical battery, and pauses inference only for serious/critical thermal
// states, which resume automatically.

public enum ThermalLevelText {
    public static func name(_ t: ThermalLevel) -> String {
        switch t {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        }
    }
}

public enum ChargeState: String, Codable, Sendable {
    case unknown, unplugged, charging, full
    public var isConnected: Bool { self == .charging || self == .full }
    public var displayName: String {
        switch self {
        case .unknown: return "Unknown"
        case .unplugged: return "On battery"
        case .charging: return "Charging"
        case .full: return "Fully charged (plugged in)"
        }
    }
}

public enum BatteryInterpretation {
    /// Converts UIDevice.batteryLevel (0.0…1.0, or -1.0 when unavailable) into a
    /// fraction. Returns nil for unavailable or out-of-range values. 0.75 means
    /// 75 %, never 0.75 %.
    public static func fraction(fromRaw raw: Float) -> Double? {
        guard raw.isFinite, raw >= 0, raw <= 1 else { return nil }
        return Double(raw)
    }

    public static func percent(_ fraction: Double?) -> Int? {
        fraction.map { Int(($0 * 100).rounded()) }
    }
}

public enum WorkloadKind: String, Sendable, CaseIterable {
    case languageModel, speechSynthesis, voiceCloning, musicRendering, transcription, audioMixing

    /// Rough peak resident memory needed, used for admission control.
    public var memoryMB: Double {
        switch self {
        case .languageModel: return 1200
        case .speechSynthesis: return 700
        case .voiceCloning: return 750
        case .musicRendering: return 200
        case .transcription: return 250
        case .audioMixing: return 200
        }
    }

    /// Neural workloads hold one shared "heavy model" slot: they run one at a time.
    public var isHeavyModel: Bool {
        switch self {
        case .languageModel, .speechSynthesis, .voiceCloning: return true
        case .musicRendering, .transcription, .audioMixing: return false
        }
    }

    public var displayName: String {
        switch self {
        case .languageModel: return "Language model"
        case .speechSynthesis: return "Voice generation"
        case .voiceCloning: return "Voice enrollment"
        case .musicRendering: return "Music rendering"
        case .transcription: return "Speech recognition"
        case .audioMixing: return "Audio mixing"
        }
    }
}

/// How much work a request represents.
public enum JobSize: String, Sendable {
    /// Seconds of compute: voice enrollment, a preview sentence, a navigation prompt.
    case short
    /// A paragraph or a few lines.
    case standard
    /// A whole episode, chapter or long ASMR session.
    case production
}

/// Configurable application defaults (not hardware guarantees).
public struct PowerThresholds: Codable, Sendable, Equatable {
    public var ecoBelow: Double
    public var criticalBelow: Double
    public var minFreeStorageMB: Double

    public init(ecoBelow: Double = 0.30, criticalBelow: Double = 0.15, minFreeStorageMB: Double = 200) {
        self.ecoBelow = ecoBelow
        self.criticalBelow = criticalBelow
        self.minFreeStorageMB = minFreeStorageMB
    }

    public static let `default` = PowerThresholds()
}

public struct DeviceConditions: Sendable, Equatable {
    public var thermal: ThermalLevel
    /// Battery as a fraction 0…1, nil when iOS reports it as unavailable.
    public var battery: Double?
    public var charge: ChargeState
    public var lowPowerMode: Bool
    public var isNavigating: Bool
    /// From os_proc_available_memory; nil when unknown.
    public var availableMemoryMB: Double?
    public var freeStorageMB: Double

    public init(thermal: ThermalLevel = .nominal, battery: Double? = 1, charge: ChargeState = .unplugged,
                lowPowerMode: Bool = false, isNavigating: Bool = false, availableMemoryMB: Double? = 4000,
                freeStorageMB: Double = 10_000) {
        self.thermal = thermal
        self.battery = battery
        self.charge = charge
        self.lowPowerMode = lowPowerMode
        self.isNavigating = isNavigating
        self.availableMemoryMB = availableMemoryMB
        self.freeStorageMB = freeStorageMB
    }

    public var batteryPercent: Int? { BatteryInterpretation.percent(battery) }
    public var isCharging: Bool { charge.isConnected }

    public var batteryDescription: String {
        guard let p = batteryPercent else { return "Battery information is unavailable" }
        return "\(p)% · \(charge.displayName)"
    }
}

public enum PowerMode: String, Sendable, CaseIterable {
    case normal, eco, critical, charging, unknownBattery

    public var displayName: String {
        switch self {
        case .normal: return "Normal"
        case .eco: return "Eco"
        case .critical: return "Critical battery"
        case .charging: return "Charging"
        case .unknownBattery: return "Battery unknown"
        }
    }

    public var explanation: String {
        switch self {
        case .normal: return "All supported local voice enrollment and generation is available."
        case .eco: return "Battery is between 15 and 30 percent or Low Power Mode is on. Voice cloning and generation still run, with shorter chunks and one job at a time."
        case .critical: return "Battery is below 15 percent. Work is saved, short previews and voice enrollment still run, long productions pause until you connect a charger."
        case .charging: return "Connected to power. Heavier generation is allowed while memory and temperature permit."
        case .unknownBattery: return "iOS did not report a battery level. ZMF uses conservative settings but does not treat this as a low battery."
        }
    }
}

public struct GenerationDecision: Equatable, Sendable {
    public enum Verdict: String, Sendable {
        /// Run now.
        case run
        /// Temporarily not allowed; resumes automatically when conditions improve.
        case pause
        /// Cannot run until the user does something (free memory or storage).
        case deny
    }

    public var verdict: Verdict
    public var mode: PowerMode
    /// User-facing, actionable explanation. nil when running normally.
    public var reason: String?
    /// Suggested pause between work units, so navigation and the UI stay responsive.
    public var throttleSeconds: Double
    /// Maximum characters of text per synthesis chunk.
    public var maxChunkCharacters: Int
    /// Release models that are not needed for this job before starting.
    public var releaseIdleModels: Bool

    public var allowed: Bool { verdict == .run }
}

public enum PowerPolicy {
    public static func mode(_ c: DeviceConditions, thresholds t: PowerThresholds = .default) -> PowerMode {
        guard let b = c.battery else { return c.charge.isConnected ? .charging : .unknownBattery }
        if c.charge.isConnected { return .charging }
        if b < t.criticalBelow { return .critical }
        if b < t.ecoBelow || c.lowPowerMode { return .eco }
        return .normal
    }

    public static func decide(_ w: WorkloadKind, size: JobSize, preset: ProcessingPreset,
                              conditions c: DeviceConditions, thresholds t: PowerThresholds = .default) -> GenerationDecision {
        let m = mode(c, thresholds: t)

        var chunk: Int
        var throttle: Double
        var release = false
        switch m {
        case .charging: chunk = 400; throttle = 0
        case .normal: chunk = 300; throttle = 0
        case .unknownBattery: chunk = 200; throttle = 0.3
        case .eco: chunk = 160; throttle = 0.5; release = true
        case .critical: chunk = 120; throttle = 1; release = true
        }
        switch preset {
        case .eco: chunk = min(chunk, 160); throttle = max(throttle, 0.5); release = true
        case .studio: if m == .normal || m == .charging { chunk += 100 }
        case .balanced: break
        case .travel: if c.isNavigating { throttle = max(throttle, 1.5) }
        }

        func result(_ v: GenerationDecision.Verdict, _ reason: String?) -> GenerationDecision {
            GenerationDecision(verdict: v, mode: m, reason: reason, throttleSeconds: throttle,
                               maxChunkCharacters: chunk, releaseIdleModels: release)
        }

        // Thermal protection is never bypassed. Inference pauses and resumes when cool.
        if c.thermal == .critical {
            return result(.pause, "Generation paused because the iPhone is too hot (thermal state critical). It resumes automatically when the device cools down.")
        }
        if c.thermal == .serious && w != .audioMixing && size != .short {
            return result(.pause, "Generation paused because of thermal conditions (serious). Short previews still run; this job resumes when the iPhone cools down.")
        }
        if c.thermal == .serious { throttle = max(throttle, 2); release = true }
        else if c.thermal == .fair { throttle = max(throttle, 0.5) }

        if c.freeStorageMB < t.minFreeStorageMB {
            return result(.deny, "Less than \(Int(t.minFreeStorageMB)) MB of storage is free. Delete rendered audio or downloads in Settings ▸ Storage, then try again.")
        }
        if let mem = c.availableMemoryMB, mem < w.memoryMB {
            return result(.deny, "Insufficient available memory for this model (needs about \(Int(w.memoryMB)) MB, \(Int(mem)) MB free). Close other apps or stop playback-heavy features and try again.")
        }

        if m == .critical && size == .production {
            let pct = c.batteryPercent.map { "\($0)%" } ?? "critical"
            return result(.pause, "Battery is at \(pct). Long productions are paused and your progress is saved. Connect a charger to resume. Voice enrollment and short previews still work.")
        }

        if preset == .travel && c.isNavigating && w == .languageModel && c.thermal >= .fair {
            return result(.pause, "Travel Mode: navigation has priority while the device is warm. Writing resumes when it cools down or guidance ends.")
        }

        return result(.run, nil)
    }
}

/// Splits text into synthesis chunks no longer than `maxCharacters`, preferring
/// sentence boundaries, then commas, then spaces.
public enum TextChunker {
    public static func chunks(_ text: String, maxCharacters: Int) -> [String] {
        let limit = max(40, maxCharacters)
        var out: [String] = []
        var sentences: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ".!?…\n".contains(ch) {
                let s = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { sentences.append(s) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { sentences.append(tail) }

        var buffer = ""
        func flush() { if !buffer.isEmpty { out.append(buffer); buffer = "" } }
        for s in sentences {
            if s.count > limit {
                flush()
                out += split(s, limit: limit)
            } else if buffer.isEmpty {
                buffer = s
            } else if buffer.count + 1 + s.count <= limit {
                buffer += " " + s
            } else {
                flush()
                buffer = s
            }
        }
        flush()
        return out
    }

    private static func split(_ s: String, limit: Int) -> [String] {
        var out: [String] = []
        var line = ""
        for word in s.split(separator: " ") {
            let w = String(word)
            if line.isEmpty { line = w }
            else if line.count + 1 + w.count <= limit { line += " " + w }
            else {
                out.append(line)
                line = w
            }
        }
        if !line.isEmpty { out.append(line) }
        return out
    }
}

// MARK: - Voice diagnostics

public struct VoiceEngineStatus: Sendable, Equatable {
    public var modelFilesPresent: Bool
    public var missingModelFiles: [String]
    public var encoderPresent: Bool
    public var engineInitialized: Bool
    public var initializationError: String?
    public var installedBytes: Int64

    public init(modelFilesPresent: Bool, missingModelFiles: [String] = [], encoderPresent: Bool,
                engineInitialized: Bool, initializationError: String? = nil, installedBytes: Int64 = 0) {
        self.modelFilesPresent = modelFilesPresent
        self.missingModelFiles = missingModelFiles
        self.encoderPresent = encoderPresent
        self.engineInitialized = engineInitialized
        self.initializationError = initializationError
        self.installedBytes = installedBytes
    }
}

public struct DiagnosticFinding: Sendable, Equatable, Identifiable {
    public enum Severity: Int, Sendable, Comparable {
        case ok, info, warning, blocking
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }
    public var id: String
    public var severity: Severity
    public var title: String
    public var detail: String
}

public enum VoiceDiagnostics {
    /// Produces actionable findings for the Voice Diagnostics screen.
    public static func evaluate(engine e: VoiceEngineStatus, conditions c: DeviceConditions,
                                reference: ReferenceAudioReport?, preset: ProcessingPreset,
                                networkAllowed: Bool, thresholds: PowerThresholds = .default) -> [DiagnosticFinding] {
        var f: [DiagnosticFinding] = []
        if !e.modelFilesPresent {
            let detail = e.missingModelFiles.isEmpty ? "The Pocket TTS model is not installed." :
                "Missing: " + e.missingModelFiles.joined(separator: ", ") + "."
            f.append(.init(id: "model", severity: .blocking, title: "Voice model is not installed",
                           detail: detail + (networkAllowed ? " Tap Repair Voice Engine to download it (about 770 MB, once)." :
                                                "Turn on model downloads in Settings ▸ Privacy, then tap Repair Voice Engine.")))
        }
        if !e.encoderPresent {
            f.append(.init(id: "encoder", severity: .blocking, title: "Voice encoder model is missing",
                           detail: "Cloning needs the Mimi voice encoder, which FluidAudio downloads separately. Tap Repair Voice Engine while online so cloning also works in airplane mode later."))
        }
        if let err = e.initializationError {
            f.append(.init(id: "init", severity: .blocking, title: "Model initialization failed",
                           detail: err + " Tap Repair Voice Engine to verify the files and reload the engine."))
        } else if e.modelFilesPresent && e.encoderPresent {
            f.append(.init(id: "ready", severity: .ok, title: e.engineInitialized ? "Voice model is ready" : "Voice model is installed",
                           detail: e.engineInitialized ? "Pocket TTS is loaded and can clone and speak on this iPhone." :
                            "Files are present. The engine loads on first use (a few seconds)."))
        }

        if c.battery == nil {
            f.append(.init(id: "battery", severity: .info, title: "Battery information is unavailable",
                           detail: "iOS did not report a battery level. This does not block voice cloning; ZMF uses conservative settings."))
        }
        let m = PowerPolicy.mode(c, thresholds: thresholds)
        f.append(.init(id: "power", severity: m == .critical ? .warning : .ok, title: "Power mode: \(m.displayName)", detail: m.explanation))
        if c.lowPowerMode {
            f.append(.init(id: "lpm", severity: .info, title: "Low Power Mode is on",
                           detail: "Voice cloning and generation still run in Eco settings (shorter chunks, one job at a time)."))
        }
        switch c.thermal {
        case .critical:
            f.append(.init(id: "thermal", severity: .blocking, title: "Generation paused because of thermal conditions",
                           detail: "The iPhone is too hot. ZMF never bypasses iOS thermal protection; jobs resume when it cools down."))
        case .serious:
            f.append(.init(id: "thermal", severity: .warning, title: "Device is warm",
                           detail: "Long jobs pause; short previews and enrollment still run, slowly."))
        default: break
        }
        if let mem = c.availableMemoryMB, mem < WorkloadKind.voiceCloning.memoryMB {
            f.append(.init(id: "memory", severity: .blocking, title: "Insufficient available memory for this model",
                           detail: "About \(Int(mem)) MB is available; voice enrollment needs about \(Int(WorkloadKind.voiceCloning.memoryMB)) MB. Close other apps and try again."))
        }
        if c.freeStorageMB < thresholds.minFreeStorageMB {
            f.append(.init(id: "storage", severity: .blocking, title: "Storage is almost full",
                           detail: "Free at least \(Int(thresholds.minFreeStorageMB)) MB."))
        } else if !e.modelFilesPresent && c.freeStorageMB < 1_500 {
            f.append(.init(id: "storage", severity: .warning, title: "Not enough storage for the model download",
                           detail: "The voice model needs about 1.5 GB free during installation; \(Int(c.freeStorageMB)) MB is free."))
        }
        if let r = reference {
            if r.speechSeconds < 3 {
                f.append(.init(id: "reference", severity: .warning, title: "Reference recording contains insufficient usable speech",
                               detail: String(format: "Found %.1f s of speech. Record or import at least 5 seconds of natural talking.", r.speechSeconds)))
            } else {
                f.append(.init(id: "reference", severity: r.issues.isEmpty ? .ok : .info, title: "Reference recording checked",
                               detail: r.issues.isEmpty ? "Clean speech detected." : r.issues.map(\.message).joined(separator: " ")))
            }
        }
        return f.sorted { $0.severity > $1.severity }
    }
}
