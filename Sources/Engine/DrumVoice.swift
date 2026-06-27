import Foundation

/// One struck drum voice, synthesized from scratch (no samples to ship). Each is
/// a tiny DSP recipe evaluated per audio frame; a `trigger(velocity:)` restarts
/// its envelope. The recipes are tuned to read as a dark, smoky kit to match the
/// séance identity: a round sub kick, a noisy snap snare, a short metallic hat,
/// and a woody rim/perc.
struct DrumVoice {

    enum Kind { case kick, snare, hat, perc }

    let kind: Lane
    private let sampleRate: Double

    // Envelope / phase state.
    private var t: Double = 0           // seconds since trigger
    private var active = false
    private var velocity: Double = 0
    private var phase: Double = 0
    private var noiseState: UInt32 = 0x1234_5678
    // Simple one-pole for shaping noise (hat/snare).
    private var lpZ: Double = 0
    private var hpZ: Double = 0

    init(kind: Lane, sampleRate: Double) {
        self.kind = kind
        self.sampleRate = sampleRate
        self.noiseState = 0xACE1 &+ UInt32(kind.rawValue) &* 2_654_435_761
    }

    var isActive: Bool { active }

    mutating func trigger(velocity v: Double) {
        t = 0
        phase = 0
        velocity = max(0, min(1, v))
        lpZ = 0
        hpZ = 0
        active = true
    }

    /// Total tail length, after which the voice silences itself.
    private var tail: Double {
        switch kind {
        case .kick:  return 0.42
        case .snare: return 0.28
        case .hat:   return 0.10
        case .perc:  return 0.22
        }
    }

    private mutating func white() -> Double {
        // xorshift noise — cheap and good enough for percussion.
        noiseState ^= noiseState << 13
        noiseState ^= noiseState >> 17
        noiseState ^= noiseState << 5
        return Double(Int32(bitPattern: noiseState)) / Double(Int32.max)
    }

    /// Render and advance one frame. Returns the sample (already velocity-scaled).
    mutating func render() -> Double {
        guard active else { return 0 }
        let dt = 1.0 / sampleRate
        var out = 0.0

        switch kind {
        case .kick:
            // Pitch-swept sine (≈110→48 Hz) with a fast click transient.
            let sweep = 48.0 + 62.0 * exp(-t * 38.0)
            phase += sweep * dt
            let body = sin(2 * .pi * phase)
            let amp = exp(-t * 9.0)
            let click = exp(-t * 320.0) * 0.5
            out = (body * amp + click) * 0.9

        case .snare:
            // Tonal twin (≈180/330 Hz) + filtered noise burst.
            let tone = (sin(2 * .pi * 180 * t) + 0.6 * sin(2 * .pi * 330 * t)) * 0.5
            let toneAmp = exp(-t * 24.0)
            let n = white()
            hpZ = 0.6 * hpZ + 0.4 * n          // crude high-pass-ish
            let noise = (n - hpZ) * exp(-t * 16.0)
            out = (tone * toneAmp * 0.5 + noise * 0.8) * 0.8

        case .hat:
            // Bright filtered noise, very short.
            let n = white()
            lpZ = 0.15 * lpZ + 0.85 * n        // mostly highs pass through
            let bright = n - lpZ
            out = bright * exp(-t * 90.0) * 0.55

        case .perc:
            // Woody rim: a decaying mid sine plus a touch of noise click.
            let tone = sin(2 * .pi * 420 * t) + 0.4 * sin(2 * .pi * 650 * t)
            let amp = exp(-t * 30.0)
            let click = white() * exp(-t * 200.0) * 0.3
            out = (tone * 0.4 * amp + click) * 0.7
        }

        t += dt
        if t >= tail { active = false }
        return out * velocity
    }
}
