# Known limitations — v0.1.0

Honest list of what this build does **not** do, and why.

## Navigation
- **Routing uses Apple MapKit (online).** New routes, search and traffic need internet.
  Guidance continues on an already-calculated route when offline, and the app says it is offline.
- **No offline road routing or downloadable map regions yet.** Valhalla was evaluated; no maintained,
  verified iOS binding was integrated in this version. Visual tiles alone are not offline navigation.
- **Avoid ferries** is not offered by MapKit. Avoid tolls / highways are.
- **Transit**: MapKit gives ETAs only; full transit directions open Apple Maps.
- **Cycling**: estimated from the walking route at 12 mph and labeled as an estimate.
- **Multi-stop trips / stop optimization**: not implemented.
- **Accessibility-aware routing**: not available from MapKit.

## Local AI
- **Language model**: Apple's on-device Foundation Model only (iOS 26, Apple Intelligence on).
  On other devices AI writing features show "unavailable" — there is no cloud fallback by design.
  A downloadable quantized model (MLX Swift) is planned.
- The on-device model has a ~4K-token context window, so podcasts are written section by section.
- **Voice cloning** uses Kyutai Pocket TTS through FluidAudio. It conditions on ≤10 s of reference
  audio; longer recordings help pick the cleanest segment but do not "train" a better model.
  English language pack only in this build. Quality on device must be verified (see TEST_RESULTS.md).
- **Multi-speaker detection** is a pitch-spread heuristic; trimming is manual.
- OpenVoice V2 / Qwen3-TTS engines were not benchmarked and are not included.
- Generation happens while the app is active/playing audio; iOS can suspend it. Finished
  segments are kept and rendering resumes from cached lines.

## Entertainment
- Music is procedural (music theory + a built-in software synthesizer). No neural music model,
  no singing synthesis. It is not comparable to Suno-class generators.
- Radio "Newsroom" does not fetch news; it only reads facts you provide.
- Audiobook export is WAV; M4B with chapter metadata is not implemented. No OCR for scanned PDFs.
- Interactive story mode (Audiobook Mode 05) is not implemented.

## Travel
- **No live fares.** No authorized fare API is configured. Paid options show "Price unavailable"
  with a link to the official site, plus optional user-entered estimates (labeled as such).
- Amtrak / Greyhound / FlixBus links open the official homepage (their search pages don't
  accept documented prefilled queries).

## Platform
- No Live Activities / widgets yet (requires a widget extension target).
- No CarPlay (requires Apple's CarPlay navigation entitlement).
- The IPA is unsigned; signing and device installation are done by the user.
