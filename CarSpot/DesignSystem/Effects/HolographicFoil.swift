import SwiftUI

/// Foil reattivo: una banda di luce diagonale del colore della rarità (più un filo di luce
/// al centro) che scorre sulla carta quando la inclini. Con `accent` la banda vira da un
/// colore all'altro (iridescenza discreta della Leggendaria); mai arcobaleno.
/// `wash` aggiunge un velo uniforme del colore (foil su tutta la carta); `roll`/`pitch`
/// sono l'inclinazione normalizzata -1...1.
struct HolographicFoil: View {
    var color: Color
    var accent: Color? = nil
    var roll: Double
    var pitch: Double
    var strength: Double = 1
    var wash: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Riduci movimento: foil fermo, nessuna reazione all'inclinazione.
        let r = reduceMotion ? 0 : roll
        let p = reduceMotion ? 0 : pitch
        // Spostamento della banda lungo la diagonale.
        let shift = r * 0.5 + p * 0.25
        let tail = accent ?? color

        ZStack {
            if wash > 0 {
                color.opacity(wash * strength)
            }
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.25),
                    .init(color: color.opacity(0.16 * strength), location: 0.40),
                    .init(color: CSColor.specular.opacity(0.85 * strength), location: 0.50),
                    .init(color: tail.opacity(0.22 * strength), location: 0.60),
                    .init(color: .clear, location: 0.78)
                ],
                startPoint: UnitPoint(x: shift, y: shift),
                endPoint: UnitPoint(x: 1 + shift, y: 1 + shift)
            )
        }
        // Su fondo scuro la luce si somma; su fondo chiaro "screen" non si vedrebbe.
        .blendMode(colorScheme == .dark ? .screen : .multiply)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    ZStack {
        CSColor.base
        HolographicFoil(color: Rarity.leggendaria.color, accent: Rarity.leggendaria.foilAccent,
                        roll: 0.3, pitch: 0, strength: 1, wash: 0.1)
            .frame(width: 240, height: 340)
            .background(CSColor.hero)
    }
}
