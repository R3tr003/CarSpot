import Foundation

/// "Modello sbagliato? Segnalalo": regole lato app delle correzioni di una carta del Garage.
/// Gemelle di `private.check_correction` / `private.approve_review` (migration 0019): il server
/// decide, l'app mostra solo stato e conteggio.
enum CardCorrection {
    /// Segnalazioni per utente negli ultimi 7 giorni, qualunque esito (gemello della 0019).
    static let weeklyLimit = 3
    static let window: TimeInterval = 7 * 86_400

    /// Come la carta è arrivata al suo modello (si vede nel dettaglio, non sulla carta).
    enum State: Equatable {
        /// Dal motore di riconoscimento, mai rivista.
        case recognized
        /// Una verifica approvata: scelta a mano in cattura o correzione.
        case verified
        /// Correzione inviata, in attesa del verdetto.
        case correctionPending
    }

    /// Segnalazioni ancora disponibili questa settimana.
    static func remaining(_ corrections: [CardReview], now: Date) -> Int {
        let used = corrections.filter {
            $0.targetCardId != nil && ($0.createdAt ?? now) > now.addingTimeInterval(-window)
        }.count
        return max(0, weeklyLimit - used)
    }

    static func state(of cardId: UUID, reviews: [CardReview]) -> State {
        let mine = reviews.filter { $0.id == cardId || $0.targetCardId == cardId }
        if mine.contains(where: { $0.targetCardId == cardId && ($0.status == .pending || $0.status == .needsReview) }) {
            return .correctionPending
        }
        return mine.contains { $0.status == .approved } ? .verified : .recognized
    }

    /// Per carta, l'ultima correzione approvata: è lo stato che il server ha già applicato.
    static func latestApproved(_ corrections: [CardReview]) -> [UUID: CardReview] {
        var result: [UUID: CardReview] = [:]
        for review in corrections where review.status == .approved {
            guard let card = review.targetCardId else { continue }
            if let current = result[card], date(current) >= date(review) { continue }
            result[card] = review
        }
        return result
    }

    private static func date(_ review: CardReview) -> Date { review.reviewedAt ?? review.createdAt ?? .distantPast }
}

extension CardReview {
    /// Richiesta di verifica con la carta già calcolata come una cattura (rarità dal catalogo,
    /// punteggi dal motore on-device). Il server rimette la rarità del catalogo (0020).
    /// Per una correzione la foto è quella della carta (`targetCardId`).
    @MainActor
    static func make(id: UUID = UUID(), ownerId: String, make: String, model: String,
                     catalogModelId: String?, year: Int, colorName: String?, spottedArea: String?,
                     capturedAt: Date, targetCardId: UUID? = nil) -> CardReview {
        let store = CatalogStore.shared
        let details = store.index.flatMap { index in
            store.matcher.flatMap {
                RarityEngine.details(make: make, model: model, year: year, catalogModelId: catalogModelId,
                                     index: index, matcher: $0)
            }
        }
        let a = RarityEngine.assess(make: make, model: model, year: year, details: details)
        // Rarità decisa nel catalogo (la versione base del modello scelto): la stessa che userà il server.
        let base = catalogModelId.flatMap { id in store.index?.baseVariant(ofModel: id) }
        let rarity = base.flatMap { store.index?.catalogRarity(of: $0) } ?? a.rarity
        return CardReview(
            id: id, ownerId: ownerId, make: make, model: model, catalogModelId: catalogModelId,
            year: year, rarity: rarity.rawValue, colorName: colorName,
            power: a.power, agility: a.agility, presence: a.presence,
            photoPath: photoPath(ownerId: ownerId, id: targetCardId ?? id),
            spottedArea: spottedArea, capturedAt: capturedAt, targetCardId: targetCardId)
    }
}

extension StoredCard {
    /// Applica in locale una correzione approvata (il pull porta solo le carte nuove).
    /// Ritorna `true` se qualcosa è cambiato.
    @discardableResult
    func apply(_ correction: CardReview) -> Bool {
        let rarity = Rarity(rawValue: correction.rarity) ?? self.rarity
        let year = correction.year ?? self.year
        guard make != correction.make || model != correction.model || self.year != year
                || self.rarity != rarity || power != correction.power else { return false }
        make = correction.make
        model = correction.model
        self.year = year
        rarityRaw = rarity.rawValue
        power = correction.power
        agility = correction.agility
        presence = correction.presence
        return true
    }
}

extension CardCorrection {
    /// Scarica le segnalazioni e applica in locale quelle approvate. `nil` se non si è potuto.
    @MainActor
    static func syncApproved(service: any CardReviewService, cards: [StoredCard]) async -> [CardReview]? {
        guard let corrections = try? await service.fetchCorrections() else { return nil }
        let approved = latestApproved(corrections)
        for card in cards { if let review = approved[card.id] { card.apply(review) } }
        return corrections
    }
}
