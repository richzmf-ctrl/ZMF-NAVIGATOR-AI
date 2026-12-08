# Installing ZMF Navigator AI (unsigned IPA → your iPhone)

ZMF Navigator is built for free on GitHub's hosted macOS runners. The workflow
produces an **unsigned** `ZMFNavigator-unsigned.ipa`. iOS only installs signed apps,
so you sign it yourself. No signing certificate or password is ever stored in this
repository or in GitHub Actions.

## 1. Get the IPA

**Option A — GitHub Actions artifact (every push)**
1. Open the repository on GitHub → **Actions** → **Build unsigned IPA**.
2. Open the latest green run → **Artifacts** → download `ZMFNavigator-unsigned-ipa`
   (GitHub wraps it in a `.zip`; unzip it to get the `.ipa`).

**Option B — GitHub Release (tags)**
Push a tag such as `v0.1.0`; the workflow attaches the IPA to a Release, which is
easier to download directly on an iPhone.

```bash
git tag v0.1.0 && git push origin v0.1.0
```

GitHub-hosted macOS runners are free for public repositories. For a private
repository they consume your included Actions minutes (macOS minutes count 10×).

## 2. Sign and install with Signulous

1. In Signulous, open **My Apps → Upload app** and choose the `.ipa`.
2. Keep the bundle identifier `com.zmfstudios.navigator` (or let Signulous rename it).
3. Sign and install. Trust the developer profile in
   **Settings → General → VPN & Device Management** if iOS asks.

Other legitimate options: Sideloadly or AltStore with your own Apple ID, or Xcode
with a paid Apple Developer account (`BuildScripts/build_unsigned_ipa.sh`, then sign).

### Capabilities to expect after re-signing
| Capability | Needs entitlement? | Notes |
|---|---|---|
| Background audio / location | No (Info.plist background modes) | Included |
| Siri Shortcuts / App Intents | No | Included |
| Apple Intelligence (Foundation Models) | No | iOS 26 + Apple Intelligence enabled |
| CarPlay navigation | **Yes** (Apple-granted) | Not included |
| Increased memory limit | Optional entitlement | Not requested; Pocket TTS runs without it |

## 3. First launch checklist (iPhone 16 Pro)
1. Allow Location (While Using). During navigation iOS may offer "Always".
2. Profile ▸ Offline Center ▸ **Download model** to install Pocket TTS (~770 MB, once).
3. Settings ▸ Apple Intelligence & Siri ▸ turn on Apple Intelligence for local AI writing.
4. Studio ▸ Voice Lab ▸ create your voice, then Profile ▸ Navigation voice.

## Building locally on a Mac
```bash
brew install xcodegen
./BuildScripts/build_unsigned_ipa.sh        # → build/ZMFNavigator-unsigned.ipa
cd Packages/ZMFCore && swift test           # engine unit tests
```
To run on your own device from Xcode: `xcodegen generate`, open
`ZMFNavigator.xcodeproj`, choose your team under Signing & Capabilities, Run.
