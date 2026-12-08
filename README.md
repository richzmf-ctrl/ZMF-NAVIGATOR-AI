# ZMF-NAVIGATOR-AI — VoiceStudio offline iOS build

This repo holds a copy of [VoiceStudio](https://github.com/VoiceStudio-Labs/VoiceStudio)
(AGPL-3.0, upstream commit `aee7183`) in `voicestudio/`, plus a GitHub Actions workflow
that builds a **fully offline iPhone/iPad IPA**: every AI model is baked into the app, so
once it is installed it needs no computer, no pairing and no internet connection.

## Get the IPA

1. Open **Actions → Build offline iOS IPA**.
2. Click **Run workflow**. Choose which models to bake in:
   - `all` (default, ~3.7 GB IPA): speech, voice cloning (OmniVoice, ZipVoice, Pocket),
     dictation, transcription, translation and dubbing.
   - `core` (~0.6 GB): Kokoro/Kitten speech, Whisper transcription, Zipformer dictation,
     ZipVoice cloning. Dubbing and OmniVoice cloning are left out.
   - or a comma-separated list of ids from `voicestudio/mobile/contract/models.json`.
3. When the run finishes (~1–2 h the first time, faster later because the native libraries
   are cached), download the `VoiceStudio-offline-unsigned-ipa` artifact and unzip it.
4. Sideload `VoiceStudio-offline-unsigned.ipa` with your Apple ID, using a tool such as
   Sideloadly, AltStore or SideStore. The tool signs the app during install.

Requires iOS/iPadOS 17+. The large models (OmniVoice, Qwen) need a device with enough RAM
(roughly 6 GB+). Some models show their licence once on first use; accepting it works offline.

## What changed from upstream

- `voicestudio/mobile/ios/VoiceStudioKit/Sources/VoiceStudioKit/Local/ModelStore.swift`:
  models found in `VoiceStudio.app/BundledModels/<id>/` count as installed. They load from
  the app bundle, are never downloaded and can't be deleted.
- `offline-ios/bundle_models.py`: downloads the pinned model files at build time and checks
  each one's size and SHA-256.
- `.github/workflows/build-offline-ipa.yml`: builds the native runtimes, the unsigned app and the IPA.

The licence is AGPL-3.0 (see `voicestudio/LICENSE`). Model licences are listed in
`voicestudio/mobile/contract/models.json`. Several models are non-commercial.
