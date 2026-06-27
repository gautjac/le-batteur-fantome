import SwiftUI

/// The ritual panel: tap a beat for ~30s, then the ghost learns it. Hosts the
/// capture flow and the learning indicator with a smoky séance animation.
struct SeancePanel: View {
    @ObservedObject var seance: Seance
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 14) {
            // Status sigil.
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [Phantom.phosphor.opacity(seance.isLearning ? 0.5 : 0.18), .clear],
                        center: .center, startRadius: 2, endRadius: 30))
                    .frame(width: 56, height: 56)
                    .scaleEffect(pulse ? 1.15 : 0.9)
                Image(systemName: sigil)
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Phantom.phosphor)
                    .symbolEffect(.pulse, isActive: seance.isLearning || seance.isCapturing)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulse = true }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Phantom.bone)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Phantom.dust)
            }

            Spacer()

            // Capture / re-capture button.
            Button {
                if seance.isCapturing { seance.endCapture() } else { seance.startCapture() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: seance.isCapturing ? "checkmark.circle.fill" : "record.circle")
                    Text(seance.isCapturing ? "Apprendre ce groove" : "Taper un groove")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(seance.isCapturing ? Phantom.phosphorDim : Phantom.smokeUp)
                        .overlay(RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(Phantom.phosphor.opacity(seance.isCapturing ? 0.7 : 0.2), lineWidth: 1))
                )
                .foregroundStyle(seance.isCapturing ? Color.black.opacity(0.85) : Phantom.bone)
            }
            .buttonStyle(.plain)

            if !seance.isCapturing {
                Button { seance.clearSeed() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13))
                        .foregroundStyle(Phantom.dust)
                        .frame(width: 34, height: 36)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Phantom.smokeUp))
                }
                .buttonStyle(.plain)
                .help("Effacer la grille")
            }
        }
    }

    private var sigil: String {
        if seance.isLearning { return "waveform.badge.magnifyingglass" }
        if seance.isCapturing { return "record.circle" }
        return "moon.stars"
    }

    private var title: String {
        if seance.isLearning { return "Le fantôme écoute…" }
        if seance.isCapturing { return "Tape ton groove sur les pads (F G · D · J · K)" }
        return seance.hasLearned ? "Le fantôme connaît ton groove" : "Invoque le batteur"
    }

    private var subtitle: String {
        if seance.isCapturing {
            return "Joue librement — chaque coup se cale sur la grille. Termine quand tu veux."
        }
        if seance.hasLearned {
            return "Lance la lecture, puis re-tire ou pousse la folie. Il garde ton feel."
        }
        return "Tape ~30 s de batterie : il apprendra ta main et continuera à jouer."
    }
}
