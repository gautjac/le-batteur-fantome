import SwiftUI

/// The séance palette: near-black smoke, a single phosphor-green accent that
/// glows like an oscilloscope, and warm bone for text. Everything else is
/// restraint — one accent, lots of dark.
enum Phantom {
    static let void0    = Color(red: 0.043, green: 0.047, blue: 0.055)   // deepest
    static let void1    = Color(red: 0.066, green: 0.073, blue: 0.085)
    static let smoke    = Color(red: 0.105, green: 0.116, blue: 0.133)
    static let smokeUp  = Color(red: 0.145, green: 0.158, blue: 0.180)
    static let bone     = Color(red: 0.886, green: 0.882, blue: 0.847)
    static let dust     = Color(red: 0.545, green: 0.560, blue: 0.580)

    /// The single phosphor accent.
    static let phosphor = Color(red: 0.38, green: 0.98, blue: 0.62)
    static let phosphorDim = Color(red: 0.20, green: 0.52, blue: 0.34)

    // Per-lane tints, all kept within the smoky world (the phosphor stays the
    // star — lanes are muted variations so the grid reads but doesn't shout).
    static func laneTint(_ lane: Lane) -> Color {
        switch lane {
        case .kick:  return Color(red: 0.95, green: 0.55, blue: 0.38) // ember
        case .snare: return Color(red: 0.86, green: 0.83, blue: 0.55) // brass
        case .hat:   return Color(red: 0.55, green: 0.82, blue: 0.95) // cold steel
        case .perc:  return Color(red: 0.80, green: 0.58, blue: 0.95) // violet
        }
    }
}

/// A reusable smoky panel.
struct PhantomPanel<Content: View>: View {
    var content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }
    var body: some View {
        content()
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Phantom.smoke)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.04), lineWidth: 1)
                    )
            )
    }
}
