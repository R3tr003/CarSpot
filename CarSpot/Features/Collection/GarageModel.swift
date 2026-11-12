import SwiftUI
import Observation

/// Una carta salvata, quanto basta al Garage (passabile fuori dal main actor).
struct GarageCard: Sendable, Hashable {
    let id: UUID
    let make: String
    let model: String
    let year: Int
    let rarity: Rarity
    let capturedAt: Date
    let isFavorite: Bool
}

/// Un modello nel Garage: la sua carta migliore (più rara, poi più recente) e quante volte
/// l'hai avvistato. Una sola carta per modello: niente carte identiche in fila.
struct GarageEntry: Identifiable, Sendable, Hashable {
    /// Carta mostrata.
    let id: UUID
    /// Tutte le copie del modello (le preferite valgono per il modello).
    let cardIDs: [UUID]
    let make: String
    let model: String
    let rarity: Rarity
    let sightings: Int
    let lastSpotted: Date
    let isFavorite: Bool
    /// Modello del catalogo della carta mostrata (immagine, periodo, scheda); nil fuori catalogo.
    let catalog: CardCatalogInfo?

    var details: CatalogModelDetails? { catalog?.details }
}

enum GarageSort: String, CaseIterable, Identifiable, Sendable {
    case recent, rarity, name, price

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .recent: "Più recenti"
        case .rarity: "Più rare"
        case .name: "Nome"
        case .price: "Prezzo di listino"
        }
    }
}

/// Logica pura del Garage: raggruppa, filtra, ordina, somma.
enum GarageBuilder {
    static func entries(cards: [GarageCard],
                        catalog: (GarageCard) -> CardCatalogInfo?) -> [GarageEntry] {
        let groups = Dictionary(grouping: cards) { CardCopies.key(make: $0.make, model: $0.model) }
        return groups.values.compactMap { copies in
            guard let best = copies.max(by: { isWorse($0, than: $1) }),
                  let last = copies.map(\.capturedAt).max() else { return nil }
            return GarageEntry(
                id: best.id, cardIDs: copies.map(\.id), make: best.make, model: best.model,
                rarity: best.rarity, sightings: copies.count, lastSpotted: last,
                isFavorite: copies.contains(where: \.isFavorite), catalog: catalog(best)
            )
        }
        .sorted { $0.lastSpotted > $1.lastSpotted }
    }

    static func visible(_ entries: [GarageEntry], favoritesOnly: Bool, rarity: Rarity?,
                        sort: GarageSort) -> [GarageEntry] {
        entries
            .filter { (!favoritesOnly || $0.isFavorite) && (rarity == nil || $0.rarity == rarity) }
            .sorted { a, b in
                switch sort {
                case .recent:
                    return a.lastSpotted > b.lastSpotted
                case .rarity:
                    if a.rarity != b.rarity { return rank(a.rarity) > rank(b.rarity) }
                    return a.lastSpotted > b.lastSpotted
                case .name:
                    return byName(a, b)
                case .price:
                    // Senza prezzo in fondo.
                    switch (a.details?.priceEurFrom, b.details?.priceEurFrom) {
                    case let (x?, y?) where x != y: return x > y
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: return byName(a, b)
                    }
                }
            }
    }

    /// Modelli per rarità (per i chip).
    static func rarityCounts(_ entries: [GarageEntry]) -> [Rarity: Int] {
        entries.reduce(into: [:]) { $0[$1.rarity, default: 0] += 1 }
    }

    /// Somma dei prezzi di listino da nuova e quanti modelli ce l'hanno.
    static func listValue(_ entries: [GarageEntry]) -> (total: Int, priced: Int) {
        let prices = entries.compactMap { $0.details?.priceEurFrom }
        return (prices.reduce(0, +), prices.count)
    }

    static func rank(_ rarity: Rarity) -> Int { Rarity.allCases.firstIndex(of: rarity) ?? 0 }

    private static func isWorse(_ a: GarageCard, than b: GarageCard) -> Bool {
        if a.rarity != b.rarity { return rank(a.rarity) < rank(b.rarity) }
        return a.capturedAt < b.capturedAt
    }

    private static func byName(_ a: GarageEntry, _ b: GarageEntry) -> Bool {
        "\(a.make) \(a.model)".localizedStandardCompare("\(b.make) \(b.model)") == .orderedAscending
    }
}

/// Abbinamento al catalogo e schede fuori dal main actor.
@concurrent
private func buildGarage(cards: [GarageCard], matcher: CatalogMatcher?) async -> [GarageEntry] {
    GarageBuilder.entries(cards: cards) { card in
        matcher.flatMap { CardCatalogInfo.resolve(make: card.make, model: card.model, year: card.year, matcher: $0) }
    }
}

/// Stato del Garage: modelli trovati, filtri e numeri, calcolati fuori dal `body`.
@MainActor
@Observable
final class GarageModel {
    private(set) var entries: [GarageEntry] = []
    private(set) var visible: [GarageEntry] = []
    private(set) var counts: [Rarity: Int] = [:]
    private(set) var isReady = false
    private(set) var favoritesOnly = false
    private(set) var rarity: Rarity?
    private(set) var sort: GarageSort = .recent

    @ObservationIgnored private var cards: [GarageCard] = []
    @ObservationIgnored private var buildTask: Task<Void, Never>?
    @ObservationIgnored private var isObserving = false

    var listValue: (total: Int, priced: Int) { GarageBuilder.listValue(entries) }

    func update(cards: [GarageCard]) {
        self.cards = cards
        observeCatalog()
        rebuild()
    }

    func setFavoritesOnly(_ value: Bool) {
        favoritesOnly = value
        refilter()
    }

    func setRarity(_ value: Rarity?) {
        rarity = value
        AppServices.analytics.track(.collectionFiltered(filter: value.map { "garage_rarity:\(String(describing: $0))" } ?? "garage_all"))
        refilter()
    }

    func setSort(_ value: GarageSort) {
        sort = value
        refilter()
    }

    /// Il catalogo arriva o si aggiorna: le schede vanno riabbinate.
    private func observeCatalog() {
        guard !isObserving else { return }
        isObserving = true
        withObservationTracking {
            _ = CatalogStore.shared.index
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isObserving = false
                self.observeCatalog()
                self.rebuild()
            }
        }
    }

    private func rebuild() {
        buildTask?.cancel()
        let cards = cards
        let matcher = CatalogStore.shared.matcher
        buildTask = Task { [weak self] in
            let built = await buildGarage(cards: cards, matcher: matcher)
            guard !Task.isCancelled, let self else { return }
            self.entries = built
            self.isReady = true
            self.refilter()
        }
    }

    /// Filtri e ordine: poche decine di modelli, sul main actor va bene.
    private func refilter() {
        let pool = favoritesOnly ? entries.filter(\.isFavorite) : entries
        counts = GarageBuilder.rarityCounts(pool)
        visible = GarageBuilder.visible(entries, favoritesOnly: favoritesOnly, rarity: rarity, sort: sort)
    }
}
