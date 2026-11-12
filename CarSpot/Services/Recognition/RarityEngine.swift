import Foundation

/// Parametri di gioco (rarità, statistiche) di un'auto reale. Deterministico: la stessa auto
/// ha sempre la stessa carta. La rarità è il massimo dei "pavimenti" trovati (scheda del
/// catalogo, marca, modello iconico), poi le auto d'epoca salgono di uno o due gradini.
/// Cambiare queste regole cambia le carte nuove, non quelle già salvate (scelta utente 2026-11-11).
/// Per le auto del catalogo la rarità è decisa per versione (`car_variants.rarity`, 0020): la
/// riempie `tools/catalog/rarity.py` leggendo questi elenchi. Cambiate le regole, rilanciala.
/// Taratura: in una città europea quasi tutto è Comune; Rara premium e sportive; Epica
/// supercar, auto da 150k€+ o rare; Leggendaria hypercar, pochi esemplari, classiche importanti.
enum RarityEngine {

    struct Assessment: Sendable {
        var rarity: Rarity
        var power: Int
        var agility: Int
        var presence: Int
    }

    static func assess(make: String, model: String, year: Int?,
                       details: CatalogModelDetails? = nil) -> Assessment {
        let base = baseRarity(make: make, model: model, details: details)
        let h = stableHash((make + model).lowercased())

        // Profilo delle statistiche per classe (prima del bonus d'epoca).
        var power: Int, agility: Int, presence: Int
        switch base {
        case .epica, .leggendaria: power = 86; agility = 72; presence = 92
        case .rara: power = 70; agility = 80; presence = 66
        case .comune where cityCars.contains(CatalogText.normalize(make)):
            power = 32; agility = 92; presence = 26
        case .comune: power = 52; agility = 60; presence = 48
        }
        // Variazione deterministica (±8) perché ogni carta sembri unica.
        power = clamp(power + Int(h % 17) - 8)
        agility = clamp(agility + Int((h / 17) % 17) - 8)
        presence = clamp(presence + Int((h / 289) % 17) - 8)

        // Epoca: soglie fisse (non relative a oggi) così una carta non cambia col tempo.
        var rarity = base
        if let year {
            if year < 1960 {
                rarity = bump(rarity, by: 2); presence = clamp(presence + 14)
            } else if year <= 1986 {
                rarity = bump(rarity, by: 1); presence = clamp(presence + 6)
            }
        }
        return Assessment(rarity: rarity, power: power, agility: agility, presence: presence)
    }

    /// Scheda del modello di una carta: per id del catalogo o, se manca (motore remoto/mock,
    /// carte vecchie), abbinando marca e modello. `nil` = modello tolto o sconosciuto: ripiego.
    /// Unica strada per cattura, ricalcolo delle carte salvate e valori del server.
    static func details(make: String, model: String, year: Int, catalogModelId: String? = nil,
                        index: CatalogIndex, matcher: CatalogMatcher) -> CatalogModelDetails? {
        if let catalogModelId { return index.details(ofModel: catalogModelId) }
        switch matcher.match(make: make, model: model, year: year) {
        case .variant(let id): return index.variant(id: id).flatMap { index.details(ofModel: $0.modelId) }
        case .otherVersion(let modelId): return index.details(ofModel: modelId)
        case .unmatched: return nil
        }
    }

    /// Rarità senza il bonus d'epoca: il gradino più alto fra scheda, marca e modello.
    static func baseRarity(make: String, model: String, details: CatalogModelDetails?) -> Rarity {
        let makeKey = CatalogText.normalize(make)
        // Parole fra spazi: "g 63" trova "amg g 63" ma "classe g" non trova "classe gla".
        let text = " \(makeKey) \(CatalogText.normalize(model)) "
        func has(_ keys: Set<String>) -> Bool { keys.contains { text.contains(" \($0) ") } }

        var floor = Rarity.comune
        func raise(_ r: Rarity) { if rank(r) > rank(floor) { floor = r } }

        // Anche per prefisso: "Rimac Automobili", "Hennessey Performance Engineering".
        func isMake(in set: Set<String>) -> Bool {
            set.contains { makeKey == $0 || makeKey.hasPrefix($0 + " ") }
        }
        if isMake(in: hyperMakes) { raise(.leggendaria) }
        else if isMake(in: exoticMakes) { raise(.epica) }
        else if isMake(in: premiumMakes) { raise(.rara) }

        if has(legendaryModels) { raise(.leggendaria) }
        else if has(epicModels) { raise(.epica) }
        else if has(rareModels) { raise(.rara) }

        if let details { raise(rarity(from: details)) }
        return floor
    }

    /// Pavimento dai dati veri della scheda. Potenza e velocità no: sono della versione più
    /// spinta (Classe E 450 kW per la E 63, Corvette 793 kW per la ZR1) e i minimi sono
    /// spesso sbagliati. Le hypercar arrivano da marca, esemplari ed elenco iconici.
    static func rarity(from d: CatalogModelDetails) -> Rarity {
        var r = Rarity.comune
        func raise(_ x: Rarity) { if rank(x) > rank(r) { r = x } }

        if let price = d.priceEurFrom {
            if price >= 1_000_000 { raise(.leggendaria) }
            else if price >= 150_000 { raise(.epica) }
            else if price >= 80_000 { raise(.rara) }
        }
        if let units = d.unitsBuilt, units > 0 {
            if units <= 1_000 { raise(.leggendaria) }
            else if units <= 10_000 { raise(.epica) }
            else if units <= 50_000 { raise(.rara) }
        }
        if d.segment == .s || d.segment == .f { raise(.rara) }
        return r
    }

    // MARK: - Elenchi (chiavi normalizzate con CatalogText.normalize)

    private static let hyperMakes: Set<String> = [
        "bugatti", "pagani", "koenigsegg", "rimac", "ssc", "zenvo", "hennessey", "gordon murray",
    ]
    private static let exoticMakes: Set<String> = [
        "ferrari", "lamborghini", "mclaren", "rolls royce", "bentley", "aston martin",
        "maybach", "mercedes maybach", "spyker", "de tomaso", "brabus",
    ]
    /// Premium rare per strada. Mercedes-Benz, BMW, Audi, Tesla & co. restano Comuni:
    /// in città sono ovunque; salgono solo i modelli iconici o le versioni sportive.
    private static let premiumMakes: Set<String> = [
        "porsche", "maserati", "lotus", "alpine", "jaguar", "range rover", "lexus",
        "mercedes amg", "alpina", "morgan", "caterham", "tvr", "ac", "shelby", "abarth",
    ]
    private static let cityCars: Set<String> = [
        "fiat", "renault", "toyota", "peugeot", "citroen", "opel", "dacia", "lancia",
        "kia", "hyundai", "suzuki", "smart", "seat", "skoda", "volkswagen",
    ]

    private static let legendaryModels: Set<String> = [
        "f40", "f50", "enzo", "laferrari", "288 gto", "250 gto", "monza sp1", "monza sp2", "daytona sp3",
        "carrera gt", "918", "959", "300 sl", "miura", "veneno", "sian", "centenario",
        "stratos", "037", "delta s4", "lfa", "mc12", "gt40", "2000gt", "amg one",
        "mclaren f1", "p1", "senna", "speedtail", "w1", "valkyrie", "valhalla", "evija", "ep9",
        "sf90", "revuelto",
    ]
    private static let epicModels: Set<String> = [
        "g 63", "g63", "amg gt", "black series", "gt3", "gt2", "turbo s", "gt r", "gtr",
        "nsx", "r8", "i8", "integrale", "sls", "slr", "ford gt", "viper", "gtam", "cybertruck",
    ]
    private static let rareModels: Set<String> = [
        // Iconici
        "classe g", "g class", "g klasse", "g wagen", "g 350", "g 400", "g 500", "g 580", "defender", "range rover", "911",
        "supra", "mustang", "camaro", "corvette", "challenger", "model s", "model x", "roadster",
        "4c", "classe s", "s class", "classe sl", "sl",
        // Versioni sportive
        "amg", "gti", "type r", "sti", "rs", "rs3", "rs4", "rs5", "rs6", "rs7", "rs q3", "rs q8",
        "m2", "m3", "m4", "m5", "m6", "m8", "quadrifoglio", "nismo", "svr",
        "cooper s", "john cooper works", "jcw", "competizione",
    ]

    // MARK: - Helper

    private static func rank(_ r: Rarity) -> Int { Rarity.allCases.firstIndex(of: r) ?? 0 }

    private static func bump(_ r: Rarity, by steps: Int) -> Rarity {
        let order = Rarity.allCases
        return order[min(rank(r) + steps, order.count - 1)]
    }

    private static func clamp(_ v: Int) -> Int { max(8, min(100, v)) }

    private static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }
}
