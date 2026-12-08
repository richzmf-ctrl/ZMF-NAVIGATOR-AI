# ZMF NAVIGATOR AI — v0.1.0 "The Journey Begins"

Native iOS navigation, travel intelligence and personal AI entertainment — with **local AI only**.
Founder & owner: Zachary Froelicher · ZMF Studios · Bundle ID `com.zmfstudios.navigator`

- **No AI data centers.** Writing uses Apple's *on-device* Foundation Model; voice cloning and
  speech use Kyutai Pocket TTS running on the iPhone through Core ML (FluidAudio). No cloud AI,
  no API keys, no accounts, no subscriptions, no ads, no credits.
- **Free IPA builds.** GitHub Actions builds an unsigned `.ipa` on a free GitHub-hosted macOS
  runner on every push. Sign it with Signulous (or Sideloadly/AltStore) and install.

## Get the app
1. GitHub → **Actions** → *Build unsigned IPA* → latest green run → download the
   `ZMFNavigator-unsigned-ipa` artifact (or push a `v*` tag to get a Release with the IPA).
2. Sign & install with Signulous — see [Documentation/INSTALL_AND_SIGNING.md](Documentation/INSTALL_AND_SIGNING.md).
3. On first launch: allow Location, download the voice model in Profile ▸ Offline Center,
   enable Apple Intelligence in iOS Settings.

Requirements: iOS 18+ (local AI writing needs iOS 26 with Apple Intelligence; iPhone 16 Pro supported).

## What's inside
| Tab | Highlights |
|---|---|
| **Explore** | MapKit map (2D/3D), search incl. `lat, lon`, saved Home/Work/favorites/recents, route alternatives, avoid tolls/highways, turn-by-turn with deterministic voice prompts in any authorized voice, map-matching, off-route detection + rerouting, GPS-loss handling, Apple Maps fallback, nearby discovery |
| **Travel** | 10 search modes, true-cost calculator (gas/hybrid/EV profiles), fare-status labels, official booking links, user estimates — never invented fares |
| **Radio** | 10 default stations + unlimited custom ones, LLM-written segments voiced by hosts, procedural music, journey-length programs, call-in |
| **Studio** | J.A.R.V.I.S. co-pilot, Voice Lab (natural-speech cloning with consent), Podcast Studio (1–20 speakers), Music Studio (WAV + MIDI), Audiobook Studio (TXT/MD/EPUB/PDF, full cast) |
| **Profile** | navigation voice & style, processing presets, privacy (Face ID lock, network switch, export, delete-all), Offline Center, feature status |

## Repository
- `Packages/ZMFCore` — engine logic, unit tested (`swift test`)
- `ZMFNavigator/` — SwiftUI app · `project.yml` — XcodeGen spec
- `BuildScripts/build_unsigned_ipa.sh` · `.github/workflows/build-ipa.yml`
- `Documentation/` — [Feature status](Documentation/FEATURE_STATUS.md) ·
  [Known limitations](Documentation/KNOWN_LIMITATIONS.md) · [Test results](Documentation/TEST_RESULTS.md) ·
  [Architecture](Documentation/ARCHITECTURE.md) · [Licenses](Documentation/THIRD_PARTY_LICENSES.md)

Generated audio is labeled AI-generated. Voices may only be cloned with the owner's explicit consent.
