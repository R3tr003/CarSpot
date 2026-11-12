import SwiftUI

/// Dati della scheda di un modello già formattati nella lingua dell'app, in unità metriche.
/// Ogni valore è facoltativo: chi lo mostra salta ciò che manca.
struct ModelFacts {
    /// Testo mostrato (unità abbreviate) e testo per VoiceOver (unità per esteso).
    struct Value {
        let text: String
        let spoken: String
    }

    /// Riga di un gruppo di dati; `tags` al posto del testo per le alimentazioni.
    struct Line {
        let label: LocalizedStringKey
        let value: Value
        var tags: [String] = []
    }

    struct GenerationLine: Identifiable {
        let id: Int
        let name: String
        let code: String?
        let years: Value?
        let generation: CatalogModelDetails.Generation
    }

    let details: CatalogModelDetails
    private let locale = Locale.app

    init(_ details: CatalogModelDetails) { self.details = details }

    var isEstimated: Bool { details.dataQuality == "estimated" }
    var description: String? { details.description(for: locale.language.languageCode?.identifier) }
    var funFact: String? { details.funFact(for: locale.language.languageCode?.identifier) }

    // MARK: - Numeri principali

    /// Potenza in CV (e kW), "150–340 CV · 110–250 kW" se il modello ha più motori.
    var power: Value? {
        guard let a = details.powerKwMin ?? details.powerKwMax,
              let b = details.powerKwMax ?? details.powerKwMin else { return nil }
        let kw = (lo: min(a, b), hi: max(a, b))
        let cv = (lo: CatalogModelDetails.horsepower(kw: kw.lo), hi: CatalogModelDetails.horsepower(kw: kw.hi))
        let cvSpan = span(cv.lo, cv.hi), kwSpan = span(kw.lo, kw.hi)
        let cvWords = spokenSpan(cv.lo, cv.hi), kwWords = spokenSpan(kw.lo, kw.hi)
        return Value(text: String(localized: "\(cvSpan) CV") + " · \(kwSpan) kW",
                     spoken: String(localized: "\(cvWords) cavalli") + ", " + String(localized: "\(kwWords) chilowatt"))
    }

    /// Solo la potenza massima in CV, per la fila dei numeri.
    var peakHorsepower: Value? {
        guard let kw = [details.powerKwMin, details.powerKwMax].compactMap({ $0 }).max() else { return nil }
        let cv = number(CatalogModelDetails.horsepower(kw: kw))
        return Value(text: String(localized: "\(cv) CV"), spoken: String(localized: "\(cv) cavalli"))
    }

    /// La potenza varia tra le versioni: la fila dei numeri mostra la massima.
    var hasPowerRange: Bool {
        details.powerKwMin != nil && details.powerKwMax != nil && details.powerKwMin != details.powerKwMax
    }

    /// CV senza unità per la carta (l'unità sta nell'etichetta): `range` "65–280",
    /// `from` "da 65" per le colonne strette. Con un solo motore sono uguali ("517").
    var cardHorsepower: (range: Value, from: Value)? {
        guard let a = details.powerKwMin ?? details.powerKwMax,
              let b = details.powerKwMax ?? details.powerKwMin else { return nil }
        let lo = CatalogModelDetails.horsepower(kw: min(a, b)), hi = CatalogModelDetails.horsepower(kw: max(a, b))
        let range = Value(text: span(lo, hi), spoken: String(localized: "\(spokenSpan(lo, hi)) cavalli"))
        guard lo != hi else { return (range, range) }
        let from = String(localized: "da \(number(lo))")
        return (range, Value(text: from, spoken: String(localized: "\(from) cavalli")))
    }

    /// Velocità massima senza unità ("230"), per la carta.
    var topSpeedNumber: Value? {
        details.topSpeedKmh.map { Value(text: number($0), spoken: measured(Double($0), UnitSpeed.kilometersPerHour).spoken) }
    }

    var acceleration: Value? { details.accelerationS.map { measured($0, UnitDuration.seconds, digits: 1) } }
    var topSpeed: Value? { details.topSpeedKmh.map { measured(Double($0), UnitSpeed.kilometersPerHour) } }

    /// Segmento a parole ("Sportiva"), per la pillola della carta.
    var segmentLabel: String? { details.segment.map(segmentName) }

    /// "da 45.000 €" (dal milione in forma breve): prezzo di listino da nuova, non un valore di mercato.
    var listPrice: Value? {
        guard let price = details.priceEurFrom, price > 0 else { return nil }
        let full = price.formatted(.currency(code: "EUR").precision(.fractionLength(0)).locale(locale))
        let short = price >= 1_000_000 ? ModelFacts.compactEuros(price) : full
        return Value(text: String(localized: "da \(short)"), spoken: String(localized: "da \(full)"))
    }

    /// "1,2 Mln €": somme e prezzi grandi in forma breve, nella lingua dell'app.
    static func compactEuros(_ amount: Int) -> String {
        amount.formatted(.currency(code: "EUR").notation(.compactName).locale(.app))
    }

    /// Numeri per la `KPIStrip`: potenza, 0-100, velocità massima (solo quelli presenti).
    var headline: [KPIStrip.Item] {
        var items: [KPIStrip.Item] = []
        if let peakHorsepower {
            items.append(.init(hasPowerRange ? "Potenza max" : "Potenza",
                               value: peakHorsepower.text, spokenValue: peakHorsepower.spoken))
        }
        if let acceleration {
            items.append(.init("0–100 km/h", value: acceleration.text, spoken: "Da 0 a 100 chilometri orari",
                               spokenValue: acceleration.spoken))
        }
        if let topSpeed {
            items.append(.init("Velocità max", value: topSpeed.text, spoken: "Velocità massima",
                               spokenValue: topSpeed.spoken))
        }
        return items
    }

    // MARK: - Gruppi di righe

    /// Dati tecnici; la potenza va qui per esteso (intervallo e kW).
    func technical(bodyType: BodyType) -> [Line] {
        var lines: [Line] = []
        let body = bodyType.localizedName
        lines.append(Line(label: "Carrozzeria", value: Value(text: body, spoken: body)))
        if let segment = details.segment {
            let text = "\(segmentName(segment)) (\(segment.rawValue))"
            lines.append(Line(label: "Segmento", value: Value(text: text, spoken: text)))
        }
        if let power { lines.append(Line(label: "Potenza", value: power)) }
        if !details.powertrains.isEmpty {
            let names = details.powertrains.map(powertrainName)
            let joined = names.formatted(.list(type: .and).locale(locale))
            lines.append(Line(label: "Alimentazione", value: Value(text: joined, spoken: joined), tags: names))
        }
        // Peso e lunghezza sono dell'ultima generazione: va detto solo se ce n'è più d'una.
        let severalGenerations = details.generations.count > 1
        if let weight = details.weightKg {
            lines.append(Line(label: severalGenerations ? "Peso (ultima generazione)" : "Peso",
                              value: measured(Double(weight), UnitMass.kilograms)))
        }
        if let length = details.lengthMm {
            lines.append(Line(label: severalGenerations ? "Lunghezza (ultima generazione)" : "Lunghezza",
                              value: measured(Double(length) / 1000, UnitLength.meters, digits: 2)))
        }
        if let seats = details.seats {
            let text = number(seats)
            lines.append(Line(label: "Posti", value: Value(text: text, spoken: text)))
        }
        return lines
    }

    /// Origine e storia: designer, paesi, unità, prezzo. Anni e paese della marca li aggiunge chi chiama.
    var origin: [Line] {
        var lines: [Line] = []
        if let designer = details.designer, !designer.isEmpty {
            lines.append(Line(label: "Design", value: Value(text: designer, spoken: designer)))
        }
        let countries = details.builtIn.compactMap { locale.localizedString(forRegionCode: $0) }
        if !countries.isEmpty {
            let text = countries.formatted(.list(type: .and).locale(locale))
            lines.append(Line(label: "Prodotta in", value: Value(text: text, spoken: text)))
        }
        if let units = details.unitsBuilt {
            let full = number(units)
            let short = units >= 10_000 ? units.formatted(.number.notation(.compactName).locale(locale)) : full
            lines.append(Line(label: "Esemplari prodotti", value: Value(text: short, spoken: full)))
        }
        if let price = details.priceEurFrom {
            let euros = price.formatted(.currency(code: "EUR").precision(.fractionLength(0)).locale(locale))
            let text = String(localized: "da \(euros)")
            lines.append(Line(label: "Prezzo da nuova", value: Value(text: text, spoken: text)))
        }
        return lines
    }

    // MARK: - Generazioni

    /// Generazioni in ordine cronologico.
    var generations: [GenerationLine] {
        details.generations
            .enumerated()
            .sorted { ($0.element.yearStart ?? .max, $0.offset) < ($1.element.yearStart ?? .max, $1.offset) }
            .enumerated()
            .map { i, pair in
                let g = pair.element
                return GenerationLine(id: i, name: g.name, code: g.code,
                                      years: ModelFacts.years(start: g.yearStart, end: g.yearEnd), generation: g)
            }
    }

    /// Generazioni che contengono almeno uno degli anni (per anno l'ultima, se si sovrappongono).
    func generationIDs(containing years: [Int]) -> Set<Int> {
        let lines = generations
        return Set(years.compactMap { year in lines.last { Self.contains($0.generation, year) }?.id })
    }

    func generation(containing year: Int) -> GenerationLine? {
        generations.last { Self.contains($0.generation, year) }
    }

    private static func contains(_ g: CatalogModelDetails.Generation, _ year: Int) -> Bool {
        guard g.yearStart != nil || g.yearEnd != nil else { return false }
        return (g.yearStart ?? .min) <= year && year <= (g.yearEnd ?? .max)
    }

    /// "2012–2020" (letto "dal 2012 al 2020"), "dal 2019", "fino al 2010" o nulla.
    static func years(start: Int?, end: Int?) -> Value? {
        switch (start, end) {
        case let (s?, e?) where s != e:
            return Value(text: "\(s)–\(e)", spoken: String(localized: "dal \(String(s)) al \(String(e))"))
        case let (s?, _?):
            return Value(text: String(s), spoken: String(s))
        case let (s?, nil):
            let text = String(localized: "dal \(String(s))")
            return Value(text: text, spoken: text)
        case let (nil, e?):
            let text = String(localized: "fino al \(String(e))")
            return Value(text: text, spoken: text)
        default:
            return nil
        }
    }

    // MARK: - Formattazione

    private func number(_ n: Int) -> String { n.formatted(.number.locale(locale)) }

    private func span(_ lo: Int, _ hi: Int) -> String { lo == hi ? number(hi) : "\(number(lo))–\(number(hi))" }

    private func spokenSpan(_ lo: Int, _ hi: Int) -> String {
        lo == hi ? number(hi) : String(localized: "da \(number(lo)) a \(number(hi))")
    }

    private func measured<U: Dimension>(_ value: Double, _ unit: U, digits: Int = 0) -> Value {
        func format(_ width: Measurement<U>.FormatStyle.UnitWidth) -> String {
            Measurement(value: value, unit: unit).formatted(
                .measurement(width: width, usage: .asProvided,
                             numberFormatStyle: .number.precision(.fractionLength(digits)))
                .locale(locale))
        }
        return Value(text: format(.abbreviated), spoken: format(.wide))
    }

    private func segmentName(_ segment: CatalogModelDetails.Segment) -> String {
        switch segment {
        case .a: String(localized: "Citycar")
        case .b: String(localized: "Piccola")
        case .c: String(localized: "Compatta")
        case .d: String(localized: "Media")
        case .e: String(localized: "Grande")
        case .f: String(localized: "Lusso")
        case .j: String(localized: "SUV")
        case .m: String(localized: "Monovolume")
        case .s: String(localized: "Sportiva")
        }
    }

    private func powertrainName(_ powertrain: CatalogModelDetails.Powertrain) -> String {
        switch powertrain {
        case .petrol: String(localized: "Benzina")
        case .diesel: String(localized: "Diesel")
        case .hybrid: String(localized: "Ibrida")
        case .plugInHybrid: String(localized: "Ibrida plug-in")
        case .electric: String(localized: "Elettrica")
        case .hydrogen: String(localized: "Idrogeno")
        case .lpg: String(localized: "GPL")
        case .cng: String(localized: "Metano")
        }
    }
}

extension CatalogMatcher {
    /// Modello del catalogo dell'auto (versione o "altra versione"); nil fuori catalogo.
    func modelId(make: String, model: String, year: Int) -> String? {
        switch match(make: make, model: model, year: year) {
        case .variant(let id): index.variant(id: id)?.modelId
        case .otherVersion(let id): id
        case .unmatched: nil
        }
    }
}
