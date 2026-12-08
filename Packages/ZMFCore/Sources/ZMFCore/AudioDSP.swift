import Foundation

/// Minimal WAV (RIFF) encoder/decoder for 16-bit PCM and 32-bit float audio.
public enum WAV {
    public struct Decoded: Sendable {
        public var sampleRate: Int
        public var channels: Int
        /// Interleaved samples in [-1, 1].
        public var samples: [Float]
        public var mono: [Float] {
            guard channels > 1 else { return samples }
            var out = [Float](repeating: 0, count: samples.count / channels)
            for i in 0..<out.count {
                var s: Float = 0
                for c in 0..<channels { s += samples[i * channels + c] }
                out[i] = s / Float(channels)
            }
            return out
        }
    }

    public enum WAVError: Error { case invalidHeader, unsupportedFormat }

    public static func encode(samples: [Float], sampleRate: Int, channels: Int = 1) -> Data {
        var d = Data()
        let dataBytes = samples.count * 2
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + dataBytes))
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(UInt16(channels))
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * channels * 2)); u16(UInt16(channels * 2)); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(dataBytes))
        var pcm = [Int16](repeating: 0, count: samples.count)
        for i in 0..<samples.count {
            let s = max(-1, min(1, samples[i]))
            pcm[i] = Int16((s * 32767).rounded()).littleEndian
        }
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }

    public static func decode(_ data: Data) throws -> Decoded {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, String(decoding: bytes[0..<4], as: UTF8.self) == "RIFF",
              String(decoding: bytes[8..<12], as: UTF8.self) == "WAVE" else { throw WAVError.invalidHeader }
        func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        var offset = 12
        var format = 0, channels = 0, rate = 0, bits = 0
        while offset + 8 <= bytes.count {
            let id = String(decoding: bytes[offset..<offset + 4], as: UTF8.self)
            let size = u32(offset + 4)
            let body = offset + 8
            if id == "fmt " && body + 16 <= bytes.count {
                format = u16(body); channels = u16(body + 2); rate = u32(body + 4); bits = u16(body + 14)
                if format == 0xFFFE && size >= 26 { format = u16(body + 24) } // WAVE_FORMAT_EXTENSIBLE subformat
            } else if id == "data" {
                let end = min(bytes.count, body + size)
                guard channels > 0, rate > 0 else { throw WAVError.invalidHeader }
                var samples: [Float] = []
                if format == 1 && bits == 16 {
                    samples.reserveCapacity((end - body) / 2)
                    var i = body
                    while i + 1 < end {
                        samples.append(Float(Int16(bitPattern: UInt16(u16(i)))) / 32768)
                        i += 2
                    }
                } else if format == 3 && bits == 32 {
                    samples.reserveCapacity((end - body) / 4)
                    var i = body
                    while i + 3 < end {
                        samples.append(Float(bitPattern: UInt32(u32(i))))
                        i += 4
                    }
                } else {
                    throw WAVError.unsupportedFormat
                }
                return Decoded(sampleRate: rate, channels: channels, samples: samples)
            }
            offset = body + size + (size & 1)
        }
        throw WAVError.invalidHeader
    }
}

public enum DSP {
    /// Linear-interpolation resampler with a simple anti-alias pre-filter when downsampling.
    public static func resample(_ x: [Float], from: Int, to: Int) -> [Float] {
        guard from > 0, to > 0, !x.isEmpty else { return [] }
        if from == to { return x }
        var src = x
        if to < from {
            // moving-average low-pass sized to the decimation ratio
            let w = max(1, Int((Double(from) / Double(to)).rounded()))
            if w > 1 {
                var acc: Float = 0
                var out = [Float](repeating: 0, count: x.count)
                for i in 0..<x.count {
                    acc += x[i]
                    if i >= w { acc -= x[i - w] }
                    out[i] = acc / Float(min(i + 1, w))
                }
                src = out
            }
        }
        let ratio = Double(from) / Double(to)
        let n = Int(Double(src.count) / ratio)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let pos = Double(i) * ratio
            let j = Int(pos)
            let f = Float(pos - Double(j))
            let a = src[min(j, src.count - 1)], b = src[min(j + 1, src.count - 1)]
            out[i] = a + (b - a) * f
        }
        return out
    }

    public static func peak(_ x: [Float]) -> Float { x.reduce(0) { max($0, abs($1)) } }

    public static func rms(_ x: ArraySlice<Float>) -> Float {
        guard !x.isEmpty else { return 0 }
        var s: Float = 0
        for v in x { s += v * v }
        return (s / Float(x.count)).squareRoot()
    }

    public static func dbfs(_ v: Float) -> Float { v > 0 ? 20 * log10(v) : -120 }

    /// Scales so the peak sits at `targetDBFS`.
    public static func normalize(_ x: [Float], targetDBFS: Float = -1) -> [Float] {
        let p = peak(x)
        guard p > 0 else { return x }
        let g = pow(10, targetDBFS / 20) / p
        return x.map { $0 * g }
    }

    public static func removeDC(_ x: [Float]) -> [Float] {
        guard !x.isEmpty else { return x }
        let mean = x.reduce(0, +) / Float(x.count)
        return x.map { $0 - mean }
    }

    /// Simple one-pole high-pass (rumble removal) — an optional enhancement step.
    public static func highPass(_ x: [Float], sampleRate: Int, cutoff: Float = 80) -> [Float] {
        guard !x.isEmpty else { return x }
        let rc = 1 / (2 * Float.pi * cutoff)
        let dt = 1 / Float(sampleRate)
        let a = rc / (rc + dt)
        var out = [Float](repeating: 0, count: x.count)
        out[0] = x[0]
        for i in 1..<x.count { out[i] = a * (out[i - 1] + x[i] - x[i - 1]) }
        return out
    }

    /// Autocorrelation pitch estimate for one frame, or nil when unvoiced.
    public static func pitch(_ frame: ArraySlice<Float>, sampleRate: Int, minHz: Float = 70, maxHz: Float = 400) -> Float? {
        let f = Array(frame)
        let n = f.count
        let minLag = Int(Float(sampleRate) / maxHz), maxLag = min(n - 1, Int(Float(sampleRate) / minHz))
        guard maxLag > minLag else { return nil }
        var energy: Float = 0
        for v in f { energy += v * v }
        guard energy > 1e-6 else { return nil }
        var bestLag = 0
        var best: Float = 0
        for lag in minLag...maxLag {
            var s: Float = 0
            for i in 0..<(n - lag) { s += f[i] * f[i + lag] }
            if s > best { best = s; bestLag = lag }
        }
        guard bestLag > 0, best / energy > 0.3 else { return nil }
        return Float(sampleRate) / Float(bestLag)
    }
}

/// Recording-quality metrics shown in the Voice Lab. These are measurements of the
/// audio itself, not a claimed similarity score.
public struct ReferenceAudioReport: Codable, Sendable, Equatable {
    public enum Issue: String, Codable, Sendable, CaseIterable {
        case tooShort, clipping, noisy, tooQuiet, mostlySilence, widePitchSpread

        public var message: String {
            switch self {
            case .tooShort: return "Less than 3 seconds of speech detected."
            case .clipping: return "Clipping detected — move further from the microphone."
            case .noisy: return "Background noise is high relative to speech."
            case .tooQuiet: return "Speech level is very low."
            case .mostlySilence: return "Most of the recording is silence."
            case .widePitchSpread: return "Unusually wide pitch range — check that only one person is speaking (heuristic)."
            }
        }
    }

    public var durationSeconds: Double
    public var speechSeconds: Double
    public var peakDBFS: Float
    public var speechLevelDBFS: Float
    public var noiseFloorDBFS: Float
    public var estimatedSNRdB: Float
    public var clippedFraction: Double
    public var medianPitchHz: Float?
    public var speechSegments: [ClosedRange<Double>]
    public var issues: [Issue]

    public var grade: String {
        if issues.contains(.tooShort) || issues.contains(.mostlySilence) { return "Not usable" }
        if issues.isEmpty && estimatedSNRdB >= 25 { return "Excellent" }
        if issues.count <= 1 && estimatedSNRdB >= 15 { return "Good" }
        return "Fair"
    }
}

public enum ReferenceAudioAnalyzer {
    public static let frameSeconds = 0.02

    public static func frameRMS(_ x: [Float], sampleRate: Int) -> [Float] {
        let n = max(1, Int(Double(sampleRate) * frameSeconds))
        var out: [Float] = []
        out.reserveCapacity(x.count / n + 1)
        var i = 0
        while i < x.count {
            out.append(DSP.rms(x[i..<min(x.count, i + n)]))
            i += n
        }
        return out
    }

    static func percentile(_ v: [Float], _ p: Double) -> Float {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s[min(s.count - 1, max(0, Int(Double(s.count - 1) * p)))]
    }

    /// Energy-based voice activity detection. Returns a per-frame speech mask.
    public static func speechMask(_ rms: [Float]) -> [Bool] {
        let noise = DSP.dbfs(percentile(rms, 0.1))
        let loud = DSP.dbfs(percentile(rms, 0.95))
        let threshold = max(noise + 6, noise + (loud - noise) * 0.3, -55)
        var mask = rms.map { DSP.dbfs($0) > threshold }
        // hangover: keep 150 ms after speech, and fill gaps shorter than 200 ms
        let hang = Int(0.15 / frameSeconds)
        var last = -1_000
        for i in 0..<mask.count {
            if mask[i] { last = i } else if i - last <= hang { mask[i] = true }
        }
        return mask
    }

    public static func analyze(_ x: [Float], sampleRate: Int) -> ReferenceAudioReport {
        let rms = frameRMS(x, sampleRate: sampleRate)
        let mask = speechMask(rms)
        let speechFrames = zip(rms, mask).filter { $0.1 }.map { $0.0 }
        let silentFrames = zip(rms, mask).filter { !$0.1 }.map { $0.0 }
        let noise = DSP.dbfs(percentile(silentFrames.isEmpty ? rms : silentFrames, 0.5))
        let speech = DSP.dbfs(percentile(speechFrames.isEmpty ? rms : speechFrames, 0.5))
        let peak = DSP.dbfs(DSP.peak(x))
        let clipped = x.isEmpty ? 0 : Double(x.filter { abs($0) >= 0.999 }.count) / Double(x.count)
        let duration = Double(x.count) / Double(max(sampleRate, 1))
        let speechSeconds = Double(mask.filter { $0 }.count) * frameSeconds

        var segments: [ClosedRange<Double>] = []
        var start: Int?
        for (i, m) in mask.enumerated() {
            if m && start == nil { start = i }
            if (!m || i == mask.count - 1), let s = start {
                let end = m ? i + 1 : i
                if Double(end - s) * frameSeconds >= 0.25 {
                    segments.append(Double(s) * frameSeconds...Double(end) * frameSeconds)
                }
                start = nil
            }
        }

        // Pitch over voiced frames (sampled to keep this fast on long files).
        let frameLen = Int(Double(sampleRate) * 0.04)
        var pitches: [Float] = []
        if frameLen > 0 {
            let stride = max(1, mask.count / 400)
            var fi = 0
            while fi < mask.count {
                if mask[fi] {
                    let s = Int(Double(fi) * frameSeconds * Double(sampleRate))
                    if s + frameLen <= x.count, let p = DSP.pitch(x[s..<s + frameLen], sampleRate: sampleRate) { pitches.append(p) }
                }
                fi += stride
            }
        }
        let median: Float? = pitches.count >= 10 ? percentile(pitches, 0.5) : nil

        var issues: [ReferenceAudioReport.Issue] = []
        if speechSeconds < 3 { issues.append(.tooShort) }
        if clipped > 0.001 { issues.append(.clipping) }
        if speech - noise < 15 { issues.append(.noisy) }
        if speech < -40 { issues.append(.tooQuiet) }
        if duration > 0 && speechSeconds / duration < 0.3 { issues.append(.mostlySilence) }
        if pitches.count >= 20 {
            let lo = percentile(pitches, 0.1), hi = percentile(pitches, 0.9)
            if lo > 0 && hi / lo > 2.2 { issues.append(.widePitchSpread) }
        }

        return ReferenceAudioReport(
            durationSeconds: duration, speechSeconds: speechSeconds, peakDBFS: peak,
            speechLevelDBFS: speech, noiseFloorDBFS: noise, estimatedSNRdB: speech - noise,
            clippedFraction: clipped, medianPitchHz: median, speechSegments: segments, issues: issues)
    }

    /// Chooses the window (≤ maxSeconds) with the most clean speech, for engines
    /// that accept a bounded reference clip.
    public static func bestWindow(_ x: [Float], sampleRate: Int, maxSeconds: Double, minSeconds: Double = 1) -> Range<Int> {
        let total = x.count
        let maxLen = Int(maxSeconds * Double(sampleRate))
        guard total > maxLen, maxLen > 0 else { return 0..<total }
        let rms = frameRMS(x, sampleRate: sampleRate)
        let mask = speechMask(rms)
        let frameLen = max(1, Int(Double(sampleRate) * frameSeconds))
        let framesPerWindow = max(1, maxLen / frameLen)
        // score = speech frames minus heavy penalty for clipped frames
        let clippedFrame: [Bool] = (0..<rms.count).map { f in
            let s = f * frameLen, e = min(total, s + frameLen)
            return x[s..<e].contains { abs($0) >= 0.999 }
        }
        func score(_ f: Int) -> Int { (mask[f] ? 1 : 0) - (clippedFrame[f] ? 5 : 0) }
        var cur = 0
        for f in 0..<min(framesPerWindow, rms.count) { cur += score(f) }
        var best = cur, bestStart = 0
        if rms.count > framesPerWindow {
            for f in framesPerWindow..<rms.count {
                cur += score(f) - score(f - framesPerWindow)
                if cur > best { best = cur; bestStart = f - framesPerWindow + 1 }
            }
        }
        let start = bestStart * frameLen
        return start..<min(total, start + maxLen)
    }
}
