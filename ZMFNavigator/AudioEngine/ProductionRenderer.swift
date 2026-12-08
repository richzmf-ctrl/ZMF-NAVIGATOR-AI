import Foundation
import ZMFCore

/// Renders a multi-speaker script to one audio file, sequentially (one model at a
/// time, within memory limits). Rendering is resumable: finished lines are cached
/// on disk and skipped when a job is restarted after suspension.
@MainActor
struct ProductionRenderer {
    let renderer: SpeechRenderer
    let resources: AIResourceManager
    let settings: AppSettings
    static let outputRate = 24_000

    struct Line {
        var speaker: String
        var text: String
        var voiceID: String
        var pauseAfter: Double = 0.35
    }

    /// - Parameters:
    ///   - jobFolder: where per-line WAVs are cached for resume.
    ///   - progress: called with (finished, total).
    func render(_ lines: [Line], usage: VoiceUsage, jobFolder: URL, output: URL,
                progress: (Int, Int) -> Void) async throws {
        try FileManager.default.createDirectory(at: jobFolder, withIntermediateDirectories: true)
        var mix: [Float] = []
        mix.reserveCapacity(Self.outputRate * 60)
        for (i, line) in lines.enumerated() {
            try Task.checkCancellation()
            let part = jobFolder.appendingPathComponent(String(format: "%05d.wav", i))
            var audio: RenderedAudio
            if let data = try? Data(contentsOf: part), let decoded = try? WAV.decode(data) {
                audio = RenderedAudio(samples: decoded.mono, sampleRate: decoded.sampleRate)
            } else {
                let voice = renderer.selection(for: line.voiceID)
                let text = settings.pronunciation.apply(to: line.text)
                audio = try await resources.run(.speechSynthesis, size: .production, label: "Rendering \(line.speaker)") {
                    try await renderer.render(text, voice: voice, usage: usage, rate: settings.speechRate)
                }
                audio = audio.resampled(to: Self.outputRate)
                try audio.writeWAV(to: part)
            }
            audio = audio.resampled(to: Self.outputRate)
            mix += audio.samples
            mix += [Float](repeating: 0, count: Int(line.pauseAfter * Double(Self.outputRate)))
            progress(i + 1, lines.count)
        }
        let normalized = DSP.normalize(mix, targetDBFS: -1.5)
        try WAV.encode(samples: normalized, sampleRate: Self.outputRate).write(to: output, options: .atomic)
        try? FileManager.default.removeItem(at: jobFolder)
    }
}
