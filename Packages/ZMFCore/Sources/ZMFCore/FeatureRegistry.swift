import Foundation

public enum FeatureStatus: String, Codable, Sendable, CaseIterable {
    case implemented = "Implemented"
    case tested = "Tested"
    case deviceVerificationRequired = "Device verification required"
    case experimental = "Experimental"
    case externalAccessRequired = "External access required"
    case notImplemented = "Not implemented"
}

public struct FeatureEntry: Codable, Sendable, Identifiable, Equatable {
    public var id: String { area + "/" + name }
    public var area: String
    public var name: String
    public var status: FeatureStatus
    public var note: String
}

/// Single source of truth for what v0.1.0 does and does not do. Shown in the app
/// (Profile ▸ Feature Status) and mirrored in Documentation/FEATURE_STATUS.md.
public enum FeatureRegistry {
    public static let version = "0.1.0"

    public static let entries: [FeatureEntry] = [
        // Foundation
        .init(area: "Foundation", name: "Five-tab SwiftUI app, design system, mini player", status: .deviceVerificationRequired, note: "Builds in CI; visual QA on device pending."),
        .init(area: "Foundation", name: "Local storage (SwiftData + encrypted files)", status: .deviceVerificationRequired, note: "AES-GCM with a Keychain key."),
        // Navigation
        .init(area: "Navigation", name: "Navigation state machine", status: .tested, note: "Unit tested in ZMFCore."),
        .init(area: "Navigation", name: "Map matching, route progress, off-route detection", status: .tested, note: "Unit tested with synthetic GPS traces."),
        .init(area: "Navigation", name: "Map rendering, search, routes (Apple MapKit)", status: .externalAccessRequired, note: "MapKit search/routing need internet; not AI."),
        .init(area: "Navigation", name: "Turn-by-turn voice guidance with deterministic prompts", status: .deviceVerificationRequired, note: "Prompt text tested; audio on device pending."),
        .init(area: "Navigation", name: "Automatic rerouting", status: .deviceVerificationRequired, note: "Requires network for a new MapKit route."),
        .init(area: "Navigation", name: "Avoid tolls / highways", status: .externalAccessRequired, note: "MapKit preferences. Avoid ferries: not offered by MapKit."),
        .init(area: "Navigation", name: "Transit routing", status: .externalAccessRequired, note: "MapKit gives transit ETAs only; full transit directions open Apple Maps."),
        .init(area: "Navigation", name: "Multi-stop trips and stop optimization", status: .notImplemented, note: "Planned for 0.2."),
        .init(area: "Navigation", name: "Offline road routing (Valhalla)", status: .notImplemented, note: "Evaluated; no maintained iOS Valhalla binding verified yet. Offline guidance works only on an already-calculated route."),
        .init(area: "Navigation", name: "Downloadable map regions (MapLibre)", status: .notImplemented, note: "Planned for 0.2. Tiles alone would not give offline routing."),
        .init(area: "Navigation", name: "Fallback to Apple Maps", status: .implemented, note: ""),
        // Voice
        .init(area: "Voice Lab", name: "Consent records, recording, audio/video import", status: .deviceVerificationRequired, note: ""),
        .init(area: "Voice Lab", name: "Quality analysis (SNR, clipping, VAD, pitch)", status: .tested, note: "Real measurements, no fictional similarity score."),
        .init(area: "Voice Lab", name: "Natural-speech voice cloning (Pocket TTS via FluidAudio, Core ML)", status: .deviceVerificationRequired, note: "Uses FluidAudio's documented cloneVoice API. Model download ~770 MB once; inference on device."),
        .init(area: "Voice Lab", name: "Apple Personal Voice", status: .deviceVerificationRequired, note: "Uses AVSpeechSynthesizer authorization API; in-app playback only."),
        .init(area: "Voice Lab", name: "Multi-speaker detection", status: .experimental, note: "Pitch-spread heuristic only; user trims manually."),
        .init(area: "Voice Lab", name: "OpenVoice V2 / Qwen3-TTS engines", status: .notImplemented, note: "Not benchmarked yet."),
        // AI
        .init(area: "Local AI", name: "Apple Foundation Models (on-device LLM)", status: .deviceVerificationRequired, note: "iOS 26 + Apple Intelligence enabled. No cloud fallback."),
        .init(area: "Local AI", name: "Downloadable quantized LLM (MLX Swift)", status: .notImplemented, note: "Planned alternative for devices without Apple Intelligence."),
        .init(area: "Local AI", name: "On-device speech recognition", status: .deviceVerificationRequired, note: "SFSpeechRecognizer with requiresOnDeviceRecognition = true."),
        .init(area: "Local AI", name: "J.A.R.V.I.S. structured command parser", status: .tested, note: ""),
        .init(area: "Local AI", name: "AI resource manager (thermal, battery, memory)", status: .tested, note: ""),
        // Entertainment
        .init(area: "Radio", name: "10 default stations, journey scheduler", status: .tested, note: ""),
        .init(area: "Radio", name: "LLM-written segments rendered with host voices", status: .deviceVerificationRequired, note: ""),
        .init(area: "Radio", name: "Interactive call-in", status: .experimental, note: "Push-to-talk question answered by hosts; disabled while driving."),
        .init(area: "Podcast", name: "1–20 speaker podcast generation", status: .deviceVerificationRequired, note: "Script parsing + repetition guard tested."),
        .init(area: "Music", name: "Procedural composer, MIDI export, software synth, WAV export", status: .tested, note: ""),
        .init(area: "Music", name: "Neural music / singing synthesis", status: .notImplemented, note: "No singing engine shipped; speech TTS is not used as singing."),
        .init(area: "Audiobook", name: "TXT/Markdown/EPUB (no DRM)/PDF import, chapters, dialogue", status: .tested, note: "PDF via PDFKit on device."),
        .init(area: "Audiobook", name: "Multi-voice chapter rendering, WAV export", status: .deviceVerificationRequired, note: "M4B export not implemented."),
        .init(area: "Audiobook", name: "Mode 05 — Interactive story", status: .notImplemented, note: "Planned."),
        .init(area: "Audiobook", name: "OCR for scanned PDFs", status: .notImplemented, note: ""),
        // Journey + adventures
        .init(area: "Journey", name: "Journey-length radio program, re-fit to ETA", status: .deviceVerificationRequired, note: "Scheduler unit tested."),
        .init(area: "Journey", name: "Navigation prompts interrupt and restore entertainment", status: .deviceVerificationRequired, note: "Spoken content pauses, music ducks."),
        .init(area: "Adventures", name: "Nearby discovery (parks, beaches, museums, fuel, EV, restrooms)", status: .externalAccessRequired, note: "Real MapKit places only; opening hours not verified."),
        .init(area: "Adventures", name: "Generated multi-day itineraries and saved collections", status: .notImplemented, note: "Planned."),
        // Travel
        .init(area: "Travel", name: "10 search modes, fare status labels, ranking", status: .tested, note: ""),
        .init(area: "Travel", name: "True travel cost calculator, vehicle profiles", status: .tested, note: ""),
        .init(area: "Travel", name: "Live fares", status: .notImplemented, note: "No authorized fare API configured; app shows booking links and 'Price unavailable'."),
        .init(area: "Travel", name: "Booking search links", status: .externalAccessRequired, note: ""),
        // Platform
        .init(area: "Platform", name: "Background audio, Now Playing, lock-screen controls", status: .deviceVerificationRequired, note: ""),
        .init(area: "Platform", name: "App Intents / Siri Shortcuts", status: .deviceVerificationRequired, note: ""),
        .init(area: "Platform", name: "Live Activities, widgets", status: .notImplemented, note: "Needs a widget extension target; planned."),
        .init(area: "Platform", name: "CarPlay", status: .notImplemented, note: "Requires Apple CarPlay navigation entitlement."),
        .init(area: "Privacy", name: "Biometric lock, delete-all, export, network switch", status: .deviceVerificationRequired, note: ""),
        .init(area: "Build", name: "Unsigned IPA via GitHub Actions", status: .externalAccessRequired, note: "Built on a GitHub-hosted macOS runner; sign with your own certificate."),
    ]
}
