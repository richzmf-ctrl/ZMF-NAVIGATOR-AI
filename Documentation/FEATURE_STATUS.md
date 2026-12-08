# Feature status registry — v0.1.0

Generated from `Packages/ZMFCore/Sources/ZMFCore/FeatureRegistry.swift` (also shown in the app under Profile ▸ Feature status).

| Area | Feature | Status | Note |
|---|---|---|---|
| Foundation | Five-tab SwiftUI app, design system, mini player | Device verification required | Builds in CI; visual QA on device pending. |
| Foundation | Local storage (SwiftData + encrypted files) | Device verification required | AES-GCM with a Keychain key. |
| Navigation | Navigation state machine | Tested | Unit tested in ZMFCore. |
| Navigation | Map matching, route progress, off-route detection | Tested | Unit tested with synthetic GPS traces. |
| Navigation | Map rendering, search, routes (Apple MapKit) | External access required | MapKit search/routing need internet; not AI. |
| Navigation | Turn-by-turn voice guidance with deterministic prompts | Device verification required | Prompt text tested; audio on device pending. |
| Navigation | Automatic rerouting | Device verification required | Requires network for a new MapKit route. |
| Navigation | Avoid tolls / highways | External access required | MapKit preferences. Avoid ferries: not offered by MapKit. |
| Navigation | Transit routing | External access required | MapKit gives transit ETAs only; full transit directions open Apple Maps. |
| Navigation | Multi-stop trips and stop optimization | Not implemented | Planned for 0.2. |
| Navigation | Offline road routing (Valhalla) | Not implemented | Evaluated; no maintained iOS Valhalla binding verified yet. Offline guidance works only on an already-calculated route. |
| Navigation | Downloadable map regions (MapLibre) | Not implemented | Planned for 0.2. Tiles alone would not give offline routing. |
| Navigation | Fallback to Apple Maps | Implemented |  |
| Voice Lab | Consent records, recording, audio/video import | Device verification required |  |
| Voice Lab | Quality analysis (SNR, clipping, VAD, pitch) | Tested | Real measurements, no fictional similarity score. |
| Voice Lab | Natural-speech voice cloning (Pocket TTS via FluidAudio, Core ML) | Device verification required | Uses FluidAudio's documented cloneVoice API. Model download ~770 MB once; inference on device. |
| Voice Lab | Apple Personal Voice | Device verification required | Uses AVSpeechSynthesizer authorization API; in-app playback only. |
| Voice Lab | Multi-speaker detection | Experimental | Pitch-spread heuristic only; user trims manually. |
| Voice Lab | OpenVoice V2 / Qwen3-TTS engines | Not implemented | Not benchmarked yet. |
| Local AI | Apple Foundation Models (on-device LLM) | Device verification required | iOS 26 + Apple Intelligence enabled. No cloud fallback. |
| Local AI | Downloadable quantized LLM (MLX Swift) | Not implemented | Planned alternative for devices without Apple Intelligence. |
| Local AI | On-device speech recognition | Device verification required | SFSpeechRecognizer with requiresOnDeviceRecognition = true. |
| Local AI | J.A.R.V.I.S. structured command parser | Tested |  |
| Local AI | AI resource manager (thermal, battery, memory) | Tested |  |
| Radio | 10 default stations, journey scheduler | Tested |  |
| Radio | LLM-written segments rendered with host voices | Device verification required |  |
| Radio | Interactive call-in | Experimental | Push-to-talk question answered by hosts; disabled while driving. |
| Podcast | 1–20 speaker podcast generation | Device verification required | Script parsing + repetition guard tested. |
| Music | Procedural composer, MIDI export, software synth, WAV export | Tested |  |
| Music | Neural music / singing synthesis | Not implemented | No singing engine shipped; speech TTS is not used as singing. |
| Audiobook | TXT/Markdown/EPUB (no DRM)/PDF import, chapters, dialogue | Tested | PDF via PDFKit on device. |
| Audiobook | Multi-voice chapter rendering, WAV export | Device verification required | M4B export not implemented. |
| Audiobook | Mode 05 — Interactive story | Not implemented | Planned. |
| Audiobook | OCR for scanned PDFs | Not implemented |  |
| Journey | Journey-length radio program, re-fit to ETA | Device verification required | Scheduler unit tested. |
| Journey | Navigation prompts interrupt and restore entertainment | Device verification required | Spoken content pauses, music ducks. |
| Adventures | Nearby discovery (parks, beaches, museums, fuel, EV, restrooms) | External access required | Real MapKit places only; opening hours not verified. |
| Adventures | Generated multi-day itineraries and saved collections | Not implemented | Planned. |
| Travel | 10 search modes, fare status labels, ranking | Tested |  |
| Travel | True travel cost calculator, vehicle profiles | Tested |  |
| Travel | Live fares | Not implemented | No authorized fare API configured; app shows booking links and 'Price unavailable'. |
| Travel | Booking search links | External access required |  |
| Platform | Background audio, Now Playing, lock-screen controls | Device verification required |  |
| Platform | App Intents / Siri Shortcuts | Device verification required |  |
| Platform | Live Activities, widgets | Not implemented | Needs a widget extension target; planned. |
| Platform | CarPlay | Not implemented | Requires Apple CarPlay navigation entitlement. |
| Privacy | Biometric lock, delete-all, export, network switch | Device verification required |  |
| Build | Unsigned IPA via GitHub Actions | External access required | Built on a GitHub-hosted macOS runner; sign with your own certificate. |

**Status meanings:** *Tested* = covered by passing ZMFCore unit tests on the CI macOS runner. *Device verification required* = compiled into the IPA but not yet exercised on an iPhone. *External access required* = depends on Apple Maps / internet. *Not implemented* = not in this build.
