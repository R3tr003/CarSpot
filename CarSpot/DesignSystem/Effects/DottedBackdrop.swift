import SwiftUI

/// Animated dotted-grid backdrop (Flighty-style) — a soft light sweeps across a
/// field of dots. Used behind the login and onboarding screens.
struct DottedBackdrop: View {
    /// Neutro di default: i puntini non portano colore.
    var tint: Color = CSColor.inkSecondary
    var spacing: CGFloat = 26
    /// Fermo quando non si vede (resta in gerarchia con opacità 0).
    var isPaused = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    private static let lightLevels = 12

    var body: some View {
        // 30 fps, fermo con Reduce Motion o app non attiva.
        // Sul chiaro i puntini a riposo partono più visibili (il 5% sparirebbe sul grigio).
        let floor = colorScheme == .light ? 0.14 : 0.05
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: isPaused || reduceMotion || scenePhase != .active)) { timeline in
            Canvas { context, size in
                let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                let cx = size.width * 0.5 + cos(t * 0.45) * size.width * 0.28
                let cy = size.height * 0.42 + sin(t * 0.6) * size.height * 0.18

                let cols = Int(size.width / spacing) + 2
                let rows = Int(size.height / spacing) + 2
                // Un riempimento per livello di luce, non uno per puntino (~600 a frame sul main thread).
                var levels = Array(repeating: Path(), count: Self.lightLevels)
                for r in 0..<rows {
                    for c in 0..<cols {
                        let x = CGFloat(c) * spacing
                        let y = CGFloat(r) * spacing
                        let d = hypot(x - cx, y - cy)
                        let glow = max(0, 1 - d / 320)
                        let radius = 0.9 + glow * 1.8
                        let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                        levels[Int(glow * Double(Self.lightLevels - 1))].addEllipse(in: rect)
                    }
                }
                for (level, dots) in levels.enumerated() {
                    let glow = Double(level) / Double(Self.lightLevels - 1)
                    context.fill(dots, with: .color(.white.opacity(floor + glow * 0.55)))
                }
            }
        }
        // Tinta fuori dal Canvas: così il cambio di colore si anima senza ridisegnare.
        .colorMultiply(tint)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    ZStack { CSColor.base; DottedBackdrop() }.ignoresSafeArea()
}
