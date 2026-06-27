import SwiftUI

/// The grimoire: locally-saved grooves (seed + ghost + settings). Rappel one and
/// the séance restores exactly that feel.
struct SavedGroovesView: View {
    @ObservedObject var seance: Seance
    @State private var newName: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "books.vertical.fill").foregroundStyle(Phantom.phosphor.opacity(0.8))
                Text("Le grimoire").font(.system(size: 13, weight: .semibold)).foregroundStyle(Phantom.bone)
                Spacer()
                Text("\(seance.savedGrooves.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Phantom.dust)
            }

            // Save current.
            HStack(spacing: 8) {
                TextField("Nommer ce groove…", text: $newName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Phantom.bone)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Phantom.void1))
                    .onSubmit(commitSave)
                Button(action: commitSave) {
                    Image(systemName: "square.and.arrow.down.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.black.opacity(0.85))
                        .frame(width: 36, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Phantom.phosphor.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .help("Enregistrer le groove actuel")
            }

            Divider().overlay(Color.white.opacity(0.06))

            if seance.savedGrooves.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Phantom.dust.opacity(0.5))
                    Text("Aucun groove gardé")
                        .font(.system(size: 11))
                        .foregroundStyle(Phantom.dust)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(seance.savedGrooves) { groove in
                            grooveRow(groove)
                        }
                    }
                }
            }
        }
    }

    private func commitSave() {
        seance.saveCurrent(name: newName)
        newName = ""
    }

    private func grooveRow(_ groove: SavedGroove) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(groove.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Phantom.bone)
                    .lineLimit(1)
                Text("\(Int(groove.bpm)) BPM · \(groove.ghost.hitCount) coups")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Phantom.dust)
            }
            Spacer()
            Button { seance.load(groove) } label: {
                Image(systemName: "arrow.up.forward.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Phantom.phosphor.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("Rappeler ce groove")
            Button { seance.delete(groove) } label: {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(Phantom.dust.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("Supprimer")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Phantom.void1))
    }
}
