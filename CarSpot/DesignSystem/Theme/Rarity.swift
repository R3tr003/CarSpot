import SwiftUI

/// La rarità è la spina dorsale del sistema visivo: colore, fondo e materiale di ogni carta.
/// Materiale della carta per rarità: opaca, bordo metallico, bordo foil, foil intero.
enum RarityFinish: Sendable {
    case matte, metalEdge, foilEdge, fullFoil
}

enum Rarity: String, CaseIterable, Identifiable, Codable {
    case comune = "Comune"
    case rara = "Rara"
    case epica = "Epica"
    case leggendaria = "Leggendaria"

    var id: String { rawValue }

    /// Nome mostrato all'utente. `rawValue` resta l'identificatore salvato (SwiftData, cloud).
    var displayName: LocalizedStringResource {
        switch self {
        case .comune: "Comune"
        case .rara: "Rara"
        case .epica: "Epica"
        case .leggendaria: "Leggendaria"
        }
    }

    /// Come `displayName`, ma già risolto in `String` (VoiceOver, annunci).
    var localizedName: String { String(localized: displayName) }

    /// Un colore per rarità, uguale nei due temi (bordi, badge, pallini, riflessi). Niente arcobaleno.
    var color: Color {
        switch self {
        case .comune:      return Color(hex: 0xA7B0BE)
        case .rara:        return Color(hex: 0x3D8EFF)
        case .epica:       return Color(hex: 0xA259FF)
        case .leggendaria: return Color(hex: 0xF6B91F)
        }
    }

    /// Fondo pieno della carta: pastello chiaro anche in scuro (la carta forza lo schema chiaro,
    /// così testo e token dentro la carta usano i valori chiari). Sostituisce il vecchio velo.
    var cardSurface: Color {
        switch self {
        case .comune:      return Color(hex: 0xE4E7EC)
        case .rara:        return Color(hex: 0xCFE2FF)
        case .epica:       return Color(hex: 0xE7D8FF)
        case .leggendaria: return Color(hex: 0xFFE6A1)
        }
    }

    /// Bordo metallico: tono scuro e luce che scorre con l'inclinazione.
    var edgeShade: Color { color.mix(with: .black, by: 0.18) }
    var edgeHighlight: Color { color.mix(with: .white, by: 0.5) }

    /// Seconda tinta del foil: solo la Leggendaria ha un'iridescenza discreta oro → rosa
    /// (stessa famiglia calda, mai arcobaleno).
    var foilAccent: Color? {
        self == .leggendaria ? Color(hex: 0xFF8A6B) : nil
    }

    /// Il colore di rarità come TESTO o glifo (icone, barre sottili): ≥ 4,5:1 sui fondi del tema
    /// e, in chiaro, anche sul `cardSurface` della sua carta. I riempimenti restano con `color`.
    var inkColor: Color {
        let (light, dark): (UInt32, UInt32) = switch self {
        case .comune: (0x4F5866, 0xB8C0CC)
        case .rara: (0x1453B8, 0x6FAEFF)
        case .epica: (0x6A2BC4, 0xC391FF)
        case .leggendaria: (0x7A4F00, 0xF7C445)
        }
        let l = UIColor(Color(hex: light)), d = UIColor(Color(hex: dark))
        return Color(UIColor { $0.userInterfaceStyle == .light ? l : d })
    }

    /// Monocromo: resta per i chiamanti che vogliono un `[Color]`.
    var gradient: [Color] { [color] }

    var primary: Color { color }

    /// Finitura della carta: la rarità si riconosce dal materiale, non da un alone.
    var finish: RarityFinish {
        switch self {
        case .comune: .matte
        case .rara: .metalEdge
        case .epica: .foilEdge
        case .leggendaria: .fullFoil
        }
    }

    var linearGradient: LinearGradient {
        LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Legendary cards earn the reactive holographic foil treatment.
    var isFoil: Bool { self == .leggendaria || self == .epica }

    var symbol: String {
        switch self {
        case .comune: return "circle"
        case .rara: return "diamond"
        case .epica: return "hexagon"
        case .leggendaria: return "crown"
        }
    }
}
