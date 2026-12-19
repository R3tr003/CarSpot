import Testing
@testable import CarSpot

/// Il colore libero dell'accento resta ≥ 4,5:1 su tutte le superfici, anche con tinte estreme.
struct AccentReadableTests {
    /// Superfici chiare e scure dove l'accento fa da testo (base, hero, nested).
    private let lightSurfaces: [UInt32] = [0xF3EFE7, 0xFFFFFF, 0xECE6DB]
    private let darkSurfaces: [UInt32] = [0x100F0E, 0x2A2622, 0x37322C, 0x433D37]

    @Test(arguments: [0xFFFFFF, 0x000000, 0xFFFF00, 0x00FFFF, 0x0000FF, 0x7F7F7F, 0xFF0000] as [UInt32])
    func readableOnEverySurface(hex: UInt32) {
        let (light, dark) = AccentChoice.readable(hex)
        for surface in lightSurfaces { #expect(AccentChoice.contrast(light, surface) >= 4.5) }
        for surface in darkSurfaces { #expect(AccentChoice.contrast(dark, surface) >= 4.5) }
        // Fondo del pulsante principale sotto `inkInverse` (bianco in chiaro, quasi nero in scuro).
        #expect(AccentChoice.contrast(light, 0xFFFFFF) >= 4.5)
        #expect(AccentChoice.contrast(dark, 0x0D0C0B) >= 4.5)
    }

    @Test func readableColorIsUnchanged() {
        // Il rosa di default passa già: niente correzioni.
        #expect(AccentChoice.readable(0xB8125A).light == 0xB8125A)
    }

    @Test func cyanMatchesAppIcon() {
        // Il preset Ciano è il colore dell'icona reso leggibile, non una tinta scelta a mano.
        let (light, dark) = AccentChoice.readable(0x12C3E8)
        #expect(AccentChoice.ciano.hexes.light == light)
        #expect(AccentChoice.ciano.hexes.dark == dark)
    }
}
