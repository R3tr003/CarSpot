import Foundation

/// Scheda di un modello del catalogo (`public.car_model_details`, migration 0016): dati tecnici,
/// generazioni, descrizione e curiosità. Facoltativa: molti modelli non ce l'hanno ancora, e ogni
/// campo può mancare. Gli indizi visivi e le fonti restano sul server (servono al riconoscimento).
struct CatalogModelDetails: Codable, Sendable, Hashable {
    /// Segmento europeo: A citycar … F lusso, J SUV, M monovolume, S sportiva.
    enum Segment: String, Codable, Sendable, CaseIterable { case a = "A", b = "B", c = "C", d = "D", e = "E", f = "F", j = "J", m = "M", s = "S" }

    enum Powertrain: String, Codable, Sendable, CaseIterable {
        case petrol, diesel, hybrid
        case plugInHybrid = "plug_in_hybrid"
        case electric, hydrogen, lpg, cng
    }

    struct Generation: Codable, Sendable, Hashable {
        let name: String
        let code: String?
        let yearStart: Int?
        let yearEnd: Int?
    }

    let modelId: String
    let segment: Segment?
    let powertrains: [Powertrain]
    let powerKwMin: Int?
    let powerKwMax: Int?
    let topSpeedKmh: Int?
    /// 0-100 km/h in secondi, della versione più veloce.
    let accelerationS: Double?
    let lengthMm: Int?
    let weightKg: Int?
    let seats: Int?
    /// Prezzo di listino da nuova, indicativo.
    let priceEurFrom: Int?
    let unitsBuilt: Int?
    let designer: String?
    /// Paesi di produzione (ISO 3166-1 alpha-2).
    let builtIn: [String]
    let generations: [Generation]
    let descriptionIt: String?
    let descriptionEn: String?
    let funFactIt: String?
    let funFactEn: String?
    /// "verified" = numeri da una fonte; "estimated" = stima da ricontrollare.
    let dataQuality: String
    let updatedAt: Date

    /// Testo nella lingua dell'app (inglese per tutto tranne l'italiano), col ripiego sull'altra.
    func description(for languageCode: String?) -> String? {
        languageCode == "it" ? (descriptionIt ?? descriptionEn) : (descriptionEn ?? descriptionIt)
    }

    func funFact(for languageCode: String?) -> String? {
        languageCode == "it" ? (funFactIt ?? funFactEn) : (funFactEn ?? funFactIt)
    }

    /// Potenza in CV (1 kW = 1,36 CV), arrotondata.
    static func horsepower(kw: Int) -> Int { Int((Double(kw) * 1.35962).rounded()) }
}
