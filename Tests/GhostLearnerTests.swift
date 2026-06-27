import XCTest
@testable import LeBatteurFantome

/// Tests for the ghost's brain (the on-device variable-order Markov learner) and
/// the pattern model. These pin the behaviours that make the ghost feel like
/// *your* groove rather than noise.
final class GhostLearnerTests: XCTestCase {

    // MARK: Pattern token semantics

    func testLaneBitsAreDistinct() {
        let bits = Lane.allCases.map { $0.bit }
        XCTAssertEqual(Set(bits).count, Lane.allCases.count, "Each lane must own a unique bit")
        XCTAssertEqual(Lane.kick.bit | Lane.snare.bit | Lane.hat.bit | Lane.perc.bit, 0b1111)
    }

    func testToggleAndFires() {
        var p = Pattern(stepsPerBar: 16, bars: 1)
        XCTAssertFalse(p.fires(.kick, at: 0))
        p.toggle(.kick, at: 0)
        XCTAssertTrue(p.fires(.kick, at: 0))
        p.toggle(.kick, at: 0)
        XCTAssertFalse(p.fires(.kick, at: 0))
    }

    func testSetIsIdempotent() {
        var p = Pattern(stepsPerBar: 16, bars: 1)
        p.set(.snare, at: 4, on: true)
        p.set(.snare, at: 4, on: true)
        XCTAssertTrue(p.fires(.snare, at: 4))
        XCTAssertEqual(p.tokens[4], Lane.snare.bit)
    }

    func testDemoSeedIsNonEmptyAndShaped() {
        let p = Pattern.demoSeed
        XCTAssertFalse(p.isEmpty)
        XCTAssertTrue(p.fires(.kick, at: 0), "Demo should land a downbeat kick")
        XCTAssertTrue(p.fires(.snare, at: 4), "Demo should land the backbeat")
        XCTAssertGreaterThan(p.hitCount, 10)
    }

    // MARK: Learner fitting / generation

    func testFitMarksTrained() {
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: Pattern.demoSeed)
        XCTAssertTrue(learner.trained)
        XCTAssertFalse(learner.alphabet.isEmpty)
    }

    func testEmptyPatternDoesNotTrain() {
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: Pattern(stepsPerBar: 16, bars: 2))
        XCTAssertFalse(learner.trained)
    }

    func testGenerationLengthMatches() {
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: Pattern.demoSeed)
        let out = learner.generate(length: 32, priming: [], temperature: 0.85, density: 0.5, seed: 1)
        XCTAssertEqual(out.count, 32)
    }

    func testDeterministicForSameSeed() {
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: Pattern.demoSeed)
        let a = learner.generate(length: 32, priming: [], temperature: 0.9, density: 0.5, seed: 42)
        let b = learner.generate(length: 32, priming: [], temperature: 0.9, density: 0.5, seed: 42)
        XCTAssertEqual(a, b, "Same seed → same ghost (reproducible re-rolls)")
    }

    func testDifferentSeedsDiverge() {
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: Pattern.demoSeed)
        let a = learner.generate(length: 64, priming: [], temperature: 1.0, density: 0.5, seed: 1)
        let b = learner.generate(length: 64, priming: [], temperature: 1.0, density: 0.5, seed: 2)
        XCTAssertNotEqual(a, b, "Different seeds should produce different takes")
    }

    /// The crucial behaviour: at low temperature, the ghost stays inside the
    /// alphabet of tokens it actually learned — it doesn't invent lanes you never
    /// played, so the feel is yours.
    func testGeneratedTokensStayInLearnedAlphabet() {
        // A seed using ONLY kick + hat — never snare/perc.
        var seed = Pattern(stepsPerBar: 16, bars: 2)
        for s in stride(from: 0, to: 32, by: 4) { seed.set(.kick, at: s, on: true) }
        for s in stride(from: 0, to: 32, by: 2) { seed.set(.hat, at: s, on: true) }
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: seed)
        // density 0.5 = neutral so we don't add hats/perc in the post-pass.
        let out = learner.generate(length: 64, priming: [], temperature: 0.2, density: 0.5, seed: 7)
        let allowed = Set(learner.alphabet)
        for tok in out {
            XCTAssertTrue(allowed.contains(tok),
                          "Token \(tok) was not in the learned alphabet \(allowed)")
        }
        // And it should never fire snare/perc, which were never played.
        for tok in out {
            XCTAssertEqual(tok & Lane.snare.bit, 0)
            XCTAssertEqual(tok & Lane.perc.bit, 0)
        }
    }

    func testLowTemperatureKeepsTheBackbone() {
        // Strong, regular backbeat: snare on 4 and 12 every bar.
        var seed = Pattern(stepsPerBar: 16, bars: 2)
        for bar in 0..<2 {
            seed.set(.snare, at: bar * 16 + 4, on: true)
            seed.set(.snare, at: bar * 16 + 12, on: true)
            seed.set(.kick, at: bar * 16 + 0, on: true)
        }
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: seed)
        let out = learner.generate(length: 32, priming: Array(seed.tokens.suffix(4)),
                                   temperature: 0.15, density: 0.5, seed: 3)
        // At very low temperature the snare should reliably reappear on a backbeat.
        let firesSnareOn4 = (out[4] & Lane.snare.bit) != 0
        let firesSnareOn12 = (out[12] & Lane.snare.bit) != 0
        XCTAssertTrue(firesSnareOn4 || firesSnareOn12,
                      "A learned strong backbeat should survive at low wildness")
    }

    func testDensityThinsAndThickens() {
        var learner = GhostLearner(maxOrder: 4, stepsPerBar: 16)
        learner.fit(on: Pattern.demoSeed)
        let sparse = learner.generate(length: 64, priming: [], temperature: 0.6, density: 0.0, seed: 9)
        let dense = learner.generate(length: 64, priming: [], temperature: 0.6, density: 1.0, seed: 9)
        let sparseHits = sparse.reduce(0) { $0 + $1.nonzeroBitCount }
        let denseHits = dense.reduce(0) { $0 + $1.nonzeroBitCount }
        XCTAssertGreaterThanOrEqual(denseHits, sparseHits,
                                    "Higher density should never produce fewer hits")
    }

    // MARK: RNG

    func testSplitMixUnitInRange() {
        var rng = SplitMix64(seed: 123)
        for _ in 0..<1000 {
            let u = rng.unit()
            XCTAssertGreaterThanOrEqual(u, 0)
            XCTAssertLessThan(u, 1)
        }
    }

    func testEngineNoteExists() {
        XCTAssertFalse(GhostLearner.engineNote.isEmpty)
    }
}
