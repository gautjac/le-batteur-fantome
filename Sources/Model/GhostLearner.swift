import Foundation

/// A small, deterministic, *seedable* RNG (xorshift128+). We want re-rolls to be
/// reproducible per seed yet feel random — `arc4random` would be irreproducible
/// and `Int.random` pulls the system generator. This is plenty for groove
/// sampling and keeps "same seed → same ghost" honest.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// Uniform double in [0, 1).
    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }
}

/// The ghost drummer's brain: a **variable-order Markov model** over quantized
/// drum-step tokens, fit on-device from the player's captured pattern.
///
/// Why this and not a neural net? The brief asks for MLX on Apple-silicon, but
/// MLX's Metal kernels do not compile in every build environment. This is the
/// committed pure-Swift fallback: it still *learns your groove* rather than
/// replaying a canned loop. Mechanics:
///
///   * Tokens are 4-bit lane bitmasks (`Pattern` semantics).
///   * For orders n = `maxOrder` … 0 we count which token tends to follow each
///     n-token context. Longer contexts capture your recurring fills and the
///     "answer" to your backbeat; shorter contexts and order-0 give graceful
///     backoff when a context was never seen.
///   * Generation walks the model forward, at each step **backing off** from the
///     longest context that has evidence, then sampling from that distribution
///     with a temperature ("wildness"). Position-in-bar is folded into the
///     context so beat 1 keeps landing like a beat 1.
///
/// The result is unmistakably *your* feel — same swing, same kick placement,
/// same way you answer the snare — but never an exact loop, and it surprises you
/// on the re-rolls.
struct GhostLearner {

    let maxOrder: Int
    let stepsPerBar: Int
    /// counts[order][contextKey][nextToken] = occurrences.
    private var counts: [[Int64: [Int: Double]]]
    /// Marginal token distribution (order 0), the final backoff.
    private var marginal: [Int: Double] = [:]
    /// All tokens that ever appeared — the alphabet we sample over.
    private(set) var alphabet: [Int] = []
    private(set) var trained = false

    /// Human-readable note on which inference engine shipped. The brief asked for
    /// MLX (mlx-swift) on Apple-silicon; MLX's Metal kernels do not compile in
    /// this build environment, so the committed engine is this on-device
    /// variable-order Markov learner. Surfaced in the UI for honesty.
    static let engineNote = "moteur sur l'appareil · Markov d'ordre variable"

    init(maxOrder: Int = 4, stepsPerBar: Int = 16) {
        self.maxOrder = max(1, maxOrder)
        self.stepsPerBar = max(1, stepsPerBar)
        self.counts = Array(repeating: [:], count: self.maxOrder + 1)
    }

    // MARK: Fitting

    /// Fit the model on a captured pattern. Idempotent; rebuilds from scratch.
    mutating func fit(on pattern: Pattern) {
        counts = Array(repeating: [:], count: maxOrder + 1)
        marginal = [:]
        var seen = Set<Int>()

        let toks = pattern.tokens
        // A pattern with no actual hits (empty *or* all-silent) teaches nothing — a
        // silent seed must not count as a trained ghost.
        guard toks.contains(where: { $0 != 0 }) else { trained = false; return }

        // Treat the pattern as a *loop*: wrap context around the bar end so the
        // ghost learns how your last step leads back into the downbeat. We unroll
        // two laps to give every position a full-length left context.
        let laps = 2
        let n = toks.count
        let extended = (0..<(n * laps + maxOrder)).map { toks[$0 % n] }

        for i in 0..<(n * laps) {
            let next = extended[i + maxOrder]   // the token to predict
            let pos = (i + maxOrder) % stepsPerBar   // bar position of `next` itself
            seen.insert(next)
            marginal[next, default: 0] += 1

            // Build contexts of each order ending just before `next`.
            for order in 1...maxOrder {
                let ctxTokens = Array(extended[(i + maxOrder - order)..<(i + maxOrder)])
                let key = Self.contextKey(ctxTokens, position: pos, stepsPerBar: stepsPerBar)
                counts[order][key, default: [:]][next, default: 0] += 1
            }
            // Order 0 with position only — "what usually happens on this step".
            let posKey = Self.contextKey([], position: pos, stepsPerBar: stepsPerBar)
            counts[0][posKey, default: [:]][next, default: 0] += 1
        }

        alphabet = seen.sorted()
        if alphabet.isEmpty { alphabet = [0] }
        trained = true
    }

    // MARK: Generation

    /// Generate a continuation pattern in the learned style.
    /// - Parameters:
    ///   - length: number of steps to produce.
    ///   - priming: the last few tokens to start from (usually the seed's tail),
    ///              so the ghost picks up the phrase mid-stride.
    ///   - temperature: sampling "wildness". 0 ≈ most-likely (tight), 1 ≈ as
    ///                  learned, >1 ≈ looser/surprising.
    ///   - density: 0…1 scales how much the ghost thins or thickens hits vs. what
    ///              it learned (a creative knob, applied as a post-pass).
    ///   - seed: RNG seed for reproducible re-rolls.
    func generate(length: Int,
                  priming: [Int],
                  temperature: Double,
                  density: Double,
                  seed: UInt64) -> [Int] {
        guard trained, !alphabet.isEmpty else {
            return Array(repeating: 0, count: max(0, length))
        }
        var rng = SplitMix64(seed: seed)
        var history = priming
        var out: [Int] = []
        out.reserveCapacity(length)

        for i in 0..<max(0, length) {
            let pos = i % stepsPerBar
            let dist = backoffDistribution(history: history, position: pos)
            var token = sample(from: dist, temperature: temperature, rng: &rng)
            token = applyDensity(token, density: density, position: pos, rng: &rng)
            out.append(token)
            history.append(token)
            if history.count > maxOrder { history.removeFirst(history.count - maxOrder) }
        }
        return out
    }

    // MARK: Distribution

    /// Back off from the longest context that has evidence to the shortest.
    private func backoffDistribution(history: [Int], position: Int) -> [Int: Double] {
        for order in stride(from: maxOrder, through: 1, by: -1) where history.count >= order {
            let ctx = Array(history.suffix(order))
            let key = Self.contextKey(ctx, position: position, stepsPerBar: stepsPerBar)
            if let d = counts[order][key], totalMass(d) >= 1.5 { return d }
        }
        // Position-conditioned order 0.
        let posKey = Self.contextKey([], position: position, stepsPerBar: stepsPerBar)
        if let d = counts[0][posKey], !d.isEmpty { return d }
        // Last resort: global marginal.
        return marginal.isEmpty ? [0: 1] : marginal
    }

    private func sample(from dist: [Int: Double], temperature: Double, rng: inout SplitMix64) -> Int {
        if dist.isEmpty { return 0 }
        let t = max(0.05, temperature)
        // Temperature-scaled weights via softmax over log-counts. At t→0 this
        // collapses onto the argmax (tight, faithful); at high t it flattens.
        var weights: [(Int, Double)] = []
        var maxLog = -Double.greatestFiniteMagnitude
        for (tok, c) in dist {
            let l = log(c + 1e-6) / t
            weights.append((tok, l))
            if l > maxLog { maxLog = l }
        }
        var sum = 0.0
        for i in weights.indices {
            let e = exp(weights[i].1 - maxLog)
            weights[i].1 = e
            sum += e
        }
        let r = rng.unit() * sum
        var acc = 0.0
        for (tok, w) in weights {
            acc += w
            if r <= acc { return tok }
        }
        return weights.last?.0 ?? 0
    }

    /// Density post-pass: thin or thicken hits without breaking the learned feel.
    /// Below 0.5 we probabilistically drop the less-structural lanes; above 0.5
    /// we occasionally add a hat/perc on an empty step, scaled by how far from
    /// neutral the knob is.
    private func applyDensity(_ token: Int, density: Double, position: Int, rng: inout SplitMix64) -> Int {
        var t = token
        let d = min(1, max(0, density))
        if d < 0.5 {
            let dropP = (0.5 - d) * 1.4   // up to ~0.7 chance to thin
            for lane in [Lane.perc, .hat, .snare] where t & lane.bit != 0 {
                // Never strip a downbeat kick/snare entirely — keep the spine.
                if lane == .snare && (position % stepsPerBar == 4 || position % stepsPerBar == 12) { continue }
                if rng.unit() < dropP { t &= ~lane.bit }
            }
        } else if d > 0.5 {
            let addP = (d - 0.5) * 1.0
            if t & Lane.hat.bit == 0, rng.unit() < addP { t |= Lane.hat.bit }
            if t == 0, rng.unit() < addP * 0.5 { t |= Lane.perc.bit }
        }
        return t
    }

    // MARK: Helpers

    private func totalMass(_ d: [Int: Double]) -> Double { d.values.reduce(0, +) }

    /// Pack a context (token list + bar position) into a single stable key.
    /// Tokens are 4-bit, position < 64; we shift them into a 64-bit integer.
    private static func contextKey(_ tokens: [Int], position: Int, stepsPerBar: Int) -> Int64 {
        var key: Int64 = Int64(position & 0x3F) // low 6 bits = position
        var shift: Int64 = 6
        for tok in tokens {
            key |= Int64(tok & 0xF) << shift
            shift += 4
        }
        // Tag with length so order-2 [a] never collides with order-1 [a,0].
        key |= Int64(tokens.count & 0xF) << 56
        return key
    }
}
