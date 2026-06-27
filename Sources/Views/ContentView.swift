import SwiftUI

/// The séance room. Left: the ritual + grid + transport. Right: the grimoire of
/// saved grooves.
struct ContentView: View {
    @StateObject private var seance = Seance()

    var body: some View {
        ZStack {
            // Smoky backdrop.
            LinearGradient(
                colors: [Phantom.void0, Phantom.void1, Phantom.void0],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            // Faint phosphor scanline vignette for the oscilloscope feel.
            RadialGradient(
                colors: [Phantom.phosphor.opacity(0.04), .clear],
                center: .init(x: 0.35, y: 0.2), startRadius: 10, endRadius: 600
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            HStack(spacing: 16) {
                mainColumn
                    .frame(minWidth: 640)
                sidebar
                    .frame(width: 268)
            }
            .padding(18)

            // Invisible key catcher for the pads.
            KeyCatcher { lane in seance.hitPad(lane) }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
        }
        .frame(minWidth: 960, minHeight: 640)
        .preferredColorScheme(.dark)
    }

    private var mainColumn: some View {
        VStack(spacing: 16) {
            header
            PhantomPanel { SeancePanel(seance: seance) }
            PhantomPanel { StepGridView(seance: seance) }
            PhantomPanel { ControlsView(seance: seance) }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Le Batteur fantôme")
                    .font(.system(size: 22, weight: .heavy, design: .serif))
                    .foregroundStyle(Phantom.bone)
                    .shadow(color: Phantom.phosphor.opacity(0.25), radius: 8)
                Text("ton batteur fantôme — appris sur ta propre main, sans nuage")
                    .font(.system(size: 11))
                    .foregroundStyle(Phantom.dust)
            }
            Spacer()
            // Engine badge — honest about which model shipped.
            HStack(spacing: 6) {
                Circle().fill(Phantom.phosphor).frame(width: 6, height: 6)
                Text(seance.usedEngineNote)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Phantom.dust)
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(Phantom.smoke))
        }
    }

    private var sidebar: some View {
        VStack(spacing: 16) {
            PhantomPanel { SavedGroovesView(seance: seance) }
            PhantomPanel { legend }
            Spacer(minLength: 0)
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lire la grille").font(.system(size: 12, weight: .semibold)).foregroundStyle(Phantom.bone)
            legendRow(filled: true, "Ce que le fantôme joue")
            legendRow(filled: false, "Ta frappe d'origine")
            Divider().overlay(Color.white.opacity(0.06))
            VStack(alignment: .leading, spacing: 5) {
                shortcut("Espace", "jouer / arrêter")
                shortcut("R", "nouvelle prise")
                shortcut("T", "roulement (fill)")
                shortcut("F G D J K", "frapper les pads")
            }
        }
    }

    private func legendRow(filled: Bool, _ text: String) -> some View {
        HStack(spacing: 8) {
            if filled {
                RoundedRectangle(cornerRadius: 4).fill(Phantom.laneTint(.kick).opacity(0.8))
                    .frame(width: 16, height: 16)
                    .shadow(color: Phantom.laneTint(.kick).opacity(0.4), radius: 3)
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Phantom.laneTint(.kick).opacity(0.5), lineWidth: 1.5)
                    .frame(width: 16, height: 16)
            }
            Text(text).font(.system(size: 11)).foregroundStyle(Phantom.dust)
        }
    }

    private func shortcut(_ key: String, _ desc: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(Phantom.bone)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5).fill(Phantom.smokeUp))
            Text(desc).font(.system(size: 11)).foregroundStyle(Phantom.dust)
            Spacer()
        }
    }
}

#Preview {
    ContentView()
}
