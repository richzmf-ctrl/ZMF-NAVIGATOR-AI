# Test results — v0.1.0

Environment: GitHub-hosted `macos-26` runner, newest installed Xcode. Commit `c3ddef4`.

## Automated
| Check | Result |
|---|---|
| ZMFCore unit tests (`swift test`) | **Passed: 39 tests, 0 failures** |
| Native app build (`xcodebuild`, Release, iphoneos, unsigned) | **Passed** |
| Unsigned IPA packaged (`build/ZMFNavigator-unsigned.ipa`) | **Passed** (uploaded as workflow artifact) |

## Acceptance tests from the assignment
| # | Test | Status |
|---|---|---|
| 01 | Import natural-speech recording → new sentence generated locally | **Not executed** — requires an iPhone (Core ML model download + on-device inference). Pipeline compiles; audio analysis is unit tested. |
| 02 | Two voice profiles take turns in a podcast | **Not executed** — device + Apple Intelligence required. Script parsing / repetition guard unit tested. |
| 03 | Real route + accurate prompts in a cloned voice | **Partially** — prompt text, map matching, off-route logic unit tested; on-road test not executed. |
| 04 | Offline speech after models installed | **Not executed** — device required. |
| 05 | Import a book → audiobook chapter | **Partially** — EPUB/TXT parsing, chapters, dialogue attribution unit tested; audio render needs device. |
| 06 | Original instrumental from music engine | **Passed (unit)** — composer, MIDI writer and synth render tested; listening test on device pending. |
| 07 | Driving cost vs transport results, no invented fares | **Passed (unit)** — cost math, ranking, "unavailable price can't carry a value", Zero-Budget filter. |
| 08 | Navigation prompt interrupts radio and resumes | **Not executed** — device required. |
| 09 | Delete voice profile removes its data | **Not executed on device** — implementation removes profile folder, speech cache and index entry. |
| 10 | Build in a supported Xcode environment | **Passed** (CI). |

No result above claims a device installation; none has been performed yet.
