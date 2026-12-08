import Foundation

/// Deterministic, seedable PRNG (SplitMix64) so a composition can be regenerated exactly.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

public enum MusicPreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case pop, cinematic, christmas, romantic, electronic, acoustic, orchestral, ambient, roadTrip, relaxation
    case country, broadway, world
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .roadTrip: return "Road Trip"
        case .world: return "World"
        default: return rawValue.capitalized
        }
    }

    var tempoRange: ClosedRange<Int> {
        switch self {
        case .pop: return 100...124
        case .cinematic: return 70...96
        case .christmas: return 96...120
        case .romantic: return 66...84
        case .electronic: return 118...128
        case .acoustic: return 84...104
        case .orchestral: return 72...100
        case .ambient: return 60...76
        case .roadTrip: return 104...122
        case .relaxation: return 58...70
        case .country: return 88...112
        case .broadway: return 92...132
        case .world: return 90...116
        }
    }

    var prefersMinor: Bool { self == .cinematic || self == .orchestral || self == .ambient || self == .world }

    /// Chord progressions as scale degrees (0-based).
    var progressions: [[Int]] {
        switch self {
        case .pop, .roadTrip: return [[0, 4, 5, 3], [0, 5, 3, 4], [5, 3, 0, 4]]
        case .cinematic, .orchestral: return [[0, 5, 2, 6], [0, 3, 5, 4], [0, 6, 5, 4]]
        case .christmas: return [[0, 3, 4, 0], [0, 5, 1, 4], [0, 3, 0, 4]]
        case .romantic: return [[0, 2, 3, 4], [0, 5, 1, 4], [3, 4, 2, 5]]
        case .electronic: return [[0, 0, 5, 3], [5, 3, 0, 4], [0, 4, 5, 3]]
        case .acoustic: return [[0, 3, 0, 4], [0, 4, 5, 3], [3, 0, 4, 4]]
        case .ambient, .relaxation: return [[0, 3, 0, 3], [0, 5, 3, 0], [3, 4, 0, 0]]
        case .country: return [[0, 3, 4, 0], [0, 0, 3, 4], [0, 4, 5, 3]]
        case .broadway: return [[0, 5, 1, 4], [0, 2, 3, 4], [3, 4, 2, 5]]
        case .world: return [[0, 6, 5, 6], [0, 3, 6, 0], [0, 5, 6, 4]]
        }
    }

    var instruments: (lead: Instrument, pad: Instrument, bass: Instrument, drums: Bool) {
        switch self {
        case .pop: return (.pluck, .softSaw, .bass, true)
        case .cinematic: return (.strings, .strings, .bass, true)
        case .christmas: return (.bell, .organ, .bass, true)
        case .romantic: return (.piano, .strings, .bass, false)
        case .electronic: return (.square, .softSaw, .bass, true)
        case .acoustic: return (.pluck, .piano, .bass, true)
        case .orchestral: return (.strings, .strings, .bass, false)
        case .ambient: return (.bell, .pad, .bass, false)
        case .roadTrip: return (.softSaw, .organ, .bass, true)
        case .relaxation: return (.piano, .pad, .bass, false)
        case .country: return (.pluck, .organ, .bass, true)
        case .broadway: return (.piano, .strings, .bass, true)
        case .world: return (.bell, .pluck, .bass, true)
        }
    }
}

public enum Instrument: String, Codable, Sendable, CaseIterable {
    case piano, pluck, strings, pad, organ, bell, softSaw, square, bass

    /// General MIDI program number (0-based) used in exported MIDI files.
    public var gmProgram: UInt8 {
        switch self {
        case .piano: return 0
        case .pluck: return 25
        case .strings: return 48
        case .pad: return 89
        case .organ: return 16
        case .bell: return 14
        case .softSaw: return 81
        case .square: return 80
        case .bass: return 33
        }
    }
}

public struct NoteEvent: Codable, Sendable, Equatable {
    /// Start and duration in beats (quarter notes).
    public var start: Double
    public var duration: Double
    public var pitch: Int
    public var velocity: Int
}

public struct MusicTrack: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public var name: String
    public var instrument: Instrument?
    public var isDrums: Bool
    public var channel: Int
    public var volume: Float
    public var pan: Float
    public var muted: Bool
    public var notes: [NoteEvent]
}

public struct Composition: Codable, Sendable, Equatable {
    public var title: String
    public var preset: MusicPreset
    public var tempo: Int
    public var keyRoot: Int
    public var isMinor: Bool
    public var bars: Int
    public var sections: [String]
    public var tracks: [MusicTrack]
    public var seed: UInt64

    public var beats: Double { Double(bars * 4) }
    public var durationSeconds: Double { beats * 60 / Double(tempo) }

    public static let noteNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    public var keyName: String { "\(Self.noteNames[keyRoot % 12]) \(isMinor ? "minor" : "major")" }
}

public struct CompositionRequest: Codable, Sendable, Equatable {
    public var preset: MusicPreset
    public var seed: UInt64
    public var tempo: Int?
    public var keyRoot: Int?
    public var minor: Bool?
    public var targetSeconds: Double
    public var title: String

    public init(preset: MusicPreset, seed: UInt64 = UInt64.random(in: 1...UInt64.max), tempo: Int? = nil,
                keyRoot: Int? = nil, minor: Bool? = nil, targetSeconds: Double = 90, title: String = "Untitled") {
        self.preset = preset
        self.seed = seed
        self.tempo = tempo
        self.keyRoot = keyRoot
        self.minor = minor
        self.targetSeconds = targetSeconds
        self.title = title
    }
}

/// Procedural composer: chord progressions, melody, bass and drums from music theory rules.
public enum ProceduralComposer {
    static let major = [0, 2, 4, 5, 7, 9, 11]
    static let minor = [0, 2, 3, 5, 7, 8, 10]

    public static func compose(_ req: CompositionRequest) -> Composition {
        var rng = SeededRandom(seed: req.seed)
        let p = req.preset
        let tempo = req.tempo ?? Int.random(in: p.tempoRange, using: &rng)
        let root = (req.keyRoot ?? Int.random(in: 0...11, using: &rng)) % 12
        let minorRoll = Int.random(in: 0...3, using: &rng)
        let isMinor = req.minor ?? (p.prefersMinor ? true : minorRoll == 0)
        let scale = isMinor ? minor : major
        let progression = p.progressions[Int.random(in: 0..<p.progressions.count, using: &rng)]

        let secondsPerBar = 240.0 / Double(tempo)
        var bars = max(8, Int((req.targetSeconds / secondsPerBar).rounded()))
        bars = (bars + 3) / 4 * 4
        let sectionNames = arrangement(bars: bars)

        func scalePitch(_ degree: Int, octave: Int) -> Int {
            let d = ((degree % 7) + 7) % 7
            let o = octave + Int(floor(Double(degree) / 7))
            return 12 * (o + 1) + root + scale[d]
        }
        func chordTones(_ degree: Int, octave: Int) -> [Int] {
            [scalePitch(degree, octave: octave), scalePitch(degree + 2, octave: octave), scalePitch(degree + 4, octave: octave)]
        }

        let inst = p.instruments
        var pad: [NoteEvent] = [], bass: [NoteEvent] = [], lead: [NoteEvent] = [], drums: [NoteEvent] = []

        // Motif reused across bars for melodic coherence.
        let rhythmBank: [[Double]] = [[1, 1, 1, 1], [1.5, 0.5, 1, 1], [0.5, 0.5, 1, 2], [2, 1, 1], [1, 0.5, 0.5, 2], [3, 1]]
        let motif = (0..<2).map { _ in rhythmBank[Int.random(in: 0..<rhythmBank.count, using: &rng)] }
        var melodyDegree = 7 + [0, 2, 4][Int.random(in: 0...2, using: &rng)]

        for bar in 0..<bars {
            let section = sectionNames[bar]
            let degree = progression[bar % progression.count]
            let t0 = Double(bar * 4)
            let intensity: Int = section == "Chorus" ? 3 : (section == "Verse" ? 2 : 1)

            for pitch in chordTones(degree, octave: 3) {
                pad.append(NoteEvent(start: t0, duration: 4, pitch: pitch, velocity: 50 + intensity * 8))
            }
            let bassRoot = scalePitch(degree, octave: 1)
            if intensity >= 2 && p != .ambient && p != .relaxation {
                for b in 0..<4 {
                    let pitch = (b == 2 && Bool.random(using: &rng)) ? bassRoot + 7 : bassRoot
                    bass.append(NoteEvent(start: t0 + Double(b), duration: 0.9, pitch: pitch, velocity: 90))
                }
            } else {
                bass.append(NoteEvent(start: t0, duration: 4, pitch: bassRoot, velocity: 80))
            }

            if section != "Intro" && section != "Outro" || bar % 2 == 0 {
                let rhythm = motif[bar % 2]
                var t = t0
                for (i, dur) in rhythm.enumerated() {
                    let strong = i == 0 || abs((t - t0) - 2) < 0.01
                    if strong {
                        let tones = [degree, degree + 2, degree + 4].map { $0 + 7 }
                        melodyDegree = tones.min { abs($0 - melodyDegree) < abs($1 - melodyDegree) } ?? melodyDegree
                    } else {
                        melodyDegree += [-1, 1, -2, 2, 0][Int.random(in: 0...4, using: &rng)]
                        melodyDegree = max(5, min(14, melodyDegree))
                    }
                    if !(section == "Intro" && i > 0) {
                        lead.append(NoteEvent(start: t, duration: dur * 0.95, pitch: scalePitch(melodyDegree, octave: 4),
                                              velocity: 70 + intensity * 10))
                    }
                    t += dur
                }
            }

            if inst.drums && section != "Intro" {
                for step in 0..<8 {
                    let t = t0 + Double(step) * 0.5
                    let isKick = step == 0 || step == 4 || (p == .electronic && step % 2 == 0) || (intensity == 3 && step == 5)
                    if isKick { drums.append(NoteEvent(start: t, duration: 0.25, pitch: 36, velocity: 110)) }
                    if step == 2 || step == 6 { drums.append(NoteEvent(start: t, duration: 0.25, pitch: 38, velocity: 100)) }
                    if intensity >= 2 { drums.append(NoteEvent(start: t, duration: 0.1, pitch: 42, velocity: step % 2 == 0 ? 80 : 55)) }
                }
                if p == .christmas && intensity >= 2 {
                    for q in 0..<4 { drums.append(NoteEvent(start: t0 + Double(q), duration: 0.1, pitch: 83, velocity: 60)) } // jingle bell
                }
            }
        }

        var tracks = [
            MusicTrack(name: "Lead", instrument: inst.lead, isDrums: false, channel: 0, volume: 0.55, pan: 0.15, muted: false, notes: lead),
            MusicTrack(name: "Chords", instrument: inst.pad, isDrums: false, channel: 1, volume: 0.35, pan: -0.2, muted: false, notes: pad),
            MusicTrack(name: "Bass", instrument: inst.bass, isDrums: false, channel: 2, volume: 0.6, pan: 0, muted: false, notes: bass),
        ]
        if inst.drums {
            tracks.append(MusicTrack(name: "Drums", instrument: nil, isDrums: true, channel: 9, volume: 0.6, pan: 0, muted: false, notes: drums))
        }
        return Composition(title: req.title, preset: p, tempo: tempo, keyRoot: root, isMinor: isMinor, bars: bars,
                           sections: sectionNames, tracks: tracks, seed: req.seed)
    }

    static func arrangement(bars: Int) -> [String] {
        var names: [String] = []
        let intro = bars >= 16 ? 4 : 2, outro = bars >= 16 ? 4 : 2
        for i in 0..<bars {
            if i < intro { names.append("Intro") }
            else if i >= bars - outro { names.append("Outro") }
            else { names.append(((i - intro) / 8) % 2 == 0 ? "Verse" : "Chorus") }
        }
        return names
    }
}

/// Standard MIDI File (format 1) writer.
public enum MIDIWriter {
    public static let ticksPerQuarter = 480

    static func vlq(_ value: Int) -> [UInt8] {
        var v = max(0, value)
        var bytes = [UInt8(v & 0x7F)]
        v >>= 7
        while v > 0 {
            bytes.insert(UInt8((v & 0x7F) | 0x80), at: 0)
            v >>= 7
        }
        return bytes
    }

    static func chunk(_ id: String, _ body: [UInt8]) -> [UInt8] {
        let n = UInt32(body.count)
        return Array(id.utf8) + [UInt8(n >> 24), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)] + body
    }

    public static func write(_ c: Composition) -> Data {
        let active = c.tracks.filter { !$0.muted }
        var out: [UInt8] = []
        let ntrks = UInt16(active.count + 1)
        out += chunk("MThd", [0, 1, UInt8(ntrks >> 8), UInt8(ntrks & 0xFF), UInt8(ticksPerQuarter >> 8), UInt8(ticksPerQuarter & 0xFF)])

        let usPerQuarter = 60_000_000 / max(1, c.tempo)
        var conductor: [UInt8] = [0, 0xFF, 0x51, 0x03, UInt8((usPerQuarter >> 16) & 0xFF), UInt8((usPerQuarter >> 8) & 0xFF), UInt8(usPerQuarter & 0xFF)]
        conductor += [0, 0xFF, 0x58, 0x04, 4, 2, 24, 8]
        let title = Array(c.title.utf8.prefix(120))
        conductor += [0, 0xFF, 0x03] + vlq(title.count) + title
        conductor += [0, 0xFF, 0x2F, 0x00]
        out += chunk("MTrk", conductor)

        for t in active {
            let ch = UInt8(t.channel & 0x0F)
            var events: [(tick: Int, order: Int, bytes: [UInt8])] = []
            if let inst = t.instrument, !t.isDrums {
                events.append((0, 0, [0xC0 | ch, inst.gmProgram]))
            }
            events.append((0, 0, [0xB0 | ch, 7, UInt8(max(0, min(127, Int(t.volume * 127))))]))
            for n in t.notes {
                let on = Int((n.start * Double(ticksPerQuarter)).rounded())
                let off = max(on + 1, Int(((n.start + n.duration) * Double(ticksPerQuarter)).rounded()))
                let p = UInt8(max(0, min(127, n.pitch))), v = UInt8(max(1, min(127, n.velocity)))
                events.append((on, 2, [0x90 | ch, p, v]))
                events.append((off, 1, [0x80 | ch, p, 0]))
            }
            events.sort { ($0.tick, $0.order) < ($1.tick, $1.order) }
            var body: [UInt8] = []
            let nameBytes = Array(t.name.utf8.prefix(60))
            body += [0, 0xFF, 0x03] + vlq(nameBytes.count) + nameBytes
            var last = 0
            for e in events {
                body += vlq(e.tick - last) + e.bytes
                last = e.tick
            }
            body += [0, 0xFF, 0x2F, 0x00]
            out += chunk("MTrk", body)
        }
        return Data(out)
    }
}

/// Offline software synthesizer that renders a Composition to stereo PCM.
public enum MusicRenderer {
    public struct Mix: Sendable {
        public var masterGain: Float = 0.8
        public var reverb: Float = 0.25
        public var brightness: Float = 0.6
        public init(masterGain: Float = 0.8, reverb: Float = 0.25, brightness: Float = 0.6) {
            self.masterGain = masterGain
            self.reverb = reverb
            self.brightness = brightness
        }
    }

    static func midiToHz(_ m: Int) -> Float { 440 * pow(2, Float(m - 69) / 12) }

    /// Returns interleaved stereo samples.
    public static func render(_ c: Composition, sampleRate: Int = 44_100, mix: Mix = Mix(), maxSeconds: Double? = nil) -> [Float] {
        let secondsPerBeat = 60.0 / Double(c.tempo)
        let tail = 2.0
        let seconds = min(maxSeconds ?? .infinity, c.durationSeconds + tail)
        let frames = Int(seconds * Double(sampleRate))
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        var noise = SeededRandom(seed: c.seed ^ 0xD1CE)
        let sr = Float(sampleRate)

        for track in c.tracks where !track.muted {
            let panL = (1 - track.pan) * 0.5, panR = (1 + track.pan) * 0.5
            for n in track.notes {
                let start = Int(n.start * secondsPerBeat * Double(sampleRate))
                guard start < frames else { continue }
                let vel = Float(n.velocity) / 127 * track.volume
                if track.isDrums {
                    let len = min(frames - start, Int(0.35 * sr))
                    for i in 0..<len {
                        let t = Float(i) / sr
                        var s: Float
                        switch n.pitch {
                        case 36: // kick: pitch sweep sine
                            let f = 50 + 120 * exp(-t * 30)
                            s = sin(2 * .pi * f * t) * exp(-t * 9)
                        case 38: // snare: tone + noise
                            let nz = Float(Double(noise.next() % 2000) / 1000 - 1)
                            s = (0.5 * sin(2 * .pi * 190 * t) + 0.7 * nz) * exp(-t * 18)
                        case 83: // jingle
                            let nz = Float(Double(noise.next() % 2000) / 1000 - 1)
                            s = nz * sin(2 * .pi * 6000 * t) * exp(-t * 25) * 0.5
                        default: // hats: bright noise
                            let nz = Float(Double(noise.next() % 2000) / 1000 - 1)
                            s = nz * exp(-t * 60) * 0.5
                        }
                        let v = s * vel
                        left[start + i] += v * panL
                        right[start + i] += v * panR
                    }
                    continue
                }
                guard let inst = track.instrument else { continue }
                let f = midiToHz(n.pitch)
                let noteSeconds = Float(n.duration * secondsPerBeat)
                let (attack, decay, sustain, release) = envelope(inst)
                let len = min(frames - start, Int((noteSeconds + release) * sr))
                var phase: Float = 0
                let inc = f / sr
                var lp: Float = 0
                let lpCoef = min(0.99, 0.05 + mix.brightness * 0.5)
                for i in 0..<len {
                    let t = Float(i) / sr
                    var env: Float
                    if t < attack { env = t / attack }
                    else if t < attack + decay { env = 1 - (1 - sustain) * (t - attack) / decay }
                    else if t < noteSeconds { env = sustain }
                    else { env = sustain * max(0, 1 - (t - noteSeconds) / release) }
                    if inst == .pluck || inst == .bell || inst == .piano { env *= exp(-t * (inst == .bell ? 1.5 : 2.5)) }
                    let raw = oscillator(inst, phase: phase)
                    lp += lpCoef * (raw - lp)
                    let v = lp * env * vel * 0.35
                    left[start + i] += v * panL
                    right[start + i] += v * panR
                    phase += inc
                    if phase >= 1 { phase -= 1 }
                }
            }
        }

        // Simple stereo feedback-delay reverb.
        if mix.reverb > 0 {
            let dL = Int(0.083 * sr), dR = Int(0.101 * sr)
            let fb: Float = 0.45
            if frames > dR {
                for i in dL..<frames { left[i] += left[i - dL] * fb * mix.reverb }
                for i in dR..<frames { right[i] += right[i - dR] * fb * mix.reverb }
            }
        }

        // Master: soft-clip limiter.
        var out = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            out[2 * i] = tanh(left[i] * mix.masterGain)
            out[2 * i + 1] = tanh(right[i] * mix.masterGain)
        }
        // short fade-out
        let fade = min(frames, Int(0.5 * sr))
        for i in 0..<fade {
            let g = Float(i) / Float(max(fade, 1))
            out[2 * (frames - 1 - i)] *= g
            out[2 * (frames - 1 - i) + 1] *= g
        }
        return out
    }

    static func envelope(_ i: Instrument) -> (Float, Float, Float, Float) {
        switch i {
        case .piano: return (0.005, 0.3, 0.4, 0.3)
        case .pluck: return (0.003, 0.15, 0.2, 0.15)
        case .strings: return (0.25, 0.3, 0.8, 0.6)
        case .pad: return (0.8, 0.5, 0.8, 1.2)
        case .organ: return (0.02, 0.05, 0.9, 0.1)
        case .bell: return (0.002, 0.6, 0.3, 0.8)
        case .softSaw: return (0.03, 0.2, 0.7, 0.3)
        case .square: return (0.01, 0.1, 0.6, 0.15)
        case .bass: return (0.01, 0.15, 0.8, 0.1)
        }
    }

    static func oscillator(_ i: Instrument, phase: Float) -> Float {
        let s1 = sin(2 * .pi * phase)
        switch i {
        case .piano: return 0.7 * s1 + 0.2 * sin(4 * .pi * phase) + 0.1 * sin(6 * .pi * phase)
        case .bell: return 0.6 * s1 + 0.4 * sin(2 * .pi * phase * 3.5)
        case .organ: return 0.5 * s1 + 0.3 * sin(4 * .pi * phase) + 0.2 * sin(8 * .pi * phase)
        case .strings, .softSaw: return 2 * phase - 1
        case .square: return phase < 0.5 ? 0.7 : -0.7
        case .pluck: return 2 * abs(2 * phase - 1) - 1
        case .pad: return 0.6 * s1 + 0.4 * (2 * abs(2 * phase - 1) - 1)
        case .bass: return 0.8 * s1 + 0.2 * (2 * phase - 1)
        }
    }
}
