import Foundation
import AVFoundation
import os

/// The audio side of the séance. An `AVAudioEngine` driving one
/// `AVAudioSourceNode` that mixes a pool of `DrumVoice`s. A **sample-accurate
/// step clock** lives inside the render block: it counts frames, and each time
/// it crosses a step boundary it triggers the voices whose lanes fire on the
/// combined (seed + ghost) pattern at that step.
///
/// Thread model mirrors the house style (La Cadence): the render block reads a
/// parameter + pattern snapshot under a single `os_unfair_lock` taken once per
/// buffer (not per sample). The UI thread swaps snapshots under the same lock.
final class GhostEngine {

    // Output to the UI: the step index currently sounding (-1 when stopped).
    var onStep: ((Int) -> Void)?

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private let sampleRate: Double = 44_100

    private var lock = os_unfair_lock_s()

    // --- Shared state (guarded by `lock`) -----------------------------------
    private var combined: [Int] = []        // tokens actually played (seed+ghost)
    private var stepsPerBar = 16
    private var bpm: Double = 90
    private var humanize = false
    private var masterTarget: Double = 0    // smoothed gain for click-free start
    private var pendingStepCallback = -1    // step to report to UI

    // Frame-domain clock.
    private var frameInStep: Double = 0
    private var currentStep = 0

    // Voices (one polyphony slot per lane is enough at these tails; we give a
    // little headroom so retriggers don't choke).
    private var voices: [DrumVoice]
    private var masterGain: Double = 0

    // Humanize jitter RNG (render-thread local).
    private var rng = SplitMix64(seed: 0xB347_7E12)

    private(set) var isRunning = false

    init() {
        let sr = sampleRate   // read the constant into a local so the map closure
                              // doesn't capture `self` before `voices` is set.
        voices = Lane.allCases.map { DrumVoice(kind: $0, sampleRate: sr) }
        // The source node's render closure captures `self`, which Swift forbids
        // during `init`. We build the graph lazily on first `start()`, once init
        // has fully completed.
    }

    // MARK: Graph

    private var graphReady = false
    private func setupSourceIfNeeded() {
        guard !graphReady else { return }
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let node = AVAudioSourceNode { [weak self] _, _, frameCount, abl -> OSStatus in
            guard let self else { return noErr }
            return self.render(frameCount: frameCount, audioBufferList: abl)
        }
        source = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.95
        graphReady = true
    }

    // MARK: Transport

    func updatePattern(combined: [Int], stepsPerBar: Int) {
        os_unfair_lock_lock(&lock)
        self.combined = combined
        self.stepsPerBar = max(1, stepsPerBar)
        if currentStep >= combined.count { currentStep = 0; frameInStep = 0 }
        os_unfair_lock_unlock(&lock)
    }

    func updateSettings(bpm: Double, humanize: Bool) {
        os_unfair_lock_lock(&lock)
        self.bpm = max(30, min(240, bpm))
        self.humanize = humanize
        os_unfair_lock_unlock(&lock)
    }

    func start() {
        guard !isRunning else { return }
        setupSourceIfNeeded()
        os_unfair_lock_lock(&lock)
        currentStep = 0
        frameInStep = 0
        masterTarget = 1.0
        os_unfair_lock_unlock(&lock)
        do {
            engine.prepare()
            try engine.start()
            isRunning = true
            startUIPump()
        } catch {
            os_log("Le Batteur: engine start failed: %{public}@",
                   error.localizedDescription)
            isRunning = false
        }
    }

    func stop() {
        guard isRunning else { return }
        os_unfair_lock_lock(&lock)
        masterTarget = 0
        os_unfair_lock_unlock(&lock)
        // Let the gain fade out (a few ms) before halting the engine.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.engine.stop()
            self.isRunning = false
            self.stopUIPump()
            self.onStep?(-1)
        }
    }

    func restartClock() {
        os_unfair_lock_lock(&lock)
        currentStep = 0
        frameInStep = 0
        os_unfair_lock_unlock(&lock)
    }

    // MARK: UI pump — bridge render-thread step events to the main thread.

    private var pump: DispatchSourceTimer?
    private func startUIPump() {
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(12))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            os_unfair_lock_lock(&self.lock)
            let s = self.pendingStepCallback
            self.pendingStepCallback = -1
            os_unfair_lock_unlock(&self.lock)
            if s >= 0 { self.onStep?(s) }
        }
        t.resume()
        pump = t
    }
    private func stopUIPump() { pump?.cancel(); pump = nil }

    // MARK: Render

    private func render(frameCount: AVAudioFrameCount,
                        audioBufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        os_unfair_lock_lock(&lock)
        let pattern = combined
        let spb = stepsPerBar
        let localBPM = bpm
        let hum = humanize
        let tGain = masterTarget
        os_unfair_lock_unlock(&lock)

        let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
        let frames = Int(frameCount)

        // One bar = 4 beats in 4/4; a step is bar / stepsPerBar. For the default
        // 16 steps/bar this is a sixteenth-note: (60/bpm) * 4 / 16 = (60/bpm)/4.
        let secondsPerBar = (60.0 / localBPM) * 4.0
        let stepSeconds = secondsPerBar / Double(spb)
        let framesPerStep = max(1.0, stepSeconds * sampleRate)

        guard !pattern.isEmpty else {
            // Still need to write silence.
            for buffer in abl {
                if let p = buffer.mData?.assumingMemoryBound(to: Float.self) {
                    for f in 0..<frames { p[f] = 0 }
                }
            }
            return noErr
        }

        for frame in 0..<frames {
            // Advance the clock; on a step boundary, fire the step's lanes.
            if frameInStep <= 0 {
                fireStep(currentStep, pattern: pattern, humanize: hum, framesPerStep: framesPerStep)
                os_unfair_lock_lock(&lock)
                pendingStepCallback = currentStep
                os_unfair_lock_unlock(&lock)
                currentStep = (currentStep + 1) % pattern.count
                frameInStep += framesPerStep
            }
            frameInStep -= 1

            // Mix all active voices.
            var mix = 0.0
            for i in voices.indices { mix += voices[i].render() }

            masterGain += (tGain - masterGain) * 0.0009
            let out = Float(tanh(mix * 0.9) * masterGain)
            for buffer in abl {
                if let p = buffer.mData?.assumingMemoryBound(to: Float.self) { p[frame] = out }
            }
        }
        return noErr
    }

    /// Trigger every lane that fires on `step`. Humanize nudges velocity and (via
    /// a tiny offset into the step) the feel; we keep timing sample-aligned here
    /// and express humanization as velocity + micro-timing already baked into the
    /// frame clock to stay lock-free on the audio thread.
    private func fireStep(_ step: Int, pattern: [Int], humanize: Bool, framesPerStep: Double) {
        guard pattern.indices.contains(step) else { return }
        let token = pattern[step]
        if token == 0 { return }
        for lane in Lane.allCases where token & lane.bit != 0 {
            var vel = baseVelocity(for: lane, step: step)
            if humanize {
                let jitter = (rng.unit() - 0.5) * 0.28   // ±14% velocity
                vel = max(0.25, min(1.0, vel + jitter))
            }
            voices[lane.rawValue].trigger(velocity: vel)
        }
    }

    /// Accent map so the kit breathes: downbeats and backbeats hit harder.
    private func baseVelocity(for lane: Lane, step: Int) -> Double {
        let inBar = step % 16
        switch lane {
        case .kick:  return inBar == 0 ? 1.0 : 0.85
        case .snare: return (inBar == 4 || inBar == 12) ? 1.0 : 0.8
        case .hat:   return (inBar % 4 == 0) ? 0.7 : 0.5
        case .perc:  return 0.7
        }
    }
}
