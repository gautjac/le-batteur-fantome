import Foundation

/// The four voices of the kit. Order is fixed — it defines the bit position of
/// each lane inside a quantized step token, so do not reorder without bumping the
/// persistence version.
enum Lane: Int, CaseIterable, Codable, Identifiable {
    case kick = 0
    case snare = 1
    case hat = 2
    case perc = 3

    var id: Int { rawValue }

    /// The single bit this lane occupies inside a step token.
    var bit: Int { 1 << rawValue }

    var labelFR: String {
        switch self {
        case .kick:  return "Grosse caisse"
        case .snare: return "Caisse claire"
        case .hat:   return "Charleston"
        case .perc:  return "Perc"
        }
    }

    var glyph: String {
        switch self {
        case .kick:  return "K"
        case .snare: return "C"
        case .hat:   return "H"
        case .perc:  return "P"
        }
    }

    /// Keyboard key that plays this lane on the pads (lower-cased).
    var key: Character {
        switch self {
        case .kick:  return "f"
        case .snare: return "j"
        case .hat:   return "d"
        case .perc:  return "k"
        }
    }
}

/// A drum pattern as a grid of steps. Each step is a *token*: a 4-bit bitmask
/// over `Lane` (bit set == that lane fires on that step). This token alphabet is
/// exactly what the ghost learner models, so a "groove" and "a sequence of
/// tokens" are the same thing seen two ways.
struct Pattern: Codable, Equatable {
    /// Steps per bar. 16 = sixteenth-notes in 4/4.
    var stepsPerBar: Int
    /// Number of bars captured.
    var bars: Int
    /// One token per step. `tokens.count == stepsPerBar * bars`.
    var tokens: [Int]

    var stepCount: Int { stepsPerBar * bars }

    init(stepsPerBar: Int = 16, bars: Int = 2) {
        self.stepsPerBar = stepsPerBar
        self.bars = bars
        self.tokens = Array(repeating: 0, count: stepsPerBar * bars)
    }

    init(stepsPerBar: Int, bars: Int, tokens: [Int]) {
        self.stepsPerBar = stepsPerBar
        self.bars = bars
        self.tokens = tokens
    }

    func fires(_ lane: Lane, at step: Int) -> Bool {
        guard tokens.indices.contains(step) else { return false }
        return tokens[step] & lane.bit != 0
    }

    mutating func toggle(_ lane: Lane, at step: Int) {
        guard tokens.indices.contains(step) else { return }
        tokens[step] ^= lane.bit
    }

    mutating func set(_ lane: Lane, at step: Int, on: Bool) {
        guard tokens.indices.contains(step) else { return }
        if on { tokens[step] |= lane.bit } else { tokens[step] &= ~lane.bit }
    }

    var isEmpty: Bool { tokens.allSatisfy { $0 == 0 } }

    var hitCount: Int { tokens.reduce(0) { $0 + ($1 == 0 ? 0 : 1) } }

    /// A demo seed used the very first time the app opens, so the canvas is never
    /// blank: a simple boom-bap that the ghost can already extend.
    static var demoSeed: Pattern {
        var p = Pattern(stepsPerBar: 16, bars: 2)
        let K = Lane.kick, S = Lane.snare, H = Lane.hat
        // Bar 1
        for s in stride(from: 0, to: 16, by: 2) { p.set(H, at: s, on: true) }
        p.set(K, at: 0, on: true); p.set(K, at: 6, on: true); p.set(K, at: 10, on: true)
        p.set(S, at: 4, on: true); p.set(S, at: 12, on: true)
        // Bar 2 (a small variation so there's something to learn)
        for s in stride(from: 16, to: 32, by: 2) { p.set(H, at: s, on: true) }
        p.set(K, at: 16, on: true); p.set(K, at: 7 + 16, on: true); p.set(K, at: 10 + 16, on: true)
        p.set(S, at: 4 + 16, on: true); p.set(S, at: 12 + 16, on: true)
        p.set(.perc, at: 14 + 16, on: true)
        return p
    }
}

/// A saved groove: the player's seed plus the settings that shaped its ghost.
struct SavedGroove: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var bpm: Double
    var seed: Pattern
    /// Snapshot of the ghost's continuation at save time, so re-opening recalls
    /// the exact feel even before the model re-fits.
    var ghost: Pattern
    var wildness: Double
    var humanize: Bool
    var density: Double

    init(id: UUID = UUID(),
         name: String,
         createdAt: Date = Date(),
         bpm: Double,
         seed: Pattern,
         ghost: Pattern,
         wildness: Double,
         humanize: Bool,
         density: Double) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.bpm = bpm
        self.seed = seed
        self.ghost = ghost
        self.wildness = wildness
        self.humanize = humanize
        self.density = density
    }
}
