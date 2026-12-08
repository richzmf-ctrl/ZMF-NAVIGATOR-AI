import Foundation
import AVFoundation
import Observation

enum AudioImportError: LocalizedError {
    case noAudioTrack, readFailed(String)
    var errorDescription: String? {
        switch self {
        case .noAudioTrack: return "This file has no audio track."
        case .readFailed(let m): return "Couldn't read audio: \(m)"
        }
    }
}

/// Decodes any AVFoundation-readable audio or video file (WAV, MP3, M4A, AIFF, CAF,
/// MOV, MP4…) to mono float PCM at the requested rate. For video, the audio track is
/// extracted; the picture is never read.
enum AudioImporter {
    static func loadMono(url: URL, sampleRate: Int, maxSeconds: Double = 600) async throws -> [Float] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw AudioImportError.noAudioTrack }
        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw AudioImportError.readFailed("unsupported format") }
        reader.add(output)
        guard reader.startReading() else { throw AudioImportError.readFailed(reader.error?.localizedDescription ?? "unknown") }
        var samples: [Float] = []
        let limit = Int(maxSeconds * Double(sampleRate))
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { raw in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
            }
            samples.append(contentsOf: chunk)
            if samples.count >= limit { reader.cancelReading(); break }
        }
        if reader.status == .failed { throw AudioImportError.readFailed(reader.error?.localizedDescription ?? "unknown") }
        return Array(samples.prefix(limit))
    }
}

/// Simple microphone recorder for voice samples (48 kHz mono AAC, kept in a temp file
/// until the user approves the profile; then encrypted into the profile folder).
@MainActor
@Observable
final class VoiceRecorder: NSObject {
    private(set) var isRecording = false
    private(set) var elapsed: TimeInterval = 0
    private(set) var level: Float = 0
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var meterTimer: Timer?

    func start() async throws -> URL {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw NSError(domain: "ZMF", code: 2, userInfo: [NSLocalizedDescriptionKey: "Microphone permission is off. Enable it in Settings."])
        }
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try s.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let r = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.max.rawValue,
        ])
        r.isMeteringEnabled = true
        r.record()
        recorder = r
        isRecording = true
        elapsed = 0
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let r = self.recorder else { return }
                r.updateMeters()
                self.elapsed = r.currentTime
                self.level = max(0, (r.averagePower(forChannel: 0) + 60) / 60)
            }
        }
        return url
    }

    func stop() -> URL? {
        meterTimer?.invalidate()
        meterTimer = nil
        let url = recorder?.url
        recorder?.stop()
        recorder = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.allowBluetoothA2DP, .allowAirPlay])
        return url
    }
}

/// Plays a short preview clip.
@MainActor
final class PreviewPlayer {
    static let shared = PreviewPlayer()
    private var player: AVAudioPlayer?

    func play(_ url: URL) {
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    func play(_ audio: RenderedAudio) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString).wav")
        try? audio.writeWAV(to: url)
        play(url)
    }

    func stop() { player?.stop() }
}
