import SwiftUI
import Observation

/// Accento scelto in Impostazioni: quattro preset (default Ciano, il colore dell'icona) più un colore libero (`AccentStore.customHex`,
/// qualsiasi tinta: decisione utente 2026-11-12). Ognuno ≥ 4,5:1 come testo sulle superfici
/// e sotto l'etichetta del pulsante, in chiaro e in scuro: il colore libero viene schiarito o
/// scurito da `readable(_:)` finché ci arriva.
enum AccentChoice: String, CaseIterable, Identifiable {
    case ciano, rosa, lime, acqua, grafite

    /// Chiave in `UserDefaults`.
    static let storageKey = "accent"

    /// Preset offerti in Impostazioni. Acqua (troppo vicino a Ciano) non si offre più, ma resta
    /// valido per chi l'aveva già scelto (decisione utente 2026-12-19).
    static let allCases: [AccentChoice] = [.ciano, .rosa, .lime, .grafite]

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .ciano: "Ciano"
        case .rosa: "Rosa"
        case .lime: "Lime"
        case .acqua: "Acqua"
        case .grafite: "Grafite"
        }
    }

    /// Tinte del preset (chiaro, scuro).
    nonisolated var hexes: (light: UInt32, dark: UInt32) {
        switch self {
        // Ciano dell'icona (`AppIcon.icon`, #12C3E8) in scuro; in chiaro `readable` lo scurisce.
        case .ciano: (0x0A6B80, 0x12C3E8)
        case .rosa: (0xB8125A, 0xFF84AE)
        case .lime: (0x456B00, 0xD4FF3A)
        case .acqua: (0x006A66, 0x3DD8D0)
        case .grafite: (0x151311, 0xF6F3EF)
        }
    }

    /// Colori dinamici precalcolati (chiaro, scuro): uno solo per scelta, non uno per lettura.
    private static let colors: [AccentChoice: Color] = Dictionary(uniqueKeysWithValues: (allCases + [.acqua]).map { choice in
        (choice, CSColor.adaptive(light: choice.hexes.light, dark: choice.hexes.dark))
    })

    var color: Color { Self.colors[self] ?? .accentColor }

    /// Stesso colore a meno degli arrotondamenti fra spazi colore (±3 per canale).
    nonisolated static func isClose(_ a: UInt32, _ b: UInt32) -> Bool {
        [16, 8, 0].allSatisfy { shift in
            abs(Int((a >> shift) & 0xFF) - Int((b >> shift) & 0xFF)) <= 3
        }
    }

    // MARK: Colore libero

    /// Fondi con meno contrasto per l'accento: `nested` chiaro e `nested` scuro.
    private static let lightFloor: UInt32 = 0xECE6DB
    private static let darkCeiling: UInt32 = 0x433D37

    /// Stessa tinta, scurita (chiaro) o schiarita (scuro) a passi del 5% finché fa ≥ 4,5:1
    /// sul fondo più vicino. Così regge anche come fondo sotto `inkInverse` (bianco / quasi nero).
    nonisolated static func readable(_ hex: UInt32) -> (light: UInt32, dark: UInt32) {
        (adjust(hex, toward: 0x000000, against: lightFloor), adjust(hex, toward: 0xFFFFFF, against: darkCeiling))
    }

    nonisolated static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private nonisolated static func adjust(_ hex: UInt32, toward target: UInt32, against background: UInt32) -> UInt32 {
        for step in 0...20 {
            let mixed = mix(hex, target, Double(step) / 20)
            if contrast(mixed, background) >= 4.5 { return mixed }
        }
        return target
    }

    private nonisolated static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        [16, 8, 0].reduce(0) { result, shift in
            let ca = Double((a >> shift) & 0xFF), cb = Double((b >> shift) & 0xFF)
            return result | (UInt32((ca + (cb - ca) * t).rounded()) << shift)
        }
    }

    /// Luminanza relativa WCAG (sRGB).
    private nonisolated static func luminance(_ hex: UInt32) -> Double {
        let lin = [16, 8, 0].map { shift -> Double in
            let c = Double((hex >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
    }
}

/// L'accento corrente. Osservabile: leggere `CSColor.accent` dentro un `body` crea la
/// dipendenza, quindi al cambio le view si ridisegnano subito (un `UIColor` dinamico da
/// solo si rivaluterebbe solo al cambio di tema).
@MainActor @Observable
final class AccentStore {
    static let shared = AccentStore()

    /// Chiave in `UserDefaults` del colore libero (sRGB 0xRRGGBB).
    static let customKey = "accentCustom"

    /// Preset scelto: sceglierlo toglie il colore libero.
    var choice: AccentChoice {
        didSet {
            UserDefaults.standard.set(choice.rawValue, forKey: AccentChoice.storageKey)
            customHex = nil
        }
    }

    /// Colore libero dal selettore; `nil` = vale il preset.
    var customHex: UInt32? {
        didSet {
            if let customHex {
                UserDefaults.standard.set(Int(customHex), forKey: Self.customKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.customKey)
            }
            customColor = customHex.map(Self.makeColor)
        }
    }

    private var customColor: Color?

    var color: Color { customColor ?? choice.color }

    /// Identità della scelta corrente (preset o colore libero), per `.task(id:)` e feedback.
    var key: String { customHex.map { String($0, radix: 16) } ?? choice.rawValue }

    private init() {
        choice = UserDefaults.standard.string(forKey: AccentChoice.storageKey)
            .flatMap(AccentChoice.init(rawValue:)) ?? .ciano
        if let saved = UserDefaults.standard.object(forKey: Self.customKey) as? Int {
            customHex = UInt32(truncatingIfNeeded: saved) & 0xFFFFFF
            customColor = customHex.map(Self.makeColor)
        }
    }

    private static func makeColor(_ hex: UInt32) -> Color {
        let (light, dark) = AccentChoice.readable(hex)
        return CSColor.adaptive(light: light, dark: dark)
    }
}
