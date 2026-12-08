import Foundation
import AVFoundation
import MediaPlayer
import Observation
import UIKit

struct PlaybackItem: Identifiable, Equatable {
    var id = UUID()
    var title: String
    var subtitle: String
    var url: URL
    var artworkSymbol: String = "waveform"
    /// Shown on the lock screen and in the player for AI-generated content.
    var isAIGenerated: Bool = true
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
    private(set) var isPromptActive = false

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
        queue = items
        advance()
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

    func skip() { advance() }

    func stop() {
        player?.stop()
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

    private func advance() {
        player?.stop()
        guard !queue.isEmpty else {
            player = nil; current = nil; isPlaying = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let item = queue.removeFirst()
        do {
            activate()
            let p = try AVAudioPlayer(contentsOf: item.url)
            p.delegate = self
            p.enableRate = true
            p.rate = playbackRate
            p.prepareToPlay()
            player = p
            current = item
            duration = p.duration
            if !isPromptActive { p.play(); isPlaying = true } else { resumeAfterPrompt = true }
            updateNowPlaying()
        } catch {
            current = nil
            advance()
        }
    }

    private func tick() {
        if let p = player {
            progress = p.duration > 0 ? p.currentTime / p.duration : 0
        }
        if let end = sleepTimerEnd, Date() >= end {
            sleepTimerEnd = nil
            player?.pause()
            isPlaying = false
            updateNowPlaying()
        }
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
            if current?.artworkSymbol == "music.note" { p.setVolume(0.15, fadeDuration: 0.25) }
            else { p.pause(); resumeAfterPrompt = true }
        }
    }

    private func endPrompt() {
        isPromptActive = false
        promptPlayer = nil
        if let p = player {
            p.setVolume(1.0, fadeDuration: 0.4)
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
        if let img = UIImage(systemName: item.artworkSymbol, withConfiguration: cfg)?.withTintColor(.systemCyan, renderingMode: .alwaysOriginal) {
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
