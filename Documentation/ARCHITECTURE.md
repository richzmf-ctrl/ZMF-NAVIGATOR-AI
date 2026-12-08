# Architecture

```
ZMF-NAVIGATOR-AI/
├── project.yml                 XcodeGen spec (generates ZMFNavigator.xcodeproj)
├── Packages/ZMFCore/           Platform-independent engine (unit tested with swift test)
│   ├── Geo.swift               haversine, bearings, polyline projection
│   ├── Navigation.swift        state machine, RouteTracker (map matching, progress, off-route)
│   ├── Announcements.swift     deterministic spoken prompts, styles, pronunciation
│   ├── CostCalculator.swift    true trip cost, vehicle profiles
│   ├── Travel.swift            10 search modes, fare status labels, ranking, booking links
│   ├── AudioDSP.swift          WAV, resampling, VAD, SNR, clipping, pitch, best-window
│   ├── MusicEngine.swift       procedural composer, MIDI writer, software synth
│   ├── Manuscript.swift        chapters, dialogue attribution, chunking, ZIP/EPUB
│   ├── Productions.swift       podcast planning, script parser, repetition guard, radio, journey scheduler
│   ├── Assistant.swift         J.A.R.V.I.S. command parser, AI resource policy
│   └── FeatureRegistry.swift   feature-status registry shown in the app
├── ZMFNavigator/               iOS app (SwiftUI, Swift Concurrency, @Observable)
│   ├── App/                    entry point, AppModel (dependency container), settings, Info.plist
│   ├── DesignSystem/           theme, glass panels, waveform
│   ├── Storage/                AppFiles, SecureStore (AES-GCM + Keychain), SwiftData models
│   ├── Maps/                   LocationService, SearchService, Explore UI + navigation HUD
│   ├── NavigationEngine/       NavigationSession (MapKit routes → ZMFCore tracker → voice)
│   ├── TravelEngine/           Travel comparison model + UI
│   ├── LocalAI/                Foundation Models wrapper, J.A.R.V.I.S., ResourceMonitor
│   ├── SpeechRecognition/      on-device SFSpeechRecognizer
│   ├── VoiceModels/            VoiceProfile, PocketTTSEngine (FluidAudio), SpeechRenderer
│   ├── VoiceLab/               cloning pipeline + UI, recorder, audio/video import
│   ├── AudioEngine/            AudioCoordinator (session, ducking, Now Playing), ProductionRenderer
│   ├── RadioStudio/ PodcastStudio/ MusicStudio/ AudiobookStudio/
│   ├── Profile/                settings, privacy center, Offline Center, feature status
│   └── PlatformIntegrations/   App Intents / Siri Shortcuts
├── BuildScripts/build_unsigned_ipa.sh
└── .github/workflows/build-ipa.yml
```

## Key rules enforced in code
- **Navigation text is deterministic.** `AnnouncementPlanner.coreText` builds prompts only from
  MapKit step instructions and `SpokenDistance`; styles add a prefix/suffix and are unit-tested
  never to alter the core.
- **Navigation audio wins.** `AudioCoordinator.beginPrompt` pauses spoken content / ducks music;
  `endPrompt` restores it. Custom-voice prompts fall back to the system voice after 4 s.
- **No invented data.** `TravelOption` cannot hold a price with status "unavailable";
  Zero-Budget mode only admits verified $0 options; routing failures never draw a route.
- **Local AI only.** `LocalLanguageModel` wraps `SystemLanguageModel` (on-device) and has no
  remote fallback. Pocket TTS runs through Core ML on device.
- **Consent-gated voices.** `VoiceProfile.allows(usage)` requires active consent, approval and the
  specific usage; `SpeechRenderer` enforces it for every render.
- **One large model at a time.** `ResourceMonitor.run` applies `ResourcePolicy` (thermal, battery,
  memory, navigation state, preset).
