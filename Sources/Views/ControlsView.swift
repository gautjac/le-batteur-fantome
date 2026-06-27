import SwiftUI

/// Transport + the ghost's knobs: tempo, wildness (sampling temperature),
/// density, humanize, re-roll and fill.
struct ControlsView: View {
    @ObservedObject var seance: Seance

    var body: some View {
        VStack(spacing: 16) {
            transport
            Divider().overlay(Color.white.opacity(0.06))
            knobs
        }
    }

    private var transport: some View {
        HStack(spacing: 12) {
            // Play / Stop.
            Button {
                seance.togglePlay()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: seance.isPlaying ? "stop.fill" : "play.fill")
                    Text(seance.isPlaying ? "Arrêter" : "Jouer avec le fantôme")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 16)
                .frame(height: 38)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(seance.isPlaying ? Phantom.smokeUp : Phantom.phosphorDim)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Phantom.phosphor.opacity(seance.isPlaying ? 0.3 : 0.7), lineWidth: 1)
                        )
                )
                .foregroundStyle(seance.isPlaying ? Phantom.bone : Color.black.opacity(0.85))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])

            // Re-roll.
            iconButton("dice.fill", "Nouvelle prise", help: "Une autre continuation, même style (R)") {
                seance.reroll()
            }
            .keyboardShortcut("r", modifiers: [])

            // Fill.
            iconButton("waveform.path.ecg", "Roulement", help: "Lâche un fill sur la dernière mesure (T)") {
                seance.dropFill()
            }
            .keyboardShortcut("t", modifiers: [])
        }
    }

    private func iconButton(_ symbol: String, _ label: String, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                Text(label).font(.system(size: 9, weight: .medium))
            }
            .frame(width: 78, height: 38)
            .background(RoundedRectangle(cornerRadius: 10).fill(Phantom.smokeUp))
            .foregroundStyle(Phantom.bone)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var knobs: some View {
        VStack(spacing: 14) {
            // Tempo.
            HStack {
                knobLabel("Tempo", "\(Int(seance.bpm)) BPM")
                Slider(value: $seance.bpm, in: 50...180, step: 1)
                    .tint(Phantom.phosphor)
            }
            // Wildness (temperature).
            HStack {
                knobLabel("Folie", folieWord)
                Slider(value: Binding(
                    get: { seance.wildness },
                    set: { seance.wildness = $0; seance.applyKnobsLive() }
                ), in: 0.1...1.6)
                    .tint(Phantom.phosphor)
            }
            // Density.
            HStack {
                knobLabel("Densité", densiteWord)
                Slider(value: Binding(
                    get: { seance.density },
                    set: { seance.density = $0; seance.applyKnobsLive() }
                ), in: 0...1)
                    .tint(Phantom.phosphor)
            }
            // Humanize.
            Toggle(isOn: $seance.humanize) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.draw")
                    Text("Humaniser").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text("micro-feel, vélocité vivante")
                        .font(.system(size: 10))
                        .foregroundStyle(Phantom.dust)
                }
            }
            .toggleStyle(.switch)
            .tint(Phantom.phosphorDim)
            .foregroundStyle(Phantom.bone)
        }
    }

    private func knobLabel(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Phantom.bone)
            Text(value).font(.system(size: 10, design: .monospaced)).foregroundStyle(Phantom.phosphor.opacity(0.85))
        }
        .frame(width: 92, alignment: .leading)
    }

    private var folieWord: String {
        switch seance.wildness {
        case ..<0.45: return "sage"
        case ..<0.85: return "fidèle"
        case ..<1.2:  return "joueur"
        default:      return "possédé"
        }
    }

    private var densiteWord: String {
        switch seance.density {
        case ..<0.35: return "épuré"
        case ..<0.65: return "équilibré"
        default:      return "touffu"
        }
    }
}
