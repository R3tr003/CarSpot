import SwiftUI

/// Palette "Carte chiare": ogni token è dinamico e segue lo schema dell'ambiente.
/// Dentro le carte lo schema è forzato a chiaro (le carte restano pastello anche in scuro).
enum CSColor {

    // Palette "Carte chiare" (2026-11-11): fondi neutri caldi, mai blu-nero né #000;
    // il colore lo portano le carte (fondo pastello per rarità) e l'accento rosa.

    // MARK: Fondi
    /// Il fondo più profondo: nero caldo in scuro, avorio in chiaro.
    static let base = adaptive(light: 0xF3EFE7, dark: 0x100F0E)
    /// Fogli e sezioni raggruppate (come `group`).
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x2A2622)
    /// Superficie rialzata (come `hero`).
    static let elevated = adaptive(light: 0xFFFFFF, dark: 0x37322C)

    // MARK: Superfici a gradini (scuro: più chiaro = più in alto, ≥ 0,04 di luminosità OKLCH
    // fra gradini vicini; chiaro: avorio sotto, bianco con ombra morbida sopra)
    /// Fondo del pannello di sistema con le tab.
    static let panel = adaptive(light: 0xF3EFE7, dark: 0x161412)
    /// Gruppi di righe, statistiche, liste.
    static let group = adaptive(light: 0xFFFFFF, dark: 0x2A2622)
    /// Il blocco principale di una schermata.
    static let hero = adaptive(light: 0xFFFFFF, dark: 0x37322C)
    /// Elementi dentro una superficie: icone, tracce, chip non selezionati.
    static let nested = adaptive(light: 0xECE6DB, dark: 0x433D37)
    /// Divisori tra righe di una superficie.
    static let divider = adaptive(light: .black.withAlphaComponent(0.08), dark: .white.withAlphaComponent(0.11))

    // MARK: Inchiostri (≥ 4,5:1 su base, group, hero e nested in entrambi i temi)
    static let ink = adaptive(light: 0x151311, dark: 0xF6F3EF)
    static let inkSecondary = adaptive(light: 0x55504A, dark: 0xC2BCB4)
    /// Ok anche per testo piccolo: ≥ 4,5:1 su `nested` e sul vetro.
    static let inkTertiary = adaptive(light: 0x655F58, dark: 0xB1AAA2)
    /// Testo sopra i riempimenti `accent` (pulsante principale, chip scelti, avatar).
    static let inkInverse = adaptive(light: 0xFFFFFF, dark: 0x0D0C0B)
    /// Sempre scuro: testo e glifi sopra i colori di rarità e sulle carte pastello.
    static let inkOnBright = Color(hex: 0x0B0C0F)

    // MARK: Accento — scelto in Impostazioni (default rosa), lontano dalle tonalità delle rarità
    /// L'unico accento: azioni, stato attivo, progresso e premi (PE, serie). Letto da
    /// `AccentStore` (osservabile): le view che lo usano si ridisegnano quando cambia.
    @MainActor static var accent: Color { AccentStore.shared.color }
    /// Fondo del pulsante "Accedi con Apple": bianco sul nero, nero sul chiaro (come quello di sistema).
    static let appleButton = adaptive(light: 0x000000, dark: 0xFFFFFF)
    /// Errori (anche non bloccanti) e azioni distruttive. Sempre con icona o testo: in chiaro è vicino al rosa.
    static let danger = adaptive(light: 0xB42318, dark: 0xFF8A70)
    /// Oro di CarSpot Pro: solo anello e stellina sull'avatar di chi è Pro (≥ 3:1 sui fondi,
    /// diverso dall'oro della Leggendaria, che resta delle carte).
    static let pro = adaptive(light: 0xA87A00, dark: 0xF2C14E)
    /// Stato completato (obiettivi fatti, conferme).
    static let success = adaptive(light: 0x16773F, dark: 0x3FD07F)

    // MARK: Hairlines & strokes
    static let hairline = adaptive(light: .black.withAlphaComponent(0.10), dark: .white.withAlphaComponent(0.11))
    static let specular = adaptive(light: .white.withAlphaComponent(0.8), dark: .white.withAlphaComponent(0.35))

    // MARK: Colori dinamici

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        adaptive(light: UIColor(hex: light), dark: UIColor(hex: dark))
    }

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

private extension UIColor {
    /// Stessi componenti sRGB di `Color(hex:)`: il tema scuro resta identico.
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
