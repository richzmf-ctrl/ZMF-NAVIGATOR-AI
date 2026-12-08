import Foundation

// MARK: - DSP building blocks

/// RBJ biquad filter (Direct Form I), mono, stateful.
public struct Biquad: Sendable {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    public enum Kind: Sendable { case lowPass, highPass, bandPass, peak(gainDB: Float), lowShelf(gainDB: Float), highShelf(gainDB: Float) }

    public init(_ kind: Kind, frequency: Float, q: Float = 0.707, sampleRate: Int) {
        set(kind, frequency: frequency, q: q, sampleRate: sampleRate)
    }

    public mutating func set(_ kind: Kind, frequency: Float, q: Float = 0.707, sampleRate: Int) {
        let f = min(max(frequency, 10), Float(sampleRate) * 0.45)
        let w = 2 * Float.pi * f / Float(sampleRate)
        let cw = cos(w), sw = sin(w)
        let alpha = sw / (2 * max(q, 0.05))
        var nb0: Float, nb1: Float, nb2: Float, na0: Float, na1: Float, na2: Float
        switch kind {
        case .lowPass:
            nb0 = (1 - cw) / 2; nb1 = 1 - cw; nb2 = (1 - cw) / 2; na0 = 1 + alpha; na1 = -2 * cw; na2 = 1 - alpha
        case .highPass:
            nb0 = (1 + cw) / 2; nb1 = -(1 + cw); nb2 = (1 + cw) / 2; na0 = 1 + alpha; na1 = -2 * cw; na2 = 1 - alpha
        case .bandPass:
            nb0 = alpha; nb1 = 0; nb2 = -alpha; na0 = 1 + alpha; na1 = -2 * cw; na2 = 1 - alpha
        case .peak(let g):
            let a = pow(10, g / 40)
            nb0 = 1 + alpha * a; nb1 = -2 * cw; nb2 = 1 - alpha * a; na0 = 1 + alpha / a; na1 = -2 * cw; na2 = 1 - alpha / a
        case .lowShelf(let g):
            let a = pow(10, g / 40), s = 2 * sqrt(a) * alpha
            nb0 = a * ((a + 1) - (a - 1) * cw + s); nb1 = 2 * a * ((a - 1) - (a + 1) * cw); nb2 = a * ((a + 1) - (a - 1) * cw - s)
            na0 = (a + 1) + (a - 1) * cw + s; na1 = -2 * ((a - 1) + (a + 1) * cw); na2 = (a + 1) + (a - 1) * cw - s
        case .highShelf(let g):
            let a = pow(10, g / 40), s = 2 * sqrt(a) * alpha
            nb0 = a * ((a + 1) + (a - 1) * cw + s); nb1 = -2 * a * ((a - 1) + (a + 1) * cw); nb2 = a * ((a + 1) + (a - 1) * cw - s)
            na0 = (a + 1) - (a - 1) * cw + s; na1 = 2 * ((a - 1) - (a + 1) * cw); na2 = (a + 1) - (a - 1) * cw - s
        }
        b0 = nb0 / na0; b1 = nb1 / na0; b2 = nb2 / na0; a1 = na1 / na0; a2 = na2 / na0
    }

    @inline(__always)
    public mutating func process(_ x: Float) -> Float {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y.isFinite ? y : 0
        return y1
    }

    public mutating func process(_ xs: [Float]) -> [Float] { xs.map { process($0) } }
}

/// One-pole low-pass, cheap and stable for distance and head-shadow filtering.
public struct OnePole: Sendable {
    public var a: Float
    private var y: Float = 0
    public init(cutoff: Float, sampleRate: Int) {
        a = 1 - exp(-2 * Float.pi * cutoff / Float(sampleRate))
    }
    @inline(__always) public mutating func process(_ x: Float) -> Float { y += a * (x - y); return y }
}

public struct NoiseSource: Sendable {
    private var rng: SeededRandom
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, brown: Float = 0
    public init(seed: UInt64) { rng = SeededRandom(seed: seed) }

    public mutating func uniform() -> Float { Float(Double(rng.next() >> 11) / Double(1 << 53)) }
    public mutating func white() -> Float { uniform() * 2 - 1 }
    /// Paul Kellet's economy pink noise.
    public mutating func pink() -> Float {
        let w = white()
        b0 = 0.99765 * b0 + w * 0.0990460
        b1 = 0.96300 * b1 + w * 0.2965164
        b2 = 0.57000 * b2 + w * 1.0526913
        return (b0 + b1 + b2 + w * 0.1848) * 0.18
    }
    public mutating func brownNoise() -> Float {
        brown = (brown + white() * 0.02) * 0.998
        return brown * 3
    }
    public mutating func range(_ r: ClosedRange<Float>) -> Float { r.lowerBound + uniform() * (r.upperBound - r.lowerBound) }
    public mutating func chance(_ p: Float) -> Bool { uniform() < p }
}

// MARK: - Trigger library

public enum TriggerSource: String, Codable, Sendable {
    /// Synthesized by `TriggerSynth` on the device.
    case procedural
    /// Comes from a performer's voice track (rendered speech or authorized recordings).
    case voice
}

public enum TriggerKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case whispering, softSpeaking, fingertipTapping, woodenTapping, glassTapping, plasticTapping, fabricScratching
    case gentleScratching, microphoneBrushing, hairBrushing, haircut, pageTurning, bookHandling, pencilWriting, penWriting
    case keyboardTyping, paperCrinkling, fabricMovement, rainfall, distantThunder, fireplace, oceanWaves, flowingWater
    case gentleWind, forest, snowstorm, cabin, airplaneCabin, trainCarriage, hotelRoom, softFootsteps, blanketMovement
    case gentleHumming, softMouthSounds, handRubbing, quietBreathing, liquidPouring, softBells, ambientTones, gentleCountdown

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .whispering: return "Whispering"
        case .softSpeaking: return "Soft speaking"
        case .fingertipTapping: return "Fingertip tapping"
        case .woodenTapping: return "Wooden tapping"
        case .glassTapping: return "Glass tapping"
        case .plasticTapping: return "Plastic tapping"
        case .fabricScratching: return "Fabric scratching"
        case .gentleScratching: return "Gentle scratching"
        case .microphoneBrushing: return "Microphone brushing"
        case .hairBrushing: return "Hair brushing"
        case .haircut: return "Haircut sounds"
        case .pageTurning: return "Page turning"
        case .bookHandling: return "Book handling"
        case .pencilWriting: return "Pencil writing"
        case .penWriting: return "Pen writing"
        case .keyboardTyping: return "Keyboard typing"
        case .paperCrinkling: return "Paper crinkling"
        case .fabricMovement: return "Fabric movement"
        case .rainfall: return "Rainfall"
        case .distantThunder: return "Distant thunder"
        case .fireplace: return "Fireplace"
        case .oceanWaves: return "Ocean waves"
        case .flowingWater: return "Flowing water"
        case .gentleWind: return "Gentle wind"
        case .forest: return "Forest ambience"
        case .snowstorm: return "Snowstorm ambience"
        case .cabin: return "Cabin ambience"
        case .airplaneCabin: return "Airplane cabin ambience"
        case .trainCarriage: return "Train carriage ambience"
        case .hotelRoom: return "Hotel room ambience"
        case .softFootsteps: return "Soft footsteps"
        case .blanketMovement: return "Blanket movement"
        case .gentleHumming: return "Gentle humming"
        case .softMouthSounds: return "Soft mouth sounds"
        case .handRubbing: return "Hand rubbing"
        case .quietBreathing: return "Quiet breathing"
        case .liquidPouring: return "Liquid pouring"
        case .softBells: return "Soft bells"
        case .ambientTones: return "Ambient musical tones"
        case .gentleCountdown: return "Gentle countdown"
        }
    }

    public var source: TriggerSource {
        switch self {
        case .whispering, .softSpeaking: return .voice
        default: return .procedural
        }
    }

    /// Continuous beds that can run under a whole session.
    public var isAmbience: Bool {
        switch self {
        case .rainfall, .distantThunder, .fireplace, .oceanWaves, .flowingWater, .gentleWind, .forest, .snowstorm,
             .cabin, .airplaneCabin, .trainCarriage, .hotelRoom, .ambientTones:
            return true
        default: return false
        }
    }

    /// How the sound is made, shown in the trigger library.
    public var generatorNote: String {
        switch source {
        case .voice: return "Performed by the selected voice (synthesized speech or the owner's own recordings, labeled)."
        case .procedural:
            switch self {
            case .gentleCountdown: return "Soft descending tone count (procedural). A spoken countdown comes from the voice track."
            case .softMouthSounds: return "Soft procedural clicks; no recorded mouth sounds are bundled."
            case .quietBreathing: return "Filtered-noise breath texture (procedural)."
            case .gentleHumming: return "Harmonic tone with vibrato (procedural), not a human voice."
            default: return "Procedural synthesis on device (filtered noise, resonators and envelopes)."
            }
        }
    }
}

public struct TriggerParams: Codable, Sendable, Equatable {
    /// 0…1: louder, denser, brighter.
    public var intensity: Float
    /// 0…1: how much timing and timbre vary.
    public var variation: Float
    public var seed: UInt64
    public init(intensity: Float = 0.5, variation: Float = 0.5, seed: UInt64 = 1) {
        self.intensity = intensity; self.variation = variation; self.seed = seed
    }
}

/// Procedural generators for every procedural trigger. Output is mono, peak-normalized
/// to about -6 dBFS before the intensity scaling, so triggers mix predictably.
public enum TriggerSynth {
    public static func render(_ kind: TriggerKind, seconds: Double, sampleRate sr: Int, params p: TriggerParams) -> [Float] {
        let n = max(1, Int(seconds * Double(sr)))
        var out = [Float](repeating: 0, count: n)
        var rnd = NoiseSource(seed: p.seed &* 2654435761 &+ UInt64(TriggerKind.allCases.firstIndex(of: kind) ?? 0))
        let I = max(0.05, min(1, p.intensity))
        let V = max(0, min(1, p.variation))

        func addResonantHit(at start: Int, freqs: [Float], decay: Float, amp: Float, noiseMix: Float = 0.2) {
            let len = min(n - start, Int(decay * 6 * Float(sr)))
            guard len > 0, start >= 0 else { return }
            for (k, f) in freqs.enumerated() {
                let partialAmp = amp / Float(k + 1)
                let d = decay / (1 + Float(k) * 0.6)
                var phase: Float = rnd.uniform() * 2 * Float.pi
                let inc: Float = 2 * Float.pi * f / Float(sr)
                for i in 0..<len {
                    let t: Float = Float(i) / Float(sr)
                    let env: Float = exp(-t / d)
                    out[start + i] += sin(phase) * partialAmp * env
                    phase += inc
                }
            }
            let clickLen = min(len, Int(0.004 * Float(sr)))
            for i in 0..<clickLen {
                out[start + i] += rnd.white() * amp * noiseMix * (1 - Float(i) / Float(clickLen))
            }
        }

        func strokes(rate: Float, band: (Float, Float), amp: Float, grain: Float, sharp: Bool = false) {
            var bp = Biquad(.bandPass, frequency: sqrt(band.0 * band.1), q: sqrt(band.0 * band.1) / max(band.1 - band.0, 1), sampleRate: sr)
            var t = 0
            while t < n {
                let strokeLen = Int((1 / rate) * Float(sr) * rnd.range((1 - 0.4 * V)...(1 + 0.4 * V)))
                let gap = Int(Float(strokeLen) * rnd.range(0.05...(0.2 + 0.6 * V)))
                let a = amp * rnd.range((1 - 0.4 * V)...1)
                for i in 0..<max(1, strokeLen) where t + i < n {
                    let x: Float = Float(i) / Float(strokeLen)
                    var env: Float = sin(Float.pi * x)
                    if sharp { env = env * env }
                    var g: Float = 1
                    if grain > 0 && rnd.chance(grain) { g = rnd.range(0.4...1.4) }
                    out[t + i] += bp.process(rnd.white()) * env * a * g
                }
                t += strokeLen + gap
            }
        }

        func taps(freqs: [Float], decay: Float, rate: Float, amp: Float, noiseMix: Float) {
            var t = Int(rnd.range(0...0.2) * Float(sr))
            while t < n {
                let jitter = rnd.range(0.6...1.6)
                let f = freqs.map { $0 * rnd.range((1 - 0.08 * V)...(1 + 0.08 * V)) }
                addResonantHit(at: t, freqs: f, decay: decay, amp: amp * rnd.range(0.6...1), noiseMix: noiseMix)
                // Occasionally a quick double or triple tap.
                if rnd.chance(0.25 + 0.3 * V) {
                    let extra = Int(rnd.range(1...2.99))
                    for e in 1...extra { addResonantHit(at: t + e * Int(0.09 * Float(sr)), freqs: f, decay: decay, amp: amp * 0.7, noiseMix: noiseMix) }
                }
                t += Int(Float(sr) / rate * jitter)
            }
        }

        func bed(_ gen: (inout NoiseSource) -> Float, lowPass: Float, highPass: Float, amp: Float) {
            var lp = Biquad(.lowPass, frequency: lowPass, sampleRate: sr)
            var hp = Biquad(.highPass, frequency: highPass, sampleRate: sr)
            for i in 0..<n { out[i] += hp.process(lp.process(gen(&rnd))) * amp }
        }

        func slowSwell(period: Float, depth: Float) {
            let phase: Float = rnd.uniform() * 2 * Float.pi
            let w: Float = 2 * Float.pi / period
            for i in 0..<n {
                let t: Float = Float(i) / Float(sr)
                let lfo: Float = 0.5 + 0.5 * sin(w * t + phase)
                out[i] *= (1 - depth) + depth * lfo
            }
        }

        func crackles(rate: Float, freq: Float, amp: Float) {
            var bp = Biquad(.bandPass, frequency: freq, q: 1.2, sampleRate: sr)
            var impulse = [Float](repeating: 0, count: n)
            let p = rate / Float(sr)
            for i in 0..<n where rnd.chance(p) { impulse[i] = rnd.range(0.2...1) * (rnd.chance(0.5) ? 1 : -1) }
            for i in 0..<n { out[i] += bp.process(impulse[i]) * amp * 6 }
        }

        func tone(_ f: Float, start: Int, length: Int, amp: Float, attack: Float, release: Float, vibrato: Float = 0, harmonics: [Float] = [1]) {
            guard start < n else { return }
            let len = min(length, n - start)
            var phase: Float = 0
            let total: Float = Float(len) / Float(sr)
            let twoPi: Float = 2 * Float.pi
            for i in 0..<len {
                let t: Float = Float(i) / Float(sr)
                let rise: Float = min(1, t / max(attack, 0.001))
                let fall: Float = min(1, (total - t) / max(release, 0.001))
                let env: Float = max(0, rise * fall)
                let vf: Float = f * (1 + vibrato * sin(twoPi * 5 * t))
                var s: Float = 0
                for (h, ha) in harmonics.enumerated() { s += sin(phase * Float(h + 1)) * ha }
                out[start + i] += s * amp * env
                phase += twoPi * vf / Float(sr)
                if phase > twoPi * 1000 { phase -= twoPi * 1000 }
            }
        }

        switch kind {
        case .whispering, .softSpeaking:
            // Voice-sourced: a quiet breath-like placeholder is never passed off as speech.
            return out
        case .fingertipTapping:
            taps(freqs: [260, 610], decay: 0.018, rate: 3 + 4 * I, amp: 0.8, noiseMix: 0.5)
        case .woodenTapping:
            taps(freqs: [820, 1_960, 3_100], decay: 0.03, rate: 2.5 + 3 * I, amp: 0.8, noiseMix: 0.35)
        case .glassTapping:
            taps(freqs: [2_480, 5_960, 9_100], decay: 0.25, rate: 1.5 + 2 * I, amp: 0.5, noiseMix: 0.1)
        case .plasticTapping:
            taps(freqs: [1_500, 3_300], decay: 0.012, rate: 3 + 4 * I, amp: 0.8, noiseMix: 0.6)
        case .fabricScratching:
            strokes(rate: 7 + 6 * I, band: (1_200, 5_000), amp: 0.9, grain: 0.02)
        case .gentleScratching:
            strokes(rate: 3 + 3 * I, band: (2_000, 7_000), amp: 0.7, grain: 0.05)
        case .microphoneBrushing:
            strokes(rate: 1.2 + 1.2 * I, band: (150, 2_500), amp: 1, grain: 0)
        case .hairBrushing:
            strokes(rate: 1.4 + I, band: (2_500, 9_000), amp: 0.8, grain: 0.15)
        case .haircut:
            var t = Int(0.2 * Float(sr))
            while t < n {
                addResonantHit(at: t, freqs: [3_800, 5_200], decay: 0.02, amp: 0.6, noiseMix: 0.8)
                addResonantHit(at: t + Int(0.06 * Float(sr)), freqs: [4_400, 6_100], decay: 0.03, amp: 0.7, noiseMix: 0.8)
                t += Int(Float(sr) * rnd.range(0.35...(0.6 + 0.6 * V)) / (0.6 + I))
            }
        case .pageTurning:
            var t = Int(rnd.range(0.2...1) * Float(sr))
            while t < n {
                let len = Int(0.55 * Float(sr))
                var lp = Biquad(.lowPass, frequency: 800, sampleRate: sr)
                for i in 0..<len where t + i < n {
                    let x = Float(i) / Float(len)
                    if i % 64 == 0 { lp.set(.lowPass, frequency: 800 + 6_000 * x, sampleRate: sr) }
                    out[t + i] += lp.process(rnd.white()) * sin(Float.pi * x) * 0.8
                }
                t += len + Int(Float(sr) * rnd.range(2.5...(4 + 4 * V)) / (0.5 + I))
            }
        case .bookHandling:
            strokes(rate: 0.8, band: (200, 3_000), amp: 0.5, grain: 0)
            var t = Int(0.5 * Float(sr))
            while t < n {
                addResonantHit(at: t, freqs: [140, 310], decay: 0.05, amp: 0.7, noiseMix: 0.4)
                t += Int(Float(sr) * rnd.range(1.5...4))
            }
        case .pencilWriting:
            strokes(rate: 4 + 3 * I, band: (2_000, 8_000), amp: 0.6, grain: 0.3, sharp: true)
        case .penWriting:
            strokes(rate: 3 + 2 * I, band: (3_000, 6_000), amp: 0.45, grain: 0.05)
        case .keyboardTyping:
            var t = Int(0.1 * Float(sr))
            while t < n {
                addResonantHit(at: t, freqs: [2_200, 4_000], decay: 0.008, amp: 0.6, noiseMix: 0.9)
                addResonantHit(at: t + Int(0.012 * Float(sr)), freqs: [180], decay: 0.02, amp: 0.4, noiseMix: 0.2)
                let pause = rnd.chance(0.08) ? rnd.range(0.5...1.2) : rnd.range(0.08...0.22)
                t += Int(Float(sr) * pause / (0.6 + 0.6 * I))
            }
        case .paperCrinkling:
            var t = 0
            while t < n {
                let len = Int(Float(sr) * rnd.range(0.4...1.2))
                var hp = Biquad(.highPass, frequency: 1_500, sampleRate: sr)
                for i in 0..<len where t + i < n {
                    let x: Float = rnd.chance(0.02 + 0.04 * I) ? rnd.range(0.3...1) : 0
                    out[t + i] += hp.process(x + rnd.white() * 0.05) * 0.9
                }
                t += len + Int(Float(sr) * rnd.range(0.5...2.5))
            }
        case .fabricMovement:
            strokes(rate: 0.5 + 0.5 * I, band: (120, 1_800), amp: 0.9, grain: 0)
        case .blanketMovement:
            strokes(rate: 0.3 + 0.3 * I, band: (80, 1_200), amp: 1, grain: 0)
        case .handRubbing:
            strokes(rate: 2 + 2 * I, band: (600, 4_500), amp: 0.8, grain: 0)
        case .rainfall:
            bed({ $0.pink() }, lowPass: 6_000 + 4_000 * I, highPass: 300, amp: 0.8)
            crackles(rate: 40 + 160 * I, freq: 3_500, amp: 0.35)
        case .distantThunder:
            bed({ $0.brownNoise() }, lowPass: 900, highPass: 40, amp: 0.25)
            var t = Int(rnd.range(2...6) * Float(sr))
            while t < n {
                let len = Int(rnd.range(4...9) * Float(sr))
                var lp = Biquad(.lowPass, frequency: 180, sampleRate: sr)
                for i in 0..<len where t + i < n {
                    let x: Float = Float(i) / Float(len)
                    let rise: Float = 1 - exp(-x * 10)
                    let env: Float = rise * exp(-x * 3.5)
                    out[t + i] += lp.process(rnd.brownNoise()) * env * 2.2 * I
                }
                t += len + Int(rnd.range(10...(25 + 20 * V)) * Float(sr))
            }
        case .fireplace:
            bed({ $0.brownNoise() }, lowPass: 700, highPass: 60, amp: 0.6)
            crackles(rate: 4 + 14 * I, freq: 2_400, amp: 0.8)
            crackles(rate: 1 + 3 * I, freq: 900, amp: 0.9)
        case .oceanWaves:
            bed({ $0.pink() }, lowPass: 2_200, highPass: 80, amp: 1)
            slowSwell(period: 9 - 3 * I, depth: 0.85)
        case .flowingWater:
            bed({ $0.white() }, lowPass: 4_500, highPass: 500, amp: 0.25)
            var t = 0
            while t < n {
                let f = rnd.range(400...1_400)
                let len = Int(rnd.range(0.02...0.06) * Float(sr))
                let w0: Float = 2 * Float.pi * f / Float(sr)
                for i in 0..<len where t + i < n {
                    let x: Float = Float(i) / Float(len)
                    let ph: Float = w0 * (1 + x * 1.5) * Float(i)
                    let env: Float = sin(Float.pi * x)
                    out[t + i] += sin(ph) * env * 0.25
                }
                t += Int(Float(sr) * rnd.range(0.02...0.09) / (0.5 + I))
            }
        case .gentleWind, .snowstorm:
            var bp = Biquad(.bandPass, frequency: 500, q: 0.8, sampleRate: sr)
            let storm = kind == .snowstorm
            var center: Float = 500
            for i in 0..<n {
                if i % 256 == 0 {
                    center += rnd.range(-25...25)
                    center = min(max(center, storm ? 400 : 250), storm ? 1_800 : 900)
                    bp.set(.bandPass, frequency: center, q: 0.8, sampleRate: sr)
                }
                out[i] += bp.process(rnd.pink()) * (storm ? 2.2 : 1.5)
            }
            slowSwell(period: storm ? 4 : 7, depth: storm ? 0.4 : 0.6)
            if storm { bed({ $0.white() }, lowPass: 9_000, highPass: 4_000, amp: 0.05 * I) }
        case .forest:
            bed({ $0.pink() }, lowPass: 1_500, highPass: 150, amp: 0.25)
            var t = Int(rnd.range(1...3) * Float(sr))
            while t < n {
                let base = rnd.range(2_500...4_500)
                let chirps = Int(rnd.range(2...5.99))
                for c in 0..<chirps {
                    let start = t + c * Int(0.14 * Float(sr))
                    let len = Int(0.09 * Float(sr))
                    let w0: Float = 2 * Float.pi * base / Float(sr)
                    for i in 0..<len where start + i < n {
                        let x: Float = Float(i) / Float(len)
                        let ph: Float = w0 * (1 + 0.3 * x) * Float(i)
                        let env: Float = sin(Float.pi * x)
                        out[start + i] += sin(ph) * env * 0.12
                    }
                }
                t += Int(rnd.range(3...(8 + 6 * V)) * Float(sr))
            }
        case .cabin:
            bed({ $0.brownNoise() }, lowPass: 400, highPass: 40, amp: 0.35)
            var t = Int(rnd.range(4...10) * Float(sr))
            while t < n {
                let len = Int(rnd.range(0.4...0.9) * Float(sr))
                var bp = Biquad(.bandPass, frequency: 300, q: 8, sampleRate: sr)
                for i in 0..<len where t + i < n {
                    let x = Float(i) / Float(len)
                    if i % 128 == 0 { bp.set(.bandPass, frequency: 300 + 250 * x, q: 8, sampleRate: sr) }
                    out[t + i] += bp.process(rnd.white()) * sin(Float.pi * x) * 0.6
                }
                t += len + Int(rnd.range(12...30) * Float(sr))
            }
        case .airplaneCabin:
            bed({ $0.pink() }, lowPass: 650, highPass: 50, amp: 1.2)
            bed({ $0.white() }, lowPass: 3_000, highPass: 1_000, amp: 0.04)
        case .trainCarriage:
            bed({ $0.brownNoise() }, lowPass: 500, highPass: 30, amp: 0.6)
            var t = Int(0.5 * Float(sr))
            while t < n {
                addResonantHit(at: t, freqs: [95, 210], decay: 0.06, amp: 0.5, noiseMix: 0.3)
                addResonantHit(at: t + Int(0.16 * Float(sr)), freqs: [90, 200], decay: 0.06, amp: 0.45, noiseMix: 0.3)
                t += Int(Float(sr) * (1.3 - 0.4 * I))
            }
        case .hotelRoom:
            bed({ $0.pink() }, lowPass: 900, highPass: 60, amp: 0.35)
            tone(60, start: 0, length: n, amp: 0.03, attack: 2, release: 2)
        case .softFootsteps:
            var t = Int(0.4 * Float(sr))
            while t < n {
                addResonantHit(at: t, freqs: [110, 240], decay: 0.04, amp: 0.6, noiseMix: 0.6)
                t += Int(Float(sr) * rnd.range(0.55...(0.7 + 0.2 * V)))
                if rnd.chance(0.1) { t += Int(rnd.range(2...5) * Float(sr)) }
            }
        case .gentleHumming:
            let scale: [Float] = [196, 220, 246.9, 261.6, 293.7, 329.6]
            var t = 0
            while t < n {
                let len = Int(rnd.range(0.8...1.8) * Float(sr))
                tone(scale[Int(rnd.range(0...Float(scale.count - 1) + 0.99))], start: t, length: len, amp: 0.25, attack: 0.15, release: 0.3,
                     vibrato: 0.006, harmonics: [1, 0.45, 0.2, 0.08])
                t += len + Int(rnd.range(0.05...0.4) * Float(sr))
            }
        case .softMouthSounds:
            var t = Int(0.3 * Float(sr))
            while t < n {
                addResonantHit(at: t, freqs: [1_400, 2_600], decay: 0.004, amp: 0.4, noiseMix: 0.8)
                t += Int(Float(sr) * rnd.range(0.3...(0.9 + V)))
            }
            var lp = Biquad(.lowPass, frequency: 3_500, sampleRate: sr)
            for i in 0..<n { out[i] = lp.process(out[i]) }
        case .quietBreathing:
            var bp = Biquad(.bandPass, frequency: 900, q: 0.6, sampleRate: sr)
            let period: Float = 4.2 - 0.8 * I
            for i in 0..<n {
                let t = Float(i) / Float(sr)
                let ph: Float = t.truncatingRemainder(dividingBy: period) / period
                var env: Float = 0
                if ph < 0.4 {
                    env = sin(Float.pi * ph / 0.4) * 0.8
                } else if ph < 0.85 {
                    env = sin(Float.pi * (ph - 0.4) / 0.45)
                }
                out[i] += bp.process(rnd.white()) * env * 0.6
            }
        case .liquidPouring:
            var t = Int(0.5 * Float(sr))
            while t < n {
                let len = Int(rnd.range(3...5) * Float(sr))
                var bp = Biquad(.bandPass, frequency: 300, q: 6, sampleRate: sr)
                for i in 0..<len where t + i < n {
                    let x = Float(i) / Float(len)
                    if i % 128 == 0 { bp.set(.bandPass, frequency: 300 + 1_500 * x, q: 6, sampleRate: sr) }
                    let env: Float = min(1, x * 8) * min(1, (1 - x) * 8)
                    out[t + i] += bp.process(rnd.white()) * env * 1.2
                }
                t += len + Int(rnd.range(3...8) * Float(sr))
            }
        case .softBells:
            var t = Int(0.5 * Float(sr))
            let base: [Float] = [523.3, 587.3, 659.3, 784, 880]
            while t < n {
                let f = base[Int(rnd.range(0...Float(base.count - 1) + 0.99))]
                addResonantHit(at: t, freqs: [f, f * 2.76, f * 5.4], decay: 0.9, amp: 0.25, noiseMix: 0)
                t += Int(rnd.range(2...(5 + 5 * V)) * Float(sr))
            }
        case .ambientTones:
            let chords: [[Float]] = [[130.8, 196, 261.6, 329.6], [110, 164.8, 220, 261.6], [146.8, 220, 293.7, 349.2], [98, 146.8, 196, 246.9]]
            var t = 0, c = 0
            while t < n {
                let len = Int(rnd.range(8...12) * Float(sr))
                for f in chords[c % chords.count] { tone(f, start: t, length: len + Int(2 * Float(sr)), amp: 0.06, attack: 3, release: 3, vibrato: 0.002, harmonics: [1, 0.3]) }
                t += len
                c += 1
            }
        case .gentleCountdown:
            var t = Int(0.5 * Float(sr))
            var f: Float = 880
            for _ in 0..<10 where t < n {
                tone(f, start: t, length: Int(0.6 * Float(sr)), amp: 0.25, attack: 0.01, release: 0.55, harmonics: [1, 0.2])
                f *= 0.94
                t += Int(1.4 * Float(sr))
            }
        }
        let peak = out.reduce(0) { max($0, abs($1)) }
        guard peak > 0 else { return out }
        let target: Float = 0.5 * (0.4 + 0.6 * I)
        let g = target / peak
        for i in 0..<n { out[i] *= g }
        return out
    }
}

// MARK: - Soundstage

/// Microphone presets: how close a source sounds, room amount and stereo width.
public enum MicPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case podcast, closeUpASMR, stereoASMR, lapel, room, distantEnvironmental
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .podcast: return "Podcast microphone"
        case .closeUpASMR: return "Close-up ASMR microphone"
        case .stereoASMR: return "Stereo ASMR microphone"
        case .lapel: return "Simulated lapel microphone"
        case .room: return "Room microphone"
        case .distantEnvironmental: return "Distant environmental microphone"
        }
    }
    /// 0 = touching the mic, 1 = across the room.
    public var distance: Float {
        switch self {
        case .closeUpASMR: return 0
        case .stereoASMR: return 0.08
        case .podcast: return 0.15
        case .lapel: return 0.12
        case .room: return 0.5
        case .distantEnvironmental: return 0.85
        }
    }
    public var reverbSend: Float {
        switch self {
        case .closeUpASMR: return 0.03
        case .stereoASMR: return 0.06
        case .podcast: return 0.05
        case .lapel: return 0.04
        case .room: return 0.25
        case .distantEnvironmental: return 0.4
        }
    }
    public var stereoWidth: Float {
        switch self {
        case .closeUpASMR, .stereoASMR: return 1
        case .podcast: return 0.35
        case .lapel: return 0.15
        case .room: return 0.7
        case .distantEnvironmental: return 0.8
        }
    }
    /// Proximity effect (low-frequency lift) in dB.
    public var proximityDB: Float {
        switch self {
        case .closeUpASMR: return 4
        case .stereoASMR: return 2.5
        case .podcast: return 2
        default: return 0
        }
    }
}

public enum SpatialMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case stereo, headphoneSimulation
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .stereo: return "Stereo panning"
        case .headphoneSimulation: return "Headphone spatial simulation"
        }
    }
    public var disclosure: String {
        switch self {
        case .stereo: return "Constant-power stereo panning. Not a binaural recording."
        case .headphoneSimulation: return "Simulated with interaural time and level differences and head-shadow filtering. Not a binaural recording."
        }
    }
}

public enum RoomPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case dry, bedroom, studio, cabin, hall
    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized }
    var roomSize: Float {
        switch self {
        case .dry: return 0.2
        case .bedroom: return 0.45
        case .studio: return 0.35
        case .cabin: return 0.55
        case .hall: return 0.85
        }
    }
    var damping: Float {
        switch self {
        case .dry, .bedroom: return 0.6
        case .studio: return 0.5
        case .cabin: return 0.45
        case .hall: return 0.3
        }
    }
    var wet: Float {
        switch self {
        case .dry: return 0
        case .bedroom: return 0.6
        case .studio: return 0.5
        case .cabin: return 0.7
        case .hall: return 1
        }
    }
}

/// One clip placed on the timeline.
public struct Placement: Codable, Sendable, Equatable {
    public var clip: String
    public var start: Double
    public var duration: Double
    /// Offset into the clip; clips loop when `loop` is true.
    public var clipOffset: Double
    public var loop: Bool
    public var gainDB: Float
    /// -1 left … +1 right. Ignored when `panEnd` is set (then pans from pan to panEnd).
    public var pan: Float
    public var panEnd: Float?
    /// 0 close … 1 far, added to the microphone preset's distance.
    public var distance: Float
    public var fadeIn: Double
    public var fadeOut: Double
    public var track: String

    public init(clip: String, start: Double, duration: Double, clipOffset: Double = 0, loop: Bool = false, gainDB: Float = 0,
                pan: Float = 0, panEnd: Float? = nil, distance: Float = 0, fadeIn: Double = 0.05, fadeOut: Double = 0.05, track: String = "main") {
        self.clip = clip; self.start = start; self.duration = duration; self.clipOffset = clipOffset; self.loop = loop
        self.gainDB = gainDB; self.pan = pan; self.panEnd = panEnd; self.distance = distance
        self.fadeIn = fadeIn; self.fadeOut = fadeOut; self.track = track
    }
    public var end: Double { start + duration }
}

public struct MixSettings: Codable, Sendable, Equatable {
    public var sampleRate: Int
    public var mic: MicPreset
    public var room: RoomPreset
    public var spatial: SpatialMode
    public var compression: Bool
    /// Peak limiter ceiling in dBFS.
    public var ceilingDB: Float
    /// Final fade-out of the master at the end of the session.
    public var masterFadeOut: Double
    /// Per-track gain in dB (voice, triggers, ambience…).
    public var trackGainDB: [String: Float]

    public init(sampleRate: Int = 44_100, mic: MicPreset = .stereoASMR, room: RoomPreset = .bedroom, spatial: SpatialMode = .stereo,
                compression: Bool = true, ceilingDB: Float = -3, masterFadeOut: Double = 8, trackGainDB: [String: Float] = [:]) {
        self.sampleRate = sampleRate; self.mic = mic; self.room = room; self.spatial = spatial
        self.compression = compression; self.ceilingDB = ceilingDB; self.masterFadeOut = masterFadeOut; self.trackGainDB = trackGainDB
    }
}

public struct StereoBlock: Sendable {
    public var left: [Float]
    public var right: [Float]
    public var count: Int { left.count }
    public var peak: Float { max(left.reduce(0) { max($0, abs($1)) }, right.reduce(0) { max($0, abs($1)) }) }
    public func interleaved() -> [Float] {
        var out = [Float](repeating: 0, count: count * 2)
        for i in 0..<count { out[2 * i] = left[i]; out[2 * i + 1] = right[i] }
        return out
    }
}

/// Freeverb-style reverb (stereo, stateful across blocks).
struct Reverb {
    private struct Comb { var buf: [Float]; var idx = 0; var store: Float = 0
        mutating func process(_ x: Float, feedback: Float, damp: Float) -> Float {
            let y = buf[idx]
            store = y * (1 - damp) + store * damp
            buf[idx] = x + store * feedback
            idx = (idx + 1) % buf.count
            return y
        }
    }
    private struct AllPass { var buf: [Float]; var idx = 0
        mutating func process(_ x: Float) -> Float {
            let b = buf[idx]
            buf[idx] = x + b * 0.5
            idx = (idx + 1) % buf.count
            return b - x
        }
    }
    private var combsL: [Comb], combsR: [Comb], apL: [AllPass], apR: [AllPass]
    let feedback: Float, damp: Float

    init(sampleRate: Int, room: RoomPreset) {
        let scale = Float(sampleRate) / 44_100
        let combTunings = [1116, 1188, 1277, 1356, 1422, 1491]
        let apTunings = [556, 441, 341]
        combsL = combTunings.map { Comb(buf: [Float](repeating: 0, count: max(1, Int(Float($0) * scale)))) }
        combsR = combTunings.map { Comb(buf: [Float](repeating: 0, count: max(1, Int(Float($0 + 23) * scale)))) }
        apL = apTunings.map { AllPass(buf: [Float](repeating: 0, count: max(1, Int(Float($0) * scale)))) }
        apR = apTunings.map { AllPass(buf: [Float](repeating: 0, count: max(1, Int(Float($0 + 23) * scale)))) }
        feedback = 0.7 + 0.28 * room.roomSize
        damp = room.damping
    }

    mutating func process(_ x: Float) -> (Float, Float) {
        let input = x * 0.015
        var l: Float = 0, r: Float = 0
        for i in combsL.indices { l += combsL[i].process(input, feedback: feedback, damp: damp) }
        for i in combsR.indices { r += combsR[i].process(input, feedback: feedback, damp: damp) }
        for i in apL.indices { l = apL[i].process(l) }
        for i in apR.indices { r = apR[i].process(r) }
        return (l, r)
    }
}

/// Renders a timeline of placements to stereo, block by block, so long sessions
/// (hours) never need to fit in memory. Call `render` with consecutive frame
/// ranges starting at 0.
public final class SoundstageMixer {
    public let settings: MixSettings
    public let totalFrames: Int
    private let clips: [String: [Float]]
    private let placements: [Placement]
    private var distanceFilters: [OnePole]
    private var shadowFilters: [OnePole]
    private var proximity: [Biquad]
    private var reverb: Reverb
    private var compEnv: Float = 0
    private var limGain: Float = 1
    private var nextFrame = 0

    /// - Parameters:
    ///   - clips: mono clips at `settings.sampleRate`, by name.
    ///   - duration: total length in seconds.
    public init(clips: [String: [Float]], placements: [Placement], duration: Double, settings: MixSettings) {
        self.clips = clips
        self.placements = placements.filter { clips[$0.clip]?.isEmpty == false && $0.duration > 0 }
        self.settings = settings
        self.totalFrames = Int(duration * Double(settings.sampleRate))
        let sr = settings.sampleRate
        distanceFilters = self.placements.map { p in
            let d = min(1, settings.mic.distance + p.distance)
            return OnePole(cutoff: 16_000 - 13_000 * d, sampleRate: sr)
        }
        shadowFilters = self.placements.map { _ in OnePole(cutoff: 4_000, sampleRate: sr) }
        proximity = self.placements.map { _ in Biquad(.lowShelf(gainDB: settings.mic.proximityDB), frequency: 180, sampleRate: sr) }
        reverb = Reverb(sampleRate: sr, room: settings.room)
    }

    public var isFinished: Bool { nextFrame >= totalFrames }

    /// Renders the next block of up to `frames` frames.
    public func renderNext(frames: Int) -> StereoBlock {
        let start = nextFrame
        let count = max(0, min(frames, totalFrames - start))
        nextFrame += count
        return render(start: start, count: count)
    }

    private func render(start: Int, count: Int) -> StereoBlock {
        let sr = Double(settings.sampleRate)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        guard count > 0 else { return StereoBlock(left: left, right: right) }
        var send = [Float](repeating: 0, count: count)
        let blockStart = Double(start) / sr
        let blockEnd = Double(start + count) / sr
        let width = settings.mic.stereoWidth
        let maxITD = settings.spatial == .headphoneSimulation ? Int(0.00065 * sr) : 0

        for (pi, p) in placements.enumerated() where p.start < blockEnd && p.end > blockStart {
            guard let clip = clips[p.clip] else { continue }
            let trackGain = pow(10, (settings.trackGainDB[p.track] ?? 0) / 20)
            let gain = pow(10, p.gainDB / 20) * trackGain
            let dist = min(1, settings.mic.distance + p.distance)
            let distGain = 1 - 0.55 * dist
            let sendAmt = settings.mic.reverbSend + 0.4 * p.distance
            let pStartFrame = Int(p.start * sr)
            let pFrames = Int(p.duration * sr)
            let offsetFrames = Int(p.clipOffset * sr)
            let fadeInF = max(1, Int(p.fadeIn * sr)), fadeOutF = max(1, Int(p.fadeOut * sr))
            let from = max(start, pStartFrame), to = min(start + count, pStartFrame + pFrames)
            guard from < to else { continue }
            for f in from..<to {
                let local = f - pStartFrame
                var env: Float = 1
                if local < fadeInF { env = Float(local) / Float(fadeInF) }
                let remaining = pFrames - local
                if remaining < fadeOutF { env = min(env, Float(remaining) / Float(fadeOutF)) }
                // Pan, optionally moving across the placement.
                var pan = p.pan
                if let pe = p.panEnd { pan = p.pan + (pe - p.pan) * Float(local) / Float(max(pFrames, 1)) }
                pan = max(-1, min(1, pan * width))
                func sample(_ i: Int) -> Float {
                    var idx = i + offsetFrames
                    if p.loop { idx %= clip.count; if idx < 0 { idx += clip.count } }
                    return (idx >= 0 && idx < clip.count) ? clip[idx] : 0
                }
                var x = sample(local)
                x = proximity[pi].process(x)
                x = distanceFilters[pi].process(x) * gain * env * distGain
                let angle = (pan + 1) * Float.pi / 4
                var l = cos(angle) * x, r = sin(angle) * x
                if maxITD > 0 && abs(pan) > 0.05 {
                    // Far ear hears the source slightly later, quieter and duller.
                    let d = Int(Float(maxITD) * abs(pan))
                    var far = sample(local - d) * gain * env * distGain * 0.92
                    far = shadowFilters[pi].process(far)
                    // Constant-power gain of the far ear, with a little head-shadowed bleed so
                    // hard-panned sources still sound like they are in a space.
                    if pan > 0 { l = far * max(cos(angle), 0.12) } else { r = far * max(sin(angle), 0.12) }
                }
                let o = f - start
                left[o] += l
                right[o] += r
                send[o] += x * sendAmt
            }
        }

        let wet = settings.room.wet
        let thresh: Float = 0.25, ratio: Float = 2.5
        let attack = exp(-1 / Float(0.005 * sr)), release = exp(-1 / Float(0.15 * sr))
        let ceiling = pow(10, settings.ceilingDB / 20)
        let fadeStart = totalFrames - Int(settings.masterFadeOut * sr)
        for i in 0..<count {
            if wet > 0 {
                let (rl, rr) = reverb.process(send[i])
                left[i] += rl * wet
                right[i] += rr * wet
            }
            if settings.compression {
                let level = max(abs(left[i]), abs(right[i]))
                compEnv = level > compEnv ? attack * compEnv + (1 - attack) * level : release * compEnv + (1 - release) * level
                if compEnv > thresh {
                    let g = (thresh + (compEnv - thresh) / ratio) / compEnv
                    left[i] *= g; right[i] *= g
                }
            }
            // Peak limiter: instant attack, smooth release; never exceeds the ceiling.
            let peak = max(abs(left[i]), abs(right[i])) * limGain
            if peak > ceiling { limGain = ceiling / max(abs(left[i]), abs(right[i]), 1e-9) }
            else { limGain = min(1, limGain + (1 - limGain) * 0.0005) }
            left[i] *= limGain; right[i] *= limGain
            let frame = start + i
            if frame >= fadeStart && settings.masterFadeOut > 0 {
                let g = Float(totalFrames - frame) / Float(max(1, totalFrames - fadeStart))
                left[i] *= max(0, g); right[i] *= max(0, g)
            }
        }
        return StereoBlock(left: left, right: right)
    }
}

// MARK: - Seamless loops

public enum LoopTools {
    /// Turns `x` into a loop of `x.count - crossfadeFrames` samples whose end flows
    /// into its start (equal-power crossfade), so ambience can loop for hours
    /// without a click.
    public static func seamless(_ x: [Float], crossfadeFrames: Int) -> [Float] {
        let cf = max(1, min(crossfadeFrames, x.count / 3))
        let n = x.count - cf
        guard n > cf else { return x }
        var out = Array(x[0..<n])
        for i in 0..<cf {
            let a: Float = Float(i) / Float(cf)
            let fadeIn: Float = sin(a * Float.pi / 2)
            let fadeOut: Float = cos(a * Float.pi / 2)
            out[i] = x[n + i] * fadeOut + x[i] * fadeIn
        }
        return out
    }
}

extension TriggerSynth {
    /// A trigger rendered as a seamless loop of `seconds`.
    public static func loop(_ kind: TriggerKind, seconds: Double, sampleRate: Int, params: TriggerParams, crossfade: Double = 3) -> [Float] {
        let x = render(kind, seconds: seconds + crossfade, sampleRate: sampleRate, params: params)
        return LoopTools.seamless(x, crossfadeFrames: Int(crossfade * Double(sampleRate)))
    }
}
