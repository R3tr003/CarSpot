import Foundation
import SwiftData

/// Stato di sincronizzazione col cloud di una carta.
enum SyncState: String, Sendable {
    case pending, synced
}

/// Persisted collectible. The anonymized photo is stored inline (small JPEG) with
/// external storage so the DB stays light.
@Model
final class StoredCard {
    var id: UUID = UUID()
    var make: String = ""
    var model: String = ""
    var year: Int = 0
    var rarityRaw: String = Rarity.comune.rawValue
    var colorName: String = ""
    var power: Int = 0
    var agility: Int = 0
    var presence: Int = 0
    var spottedArea: String = ""
    var capturedAt: Date = Date.now

    // Sync cloud (campi con default: migrazione leggera automatica).
    /// Id Clerk del proprietario; "" = carta mai associata a un account.
    var ownerId: String = ""
    /// Path della foto nel bucket `spots` (`<owner>/<id>.jpg`), valorizzato dopo l'upload.
    var photoPath: String?
    var syncStateRaw: String = SyncState.pending.rawValue
    /// Stessa auto già catturata (stesso posto o foto quasi identica): 0 punti, fuori da
    /// Collezione, copie e obiettivi; resta solo in cronologia.
    var isRepeat: Bool = false
    /// Preferita nel Garage. Solo locale per ora: non va nel cloud (`CloudCard`).
    var isFavorite: Bool = false

    // Posizione esatta dello scatto: SOLO sul dispositivo (decisione utente 2026-10-25).
    // Mai in `CloudCard`/sync, analytics o log; le carte scaricate dal cloud restano a nil.
    // La vede solo il proprietario sulla sua mappa. Opzionali: migrazione leggera.
    var latitude: Double?
    var longitude: Double?

    @Attribute(.externalStorage) var photo: Data?

    init(make: String, model: String, year: Int, rarity: Rarity, colorName: String,
         power: Int, agility: Int, presence: Int, spottedArea: String,
         capturedAt: Date = .now, photo: Data? = nil) {
        self.make = make
        self.model = model
        self.year = year
        self.rarityRaw = rarity.rawValue
        self.colorName = colorName
        self.power = power
        self.agility = agility
        self.presence = presence
        self.spottedArea = spottedArea
        self.capturedAt = capturedAt
        self.photo = photo
    }

    var rarity: Rarity { Rarity(rawValue: rarityRaw) ?? .comune }

    /// Coordinate valide dello scatto, se la carta ne ha (solo carte fatte su questo dispositivo).
    var spotCoordinate: SpotCoordinate? {
        guard let latitude, let longitude else { return nil }
        return SpotCoordinate(latitude: latitude, longitude: longitude)
    }

    var syncState: SyncState {
        get { SyncState(rawValue: syncStateRaw) ?? .pending }
        set { syncStateRaw = newValue.rawValue }
    }

    /// Maps the persisted row to the presentation card used across the UI.
    var asSpotCard: SpotCard {
        SpotCard(
            id: id, make: make, model: model, year: year, rarity: rarity,
            colorName: colorName,
            symbol: presence >= 80 ? "car.side.fill" : "car.fill",
            power: power, agility: agility, presence: presence,
            spottedArea: spottedArea,
            spottedDaysAgo: max(0, Calendar.current.dateComponents([.day], from: capturedAt, to: .now).day ?? 0),
            imageData: photo,
            isPhotoPending: isPhotoPending
        )
    }

    /// La foto esiste nel cloud ma non è ancora scaricata (carta ripristinata).
    var isPhotoPending: Bool { photo == nil && photoPath != nil }

    /// Come `asSpotCard`, ma senza skeleton se il download della foto è già fallito
    /// (`SyncService.failedPhotos`): meglio l'icona di una pulsazione infinita.
    func asSpotCard(failedPhotos: Set<UUID>) -> SpotCard {
        var card = asSpotCard
        if failedPhotos.contains(id) { card.isPhotoPending = false }
        return card
    }
}

enum CardSeeder {
    /// Seeds a starter collection on first launch so the Collection isn't empty.
    @MainActor
    static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<StoredCard>())) ?? 0
        guard count == 0 else { return }
        for s in SpotCard.sample {
            let card = StoredCard(
                make: s.make, model: s.model, year: s.year, rarity: s.rarity,
                colorName: s.colorName, power: s.power, agility: s.agility,
                presence: s.presence, spottedArea: s.spottedArea,
                capturedAt: Calendar.current.date(byAdding: .day, value: -s.spottedDaysAgo, to: .now) ?? .now
            )
            context.insert(card)
        }
        try? context.save()
    }
}
