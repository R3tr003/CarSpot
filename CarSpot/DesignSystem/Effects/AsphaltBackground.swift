import SwiftUI

/// Fondo neutro dell'app: il nero caldo (o l'avorio) più una grana fine, così le
/// superfici non sembrano piatte. Niente velature colorate: il colore sta nelle carte.
struct AsphaltBackground: View {
    var body: some View {
        ZStack {
            CSColor.base
            GrainOverlay(opacity: 0.05)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Procedural film grain rendered with Canvas — adds tactile texture cheaply.
struct GrainOverlay: View {
    var opacity: Double = 0.06

    var body: some View {
        Canvas { context, size in
            // Seed fisso: il grano resta identico a ogni re-render.
            var generator = SplitMix64(seed: 0xC0FFEE)
            let count = Int(size.width * size.height / 900)
            for _ in 0..<count {
                let x = Double.random(in: 0...size.width, using: &generator)
                let y = Double.random(in: 0...size.height, using: &generator)
                let s = Double.random(in: 0.4...1.1, using: &generator)
                let rect = CGRect(x: x, y: y, width: s, height: s)
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.5)))
            }
        }
        .opacity(opacity)
        .blendMode(.overlay)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Generatore deterministico (SplitMix64) per il grano.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

#Preview {
    AsphaltBackground()
}
