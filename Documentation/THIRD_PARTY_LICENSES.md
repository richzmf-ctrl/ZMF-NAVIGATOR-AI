# Third-party license inventory

| Component | Version | License | How it's used |
|---|---|---|---|
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | 0.18.6 (pinned, exact) | Apache-2.0 | Swift package: Pocket TTS runtime, voice cloning, WAV I/O (Core ML) |
| NemoTextProcessing xcframework (FluidAudio dependency) | 0.3.4 | Apache-2.0 | Text normalization, linked by FluidAudio |
| Kyutai Pocket TTS weights ([kyutai/pocket-tts](https://huggingface.co/kyutai/pocket-tts)), Core ML conversion [FluidInference/pocket-tts-coreml](https://huggingface.co/FluidInference/pocket-tts-coreml) | english pack | CC-BY-4.0 (attribution: Kyutai Labs) | Downloaded at runtime into the app sandbox; not bundled in the IPA |
| Apple frameworks (SwiftUI, MapKit, AVFoundation, Speech, FoundationModels, CryptoKit, SwiftData, AppIntents, PDFKit, Compression) | iOS SDK | Apple SDK agreement | System frameworks |
| Apple Maps data | — | Apple Maps terms | Rendered through MapKit |

Not used: no analytics SDKs, no ad SDKs, no cloud AI SDKs.
