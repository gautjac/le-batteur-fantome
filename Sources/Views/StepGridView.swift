import SwiftUI

/// The step sequencer: four lanes × N steps. Two patterns are overlaid —
/// your *seed* (dim outline) and the *ghost's* continuation (filled, glowing) —
/// so you can literally see the ghost answer your groove. The playhead sweeps
/// across, lighting the active column.
struct StepGridView: View {
    @ObservedObject var seance: Seance

    private var steps: Int { seance.totalSteps }
    private var spb: Int { seance.stepsPerBar }

    var body: some View {
        VStack(spacing: 8) {
            // Beat ruler.
            HStack(spacing: 4) {
                laneLabelSpacer
                ForEach(0..<steps, id: \.self) { s in
                    Text(beatTick(s))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Phantom.dust.opacity(s % 4 == 0 ? 0.9 : 0.3))
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Lane.allCases) { lane in
                laneRow(lane)
            }
        }
    }

    private var laneLabelSpacer: some View {
        Color.clear.frame(width: 74)
    }

    private func beatTick(_ s: Int) -> String {
        s % 4 == 0 ? "\(s / 4 % (spb / 4) + 1)" : "·"
    }

    private func laneRow(_ lane: Lane) -> some View {
        HStack(spacing: 4) {
            // Lane label + live pad.
            Button {
                seance.hitPad(lane)
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Phantom.laneTint(lane))
                        .frame(width: 8, height: 8)
                    Text(lane.glyph)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(Phantom.bone)
                    Spacer(minLength: 0)
                    Text(String(lane.key).uppercased())
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(Phantom.dust.opacity(0.6))
                }
                .padding(.horizontal, 8)
                .frame(width: 74, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Phantom.smokeUp)
                )
            }
            .buttonStyle(.plain)
            .help("Jouer \(lane.labelFR) (touche \(String(lane.key).uppercased()))")

            ForEach(0..<steps, id: \.self) { step in
                StepCell(
                    seedOn: seance.seed.fires(lane, at: step),
                    ghostOn: seance.playingPattern.fires(lane, at: step),
                    isShowingGhost: seance.hasLearned,
                    isActive: seance.activeStep == step && seance.isPlaying,
                    isCapture: seance.captureStep == step && seance.isCapturing,
                    beatStart: step % 4 == 0,
                    tint: Phantom.laneTint(lane)
                )
                .onTapGesture { seance.toggleSeed(lane, at: step) }
            }
        }
    }
}

/// A single step cell. Seed hits draw as a dim ring (your hand); ghost hits draw
/// as a glowing filled square (the phantom). The active column flares.
struct StepCell: View {
    let seedOn: Bool
    let ghostOn: Bool
    let isShowingGhost: Bool
    let isActive: Bool
    let isCapture: Bool
    let beatStart: Bool
    let tint: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(beatStart ? Phantom.void1 : Phantom.void0)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(
                            isActive ? Phantom.phosphor.opacity(0.9)
                                     : Color.white.opacity(0.05),
                            lineWidth: isActive ? 1.4 : 1
                        )
                )

            // Ghost (filled, glowing) — what's actually playing.
            if ghostOn && isShowingGhost {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(tint.opacity(isActive ? 1.0 : 0.78))
                    .padding(3)
                    .shadow(color: tint.opacity(isActive ? 0.9 : 0.35),
                            radius: isActive ? 7 : 3)
            }

            // Seed hit that the ghost did *not* keep — show as a faint ring so you
            // see where your original differed.
            if seedOn && !(ghostOn && isShowingGhost) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(tint.opacity(0.45), lineWidth: 1.5)
                    .padding(4)
            }

            // Capture playhead glow.
            if isCapture {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Phantom.phosphor.opacity(0.12))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 30)
        .animation(.easeOut(duration: 0.08), value: isActive)
        .animation(.easeOut(duration: 0.15), value: ghostOn)
    }
}
