import Foundation
import Testing
@testable import CarSpot

/// Rarità delle carte: dati veri della scheda quando ci sono, elenchi di ripiego altrimenti.
struct RarityEngineTests {

    /// Scheda minima dal JSON (robusta a campi facoltativi nuovi).
    private func details(segment: String? = nil, price: Int? = nil, units: Int? = nil,
                         kwMax: Int? = nil, topSpeed: Int? = nil) throws -> CatalogModelDetails {
        var json: [String: Any] = [
            "modelId": "test", "powertrains": [], "builtIn": [], "generations": [],
            "dataQuality": "estimated", "updatedAt": "2026-11-06T00:12:29Z",
        ]
        if let segment { json["segment"] = segment }
        if let price { json["priceEurFrom"] = price }
        if let units { json["unitsBuilt"] = units }
        if let kwMax { json["powerKwMax"] = kwMax }
        if let topSpeed { json["topSpeedKmh"] = topSpeed }
        let data = try JSONSerialization.data(withJSONObject: json)
        return try CatalogJSON.decoder.decode(CatalogModelDetails.self, from: data)
    }

    private func rarity(_ make: String, _ model: String, year: Int? = nil,
                        details: CatalogModelDetails? = nil) -> Rarity {
        RarityEngine.assess(make: make, model: model, year: year, details: details).rarity
    }

    @Test("Classe G almeno Rara, G 63 Epica") func classeG() throws {
        // Scheda vera della Classe G: SUV (J), potenza massima della G 63.
        let g = try details(segment: "J", kwMax: 463)
        #expect(rarity("Mercedes-Benz", "Classe G", year: 2020, details: g) == .rara)
        #expect(rarity("Mercedes-Benz", "G-Class") == .rara)
        #expect(rarity("Mercedes-Benz", "G 500") == .rara)
        #expect(rarity("Mercedes-Benz", "AMG G 63", year: 2020) == .epica)
    }

    @Test("Mercedes comune resta Comune nonostante la versione AMG") func mercedesComune() throws {
        // Classe A: 310 kW è la A 45, non deve trascinare il modello.
        let a = try details(segment: "C", kwMax: 310)
        #expect(rarity("Mercedes-Benz", "Classe A", year: 2019, details: a) == .comune)
    }

    @Test("Panda Comune") func panda() throws {
        #expect(rarity("Fiat", "Panda") == .comune)
        #expect(rarity("Fiat", "Panda", year: 2015, details: try details(segment: "A", kwMax: 74)) == .comune)
    }

    @Test("Golf GTI Rara, Golf Comune") func golf() {
        #expect(rarity("Volkswagen", "Golf GTI", year: 2020) == .rara)
        #expect(rarity("Volkswagen", "Golf", year: 2020) == .comune)
        #expect(rarity("Mini", "Cooper S", year: 2018) == .rara)
        #expect(rarity("Abarth", "595 Competizione", year: 2020) == .rara)
        // Parole intere: "rs" non deve scattare dentro "Corsa".
        #expect(rarity("Opel", "Corsa", year: 2020) == .comune)
    }

    @Test("911 Rara, GT3 Epica") func porsche911() throws {
        // La 911 ha versioni da 515 kW (Turbo S): la potenza massima non basta a farla Epica.
        let p911 = try details(segment: "S", kwMax: 515, topSpeed: 340)
        #expect(rarity("Porsche", "911", year: 2019, details: p911) == .rara)
        #expect(rarity("Porsche", "911 GT3", year: 2019) == .epica)
    }

    @Test("Ferrari Epica, F40 Leggendaria") func ferrari() {
        #expect(rarity("Ferrari", "Roma", year: 2021) == .epica)
        #expect(rarity("Ferrari", "F40", year: 1990) == .leggendaria)
    }

    @Test("Hypercar dalla marca, non dalla potenza") func bugatti() throws {
        #expect(rarity("Bugatti", "Chiron", year: 2018) == .leggendaria)
        #expect(rarity("Rimac Automobili", "Nevera", year: 2022) == .leggendaria)
        // La Corvette ha la ZR1 da 793 kW: la potenza massima non la fa hypercar.
        let corvette = try details(segment: "S", kwMax: 793, topSpeed: 375)
        #expect(rarity("Chevrolet", "Corvette", year: 2026, details: corvette) == .rara)
    }

    @Test("Prezzo e esemplari dalla scheda") func schedaDati() throws {
        #expect(rarity("Sconosciuta", "X", year: 2020, details: try details(price: 200_000)) == .epica)
        #expect(rarity("Sconosciuta", "X", year: 2020, details: try details(units: 500)) == .leggendaria)
        #expect(rarity("Sconosciuta", "X", year: 2020, details: try details(units: 30_000)) == .rara)
        #expect(rarity("Sconosciuta", "X", year: 2020, details: try details(segment: "F")) == .rara)
    }

    @Test("Auto d'epoca salgono") func epoca() {
        #expect(rarity("Fiat", "500", year: 1966) == .rara)
        #expect(rarity("Fiat", "500", year: 1957) == .epica)
        #expect(rarity("Mercedes-Benz", "300 SL", year: 1955) == .leggendaria)
        #expect(rarity("Fiat", "Punto", year: 1995) == .comune)
    }

    @Test("Senza scheda: elenchi di ripiego") func ripiego() {
        #expect(rarity("Land Rover", "Defender", year: 2021) == .rara)
        #expect(rarity("Rolls-Royce", "Ghost", year: 2021) == .epica)
        #expect(rarity("Nissan", "GT-R", year: 2015) == .epica)
        #expect(rarity("Tesla", "Model 3", year: 2022) == .comune)
        #expect(rarity("Lancia", "Ypsilon", year: 2022) == .comune)
        #expect(rarity("Pagani", "Zonda", year: 2005) == .leggendaria)
    }

    @Test("Deterministico") func deterministico() {
        let a = RarityEngine.assess(make: "BMW", model: "M3", year: 2020)
        let b = RarityEngine.assess(make: "BMW", model: "M3", year: 2020)
        #expect(a.rarity == b.rarity && a.power == b.power && a.presence == b.presence)
    }
}
