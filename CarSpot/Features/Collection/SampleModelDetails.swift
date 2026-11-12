import Foundation

extension CatalogIndex {
    /// Scheda del modello. In debug, con `-sampleDetails YES`, i modelli senza scheda ne
    /// ricevono una d'esempio (sempre la stessa per modello) finché i dati veri non arrivano.
    func detailsOrSample(ofModel modelId: String) -> CatalogModelDetails? {
        if let details = details(ofModel: modelId) { return details }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "sampleDetails") {
            let samples = CatalogModelDetails.samples(modelId: modelId)
            // Somma dei caratteri, non `hashValue`: stabile tra un avvio e l'altro.
            return samples[modelId.unicodeScalars.reduce(0) { $0 + Int($1.value) } % samples.count]
        }
        #endif
        return nil
    }
}

#if DEBUG
extension CatalogModelDetails {
    /// Tre schede finte: completa (verificata), parziale (stimata), minima. I testi dicono
    /// che sono esempi, così non passano per dati veri.
    static func samples(modelId: String) -> [CatalogModelDetails] {
        [
            CatalogModelDetails(
                modelId: modelId, segment: .c, powertrains: [.petrol, .diesel, .plugInHybrid],
                powerKwMin: 81, powerKwMax: 235, topSpeedKmh: 250, accelerationS: 5.6,
                lengthMm: 4284, weightKg: 1360, seats: 5, priceEurFrom: 27_500, unitsBuilt: 3_700_000,
                designer: "Centro Stile (esempio)", builtIn: ["DE", "BR", "ZA"],
                generations: [
                    .init(name: "Prima serie", code: "A1", yearStart: 1998, yearEnd: 2005),
                    .init(name: "Seconda serie", code: "A2", yearStart: 2005, yearEnd: 2012),
                    .init(name: "Terza serie", code: "A3", yearStart: 2012, yearEnd: 2019),
                    .init(name: "Quarta serie", code: "A4", yearStart: 2019, yearEnd: nil)
                ],
                descriptionIt: "Scheda d'esempio. Compatta a cinque porte nata per la famiglia, cresciuta generazione dopo generazione fino a diventare il riferimento della sua categoria, con versioni sportive e ibride plug-in.",
                descriptionEn: "Sample sheet. A five-door family compact that grew generation after generation into the benchmark of its class, with sporty and plug-in hybrid versions.",
                funFactIt: "Esempio: il primo prototipo fu provato di notte per non farsi vedere dai fotografi.",
                funFactEn: "Sample: the first prototype was tested at night to keep it away from photographers.",
                dataQuality: "verified", updatedAt: .now
            ),
            CatalogModelDetails(
                modelId: modelId, segment: .s, powertrains: [.electric],
                powerKwMin: 320, powerKwMax: 480, topSpeedKmh: 260, accelerationS: 2.9,
                lengthMm: nil, weightKg: 2150, seats: 4, priceEurFrom: nil, unitsBuilt: nil,
                designer: nil, builtIn: ["US"],
                generations: [.init(name: "Prima serie", code: nil, yearStart: 2021, yearEnd: nil)],
                descriptionIt: "Scheda d'esempio con dati stimati: sportiva elettrica a quattro posti, potenza diversa a seconda della versione.",
                descriptionEn: nil, funFactIt: nil, funFactEn: nil,
                dataQuality: "estimated", updatedAt: .now
            ),
            CatalogModelDetails(
                modelId: modelId, segment: nil, powertrains: [.petrol],
                powerKwMin: nil, powerKwMax: 51, topSpeedKmh: nil, accelerationS: nil,
                lengthMm: nil, weightKg: nil, seats: nil, priceEurFrom: nil, unitsBuilt: nil,
                designer: nil, builtIn: [], generations: [],
                descriptionIt: nil, descriptionEn: nil,
                funFactIt: "Scheda d'esempio minima: solo potenza, alimentazione e questa curiosità.",
                funFactEn: "Minimal sample sheet: only power, fuel and this fun fact.",
                dataQuality: "verified", updatedAt: .now
            )
        ]
    }
}
#endif
