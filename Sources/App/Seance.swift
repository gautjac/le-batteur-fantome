import Foundation
import SwiftUI
import Combine

/// The séance: the app's single source of truth. It owns the player's seed
/// pattern, the ghost's learned continuation, the audio engine, and every knob.
/// SwiftUI views observe it; user actions call its methods.
@MainActor
final class Seance: ObservableObject {

    // Layout of the grid.
    let stepsPerBar = 16
    let bars = 2
    var totalSteps: Int { stepsPerBar * bars }

    // --- The player's seed (what *you* tapped) ------------------------------
    @Published var seed: Pattern

    // --- The ghost's continuation (what it plays back) ----------------------
    @Published private(set) var ghost: Pattern

    // --- Transport / knobs --------------------------------------------------
    @Published var bpm: Double = 90 {
        didSet { engine.updateSettings(bpm: bpm, humanize: humanize) }
    }
    @Published var wildness: Double = 0.85      // sampling temperature
    @Published var density: Double = 0.5        // thin ↔ thicken
    @Published var humanize: Bool = true {
        didSet { engine.updateSettings(bpm: bpm, humanize: humanize) }
    }

    @Published private(set) var isPlaying = false
    @Published private(set) var isLearning = false
    @Published private(set) var hasLearned = false
    @Published private(set) var activeStep = -1
    @Published private(set) var usedEngineNote = GhostLearner.engineNote

    // Capture (tap-a-beat) state.
    @Published private(set) var isCapturing = false
    @Published private(set) var captureStep = -1

    // Saved grooves.
    @Published private(set) var savedGrooves: [SavedGroove] = []

    private let engine = GhostEngine()
    private var learner: GhostLearner
    private var rerollSeed: UInt64 = 0xF00D_CAFE

    // A free-running clock used only during capture, so the pads quantize what
    // you play to the grid in real time.
    private var captureTimer: Timer?
    private var captureStartDate = Date()

    init() {
        let s = Pattern.demoSeed
        seed = s
        ghost = Pattern(stepsPerBar: 16, bars: 2)
        learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        savedGrooves = GrooveStore.shared.load()

        engine.updateSettings(bpm: bpm, humanize: humanize)
        engine.onStep = { [weak self] step in
            guard let self else { return }
            Task { @MainActor in self.activeStep = step }
        }
        // Learn the demo seed immediately so "Play" works on first launch.
        learnSilently()
    }

    // MARK: Combined pattern (seed bar(s) + ghost bar(s))

    /// What actually plays: the ghost's continuation. If the ghost hasn't been
    /// generated yet we fall back to the seed so there's always something to hear.
    var playingPattern: Pattern {
        hasLearned && !ghost.isEmpty ? ghost : seed
    }

    private func pushPatternToEngine() {
        engine.updatePattern(combined: playingPattern.tokens, stepsPerBar: stepsPerBar)
    }

    // MARK: Pads — tap a beat

    /// Toggle a cell directly on the seed grid (mouse editing).
    func toggleSeed(_ lane: Lane, at step: Int) {
        seed.toggle(lane, at: step)
    }

    /// A live pad hit (keyboard or click on a pad). During capture it lands on
    /// the nearest grid step; otherwise it toggles the step under the playhead so
    /// you can audition a single voice.
    func hitPad(_ lane: Lane) {
        // Audible feedback regardless of mode.
        if isCapturing {
            let step = quantizedCaptureStep()
            seed.set(lane, at: step, on: true)
        } else {
            // Tap onto the playhead position (or step 0 when stopped).
            let step = activeStep >= 0 ? activeStep : 0
            seed.set(lane, at: step % totalSteps, on: true)
        }
    }

    func startCapture() {
        seed = Pattern(stepsPerBar: stepsPerBar, bars: bars)  // clear the canvas
        isCapturing = true
        captureStep = 0
        captureStartDate = Date()
        captureTimer?.invalidate()
        let stepInterval = (60.0 / bpm) * 4.0 / Double(stepsPerBar)
        captureTimer = Timer.scheduledTimer(withTimeInterval: stepInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isCapturing else { return }
                self.captureStep = (self.captureStep + 1) % self.totalSteps
            }
        }
    }

    func endCapture() {
        isCapturing = false
        captureStep = -1
        captureTimer?.invalidate()
        captureTimer = nil
        learn()   // immediately fit the ghost on what you played
    }

    private func quantizedCaptureStep() -> Int {
        // Quantize the real elapsed time to the nearest grid step.
        let stepInterval = (60.0 / bpm) * 4.0 / Double(stepsPerBar)
        let elapsed = Date().timeIntervalSince(captureStartDate)
        let raw = Int((elapsed / stepInterval).rounded()) % totalSteps
        return max(0, raw)
    }

    // MARK: Learn

    private func learnSilently() {
        learner.fit(on: seed)
        regenerate()
        hasLearned = learner.trained
    }

    /// Fit the ghost on the current seed, with a brief "séance" beat so it feels
    /// like the model is studying your playing.
    func learn() {
        guard !seed.isEmpty else { return }
        isLearning = true
        // The fit itself is instantaneous, but we hold a short beat for the
        // ritual — the ghost is "listening back".
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            var local = GhostLearner(maxOrder: 4, stepsPerBar: 16)
            local.fit(on: self.seedSnapshotForLearning())
            Task { @MainActor in
                self.learner = local
                self.regenerate()
                self.hasLearned = local.trained
                self.isLearning = false
            }
        }
    }

    private func seedSnapshotForLearning() -> Pattern { seed }

    // MARK: Generate / re-roll

    /// Produce a fresh ghost continuation in the learned style.
    func regenerate() {
        let priming = Array(seed.tokens.suffix(learnerMaxOrder))
        let tokens = learner.generate(length: totalSteps,
                                      priming: priming,
                                      temperature: wildness,
                                      density: density,
                                      seed: rerollSeed)
        ghost = Pattern(stepsPerBar: stepsPerBar, bars: bars, tokens: tokens)
        pushPatternToEngine()
    }

    private var learnerMaxOrder: Int { 4 }

    /// New random continuation, same style.
    func reroll() {
        rerollSeed = rerollSeed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        regenerate()
    }

    /// Drop a one-shot fill into the last beat of the ghost — a burst of snare/perc
    /// sampled at high temperature, then it returns to the groove on the next lap.
    func dropFill() {
        guard hasLearned else { return }
        var g = ghost
        let start = totalSteps - 4
        var rng = SplitMix64(seed: rerollSeed ^ 0xF111)
        for s in start..<totalSteps {
            var tok = g.tokens[s]
            // Busy the fill: snare rolls + perc, thin the hats.
            if rng.unit() < 0.8 { tok |= Lane.snare.bit }
            if rng.unit() < 0.5 { tok |= Lane.perc.bit }
            if rng.unit() < 0.5 { tok &= ~Lane.hat.bit }
            g.tokens[s] = tok
        }
        // Land the downbeat hard.
        g.tokens[0] |= Lane.kick.bit
        ghost = g
        pushPatternToEngine()
    }

    // React to knob changes that should reshape the ghost without a full re-fit.
    func applyKnobsLive() {
        regenerate()
    }

    // MARK: Transport

    func togglePlay() { isPlaying ? stop() : play() }

    func play() {
        pushPatternToEngine()
        engine.updateSettings(bpm: bpm, humanize: humanize)
        engine.start()
        isPlaying = engine.isRunning
    }

    func stop() {
        engine.stop()
        isPlaying = false
        activeStep = -1
    }

    // MARK: Saved grooves

    func saveCurrent(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let groove = SavedGroove(
            name: trimmed.isEmpty ? defaultGrooveName() : trimmed,
            bpm: bpm,
            seed: seed,
            ghost: ghost,
            wildness: wildness,
            humanize: humanize,
            density: density
        )
        savedGrooves.insert(groove, at: 0)
        GrooveStore.shared.save(savedGrooves)
    }

    func load(_ groove: SavedGroove) {
        let wasPlaying = isPlaying
        if wasPlaying { stop() }
        seed = groove.seed
        ghost = groove.ghost
        bpm = groove.bpm
        wildness = groove.wildness
        humanize = groove.humanize
        density = groove.density
        learner.fit(on: seed)
        hasLearned = learner.trained
        pushPatternToEngine()
        if wasPlaying { play() }
    }

    func delete(_ groove: SavedGroove) {
        savedGrooves.removeAll { $0.id == groove.id }
        GrooveStore.shared.save(savedGrooves)
    }

    private func defaultGrooveName() -> String {
        let f = DateFormatter()
        f.dateFormat = "d MMM · HH:mm"
        f.locale = Locale(identifier: "fr_FR")
        return "Groove \(f.string(from: Date()))"
    }

    func clearSeed() {
        seed = Pattern(stepsPerBar: stepsPerBar, bars: bars)
    }
}
