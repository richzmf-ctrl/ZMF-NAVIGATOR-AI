import Foundation
import AVFoundation
import MediaPlayer
import Observation
import UIKit
import SwiftUI

enum PlaybackKind: String, Equatable {
    /// Speech-led content: pauses for navigation prompts so no words are missed.
    case spoken
    /// Music: ducks under navigation prompts.
    case music
    /// ASMR / sleep audio: ducks and never auto-resumes loudly.
    case sleep
}

enum RepeatMode: String, CaseIterable, Identifiable {
    case off, all, one
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

struct PlaybackItem: Identifiable, Equatable {
    var id = UUID()
    var title: String
    var subtitle: String
    var url: URL
    var artworkSymbol: String = "waveform"
    /// Shown on the lock screen and in the player for AI-generated content.
    var isAIGenerated: Bool = true
    var kind: PlaybackKind = .spoken
    /// Album artwork image file, if any.
    var artworkFile: URL?
    /// Library track id, for play counts and favorites.
    var trackID: UUID?
}

/// Owns the audio session and the entertainment queue. Navigation prompts always
/// take priority: the program is ducked (or paused for spoken word) while a prompt
/// plays and restored afterwards.
@MainActor
@Observable
final class AudioCoordinator: NSObject {
    private(set) var queue: [PlaybackItem] = []
    private(set) var current: PlaybackItem?
    private(set) var isPlaying = false
    private(set) var progress: Double = 0
    private(set) var duration: Double = 0
    var playbackRate: Float = 1.0 { didSet { player?.rate = playbackRate; player?.enableRate = true } }
    var sleepTimerEnd: Date?
    /// Seconds of gradual fade before the sleep timer stops playback.
    var sleepFadeSeconds: Double = 30
    private(set) var isPromptActive = false
    var shuffle = false
    var repeatMode: RepeatMode = .off
    /// Seconds of overlap between consecutive music tracks (0 = off).
    var crossfadeSeconds: Double = 0
    private(set) var history: [PlaybackItem] = []
    @ObservationIgnored var onItemStarted: ((PlaybackItem) -> Void)?
    @ObservationIgnored private var fadingPlayer: AVAudioPlayer?
    @ObservationIgnored private var userVolume: Float = 1

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var promptPlayer: AVAudioPlayer?
    @ObservationIgnored private let promptSynth = AVSpeechSynthesizer()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var resumeAfterPrompt = false
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var promptCompletion: (() -> Void)?

    override init() {
        super.init()
        promptSynth.delegate = self
        configureSession()
        configureRemoteCommands()
        NotificationCenter.default.addObserver(self, selector: #selector(handleInterruption(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleRouteChange(_:)),
                                               name: AVAudioSession.routeChangeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func configureSession() {
        let s = AVAudioSession.sharedInstance()
        // .spokenAudio lets other apps' spoken audio pause; Bluetooth A2DP and AirPlay allowed.
        try? s.setCategory(.playback, mode: .spokenAudio, options: [.allowBluetoothA2DP, .allowAirPlay])
    }

    private func activate() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: Queue

    func play(_ items: [PlaybackItem]) {
        if let c = current { history.append(c) }
        current = nil
        queue = items
        advance(recordHistory: false)
    }

    func enqueue(_ item: PlaybackItem) {
        queue.append(item)
        if current == nil { advance() }
    }

    func clearQueue() { queue.removeAll() }

    func togglePlayPause() {
        guard let player else { if current == nil { advance() }; return }
        if player.isPlaying { player.pause(); isPlaying = false } else { activate(); player.play(); isPlaying = true }
        updateNowPlaying()
    }

    func skip() { advance(userInitiated: true) }

    /// Restarts the current item, or goes back to the previous one near its start.
    func previous() {
        if let p = player, p.currentTime > 3 { p.currentTime = 0; updateNowPlaying(); return }
        guard let last = history.popLast() else { player?.currentTime = 0; return }
        if let c = current { queue.insert(c, at: 0) }
        queue.insert(last, at: 0)
        advance(userInitiated: true, recordHistory: false)
    }

    func removeFromQueue(at offsets: IndexSet) { queue.remove(atOffsets: offsets) }
    func moveInQueue(from: IndexSet, to: Int) { queue.move(fromOffsets: from, toOffset: to) }
    func playNext(_ item: PlaybackItem) {
        queue.insert(item, at: 0)
        if current == nil { advance() }
    }

    func stop() {
        player?.stop()
        fadingPlayer?.stop()
        fadingPlayer = nil
        player = nil
        current = nil
        isPlaying = false
        queue.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func seek(to fraction: Double) {
        guard let player else { return }
        player.currentTime = max(0, min(1, fraction)) * player.duration
        updateNowPlaying()
    }

    /// - Parameters:
    ///   - userInitiated: skip/previous (repeat-one does not hold the track).
    ///   - crossfade: start the next track while the current one fades out.
    private func advance(userInitiated: Bool = false, recordHistory: Bool = true, crossfade: Bool = false) {
        if let c = current {
            if repeatMode == .one && !userInitiated { queue.insert(c, at: 0) }
            else if repeatMode == .all { queue.append(c) }
            if recordHistory { history.append(c); if history.count > 100 { history.removeFirst() } }
        }
        if crossfade, let old = player {
            fadingPlayer = old
            old.setVolume(0, fadeDuration: crossfadeSeconds)
            let fading = old
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(self?.crossfadeSeconds ?? 0))
                fading.stop()
                if self?.fadingPlayer === fading { self?.fadingPlayer = nil }
            }
        } else {
            player?.stop()
        }
        guard !queue.isEmpty else {
            player = nil; current = nil; isPlaying = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let index = shuffle && queue.count > 1 && repeatMode != .one ? Int.random(in: 0..<queue.count) : 0
        let item = queue.remove(at: index)
        do {
            activate()
            configureMode(for: item.kind)
            let p = try AVAudioPlayer(contentsOf: item.url)
            p.delegate = self
            p.enableRate = true
            p.rate = item.kind == .music ? 1 : playbackRate
            p.prepareToPlay()
            if crossfade { p.volume = 0 }
            player = p
            current = item
            duration = p.duration
            if !isPromptActive { p.play(); isPlaying = true } else { resumeAfterPrompt = true }
            if crossfade { p.setVolume(userVolume, fadeDuration: crossfadeSeconds) } else { p.volume = userVolume }
            onItemStarted?(item)
            updateNowPlaying()
        } catch {
            current = nil
            advance(recordHistory: false)
        }
    }

    private func configureMode(for kind: PlaybackKind) {
        let s = AVAudioSession.sharedInstance()
        let mode: AVAudioSession.Mode = kind == .spoken ? .spokenAudio : .default
        if s.mode != mode { try? s.setCategory(.playback, mode: mode, options: [.allowBluetoothA2DP, .allowAirPlay]) }
    }

    private func tick() {
        if let p = player {
            progress = p.duration > 0 ? p.currentTime / p.duration : 0
            // Crossfade into the next music track.
            if crossfadeSeconds > 0, current?.kind == .music, p.isPlaying, repeatMode != .one, !queue.isEmpty,
               p.duration > crossfadeSeconds * 3, p.duration - p.currentTime <= crossfadeSeconds {
                advance(crossfade: true)
            }
        }
        if let end = sleepTimerEnd {
            let remaining = end.timeIntervalSinceNow
            if remaining <= 0 {
                sleepTimerEnd = nil
                player?.pause()
                player?.volume = userVolume
                isPlaying = false
                updateNowPlaying()
            } else if remaining < sleepFadeSeconds, let p = player, !isPromptActive {
                // Gradual fade-out toward the end of the sleep timer.
                p.volume = userVolume * Float(max(0, remaining / sleepFadeSeconds))
            }
        }
    }

    /// Output level for the program (0…1); the system volume stays under the user's control.
    func setVolume(_ v: Float) {
        userVolume = max(0, min(1, v))
        player?.volume = userVolume
    }

    // MARK: Navigation prompts (highest priority)

    /// Plays a rendered prompt file, ducking the program.
    func playPrompt(url: URL, volume: Float, completion: (() -> Void)? = nil) {
        beginPrompt()
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.volume = volume
            p.delegate = self
            promptPlayer = p
            promptCompletion = completion
            p.play()
        } catch {
            endPrompt()
            completion?()
        }
    }

    /// Speaks a prompt immediately with a system / Personal Voice (lowest latency).
    func speakPrompt(_ text: String, voiceIdentifier: String?, rate: Double, volume: Float) {
        beginPrompt()
        let u = AVSpeechUtterance(string: text)
        if let id = voiceIdentifier, let v = AVSpeechSynthesisVoice(identifier: id) { u.voice = v }
        else { u.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode()) }
        u.rate = AVSpeechUtteranceMinimumSpeechRate + (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate) * Float(rate)
        u.volume = volume
        u.prefersAssistiveTechnologySettings = false
        promptSynth.speak(u)
    }

    private func beginPrompt() {
        activate()
        isPromptActive = true
        if let p = player, p.isPlaying {
            // Spoken-word content pauses so no words are missed; music only ducks.
            if current?.kind == .music || current?.kind == .sleep || current?.artworkSymbol == "music.note" { p.setVolume(0.15, fadeDuration: 0.25) }
            else { p.pause(); resumeAfterPrompt = true }
        }
    }

    private func endPrompt() {
        isPromptActive = false
        promptPlayer = nil
        if let p = player {
            p.setVolume(userVolume, fadeDuration: 0.4)
            if resumeAfterPrompt { p.play(); isPlaying = true }
        }
        resumeAfterPrompt = false
        let done = promptCompletion
        promptCompletion = nil
        done?()
    }

    // MARK: System integration

    @objc nonisolated private func handleInterruption(_ n: Notification) {
        guard let info = n.userInfo, let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        Task { @MainActor in
            switch type {
            case .began:
                self.resumeAfterInterruption = self.isPlaying
                self.isPlaying = false
            case .ended:
                let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                if AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume), self.resumeAfterInterruption {
                    self.activate()
                    self.player?.play()
                    self.isPlaying = self.player != nil
                }
                self.resumeAfterInterruption = false
            @unknown default: break
            }
        }
    }

    @objc nonisolated private func handleRouteChange(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        // Headphones / Bluetooth disconnected: pause like other iOS apps do.
        Task { @MainActor in
            self.player?.pause()
            self.isPlaying = false
            self.updateNowPlaying()
        }
    }

    private func configureRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPauseIf(playing: false) }
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPauseIf(playing: true) }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip() }
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = e.positionTime
            Task { @MainActor in
                guard let self, let p = self.player, p.duration > 0 else { return }
                self.seek(to: time / p.duration)
            }
            return .success
        }
    }

    private func togglePlayPauseIf(playing: Bool) {
        if (player?.isPlaying ?? false) == playing { togglePlayPause() }
    }

    private func updateNowPlaying() {
        guard let item = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.isAIGenerated ? "\(item.subtitle) · AI-generated" : item.subtitle,
            MPMediaItemPropertyPlaybackDuration: player?.duration ?? 0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player?.currentTime ?? 0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0,
        ]
        let cfg = UIImage.SymbolConfiguration(pointSize: 300, weight: .bold)
        if let f = item.artworkFile, let data = try? Data(contentsOf: f), let art = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: art.size) { _ in art }
        } else if let img = UIImage(systemName: item.artworkSymbol, withConfiguration: cfg)?.withTintColor(.systemCyan, renderingMode: .alwaysOriginal) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension AudioCoordinator: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if p === self.promptPlayer { self.endPrompt() } else if p === self.player { self.advance() }
        }
    }
}

extension AudioCoordinator: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if !self.promptSynth.isSpeaking { self.endPrompt() } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.endPrompt() }
    }
}
