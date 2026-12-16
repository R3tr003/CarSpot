import Foundation

/// Posizione approssimata per la Community: il CENTRO di una cella fissa di una griglia.
/// Deterministica (mai jitter casuale: con più scatti dallo stesso posto la media lo
/// rivelerebbe). Si calcola sul telefono; al server va solo il centro della cella.
enum CommunityCell {
    /// Lato della cella in metri. È l'unico punto da cambiare.
    static let sizeMeters: Double = 50
    private static let metersPerDegree = 111_320.0

    /// `nil` se il centro cadrebbe fuori dalle coordinate valide (vicino ai poli o
    /// all'antimeridiano): meglio non condividere che mandare una cella sbagliata.
    static func center(latitude: Double, longitude: Double) -> SpotCoordinate? {
        cell(latitude: latitude, longitude: longitude, sizeMeters: sizeMeters)?.center
    }

    /// Cella di lato `sizeMeters` (stessa griglia, anche per il territorio sulla mappa):
    /// centro e mezzi lati in gradi, per disegnarla.
    static func cell(latitude: Double, longitude: Double,
                     sizeMeters: Double) -> (center: SpotCoordinate, halfLat: Double, halfLon: Double)? {
        guard SpotCoordinate(latitude: latitude, longitude: longitude) != nil else { return nil }
        let latStep = sizeMeters / metersPerDegree
        let row = (latitude / latStep).rounded(.down)
        let centerLatitude = (row + 0.5) * latStep
        // Larghezza in gradi decisa dalla fila (non dal punto): celle quadrate e stabili.
        let lonStep = latStep / max(cos(centerLatitude * .pi / 180), 0.01)
        let column = (longitude / lonStep).rounded(.down)
        guard let center = SpotCoordinate(latitude: centerLatitude, longitude: (column + 0.5) * lonStep) else { return nil }
        return (center, latStep / 2, lonStep / 2)
    }
}

/// Impostazione "Mostra i miei spot nella Community": spenta finché l'utente non la attiva.
/// Vale solo per le carte scattate DOPO l'attivazione (niente invio retroattivo); spegnendola
/// le celle già condivise si cancellano dal server al prossimo sync.
enum CommunitySharing {
    static let enabledKey = "communitySharing"
    private static let sinceKey = "communitySharingSince"
    /// Spegnimento da propagare al server (riprovato a ogni sync finché non riesce).
    private static let clearPendingKey = "communitySharingClearPending"

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey)
    }

    static func setEnabled(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: enabledKey)
        if on {
            defaults.set(Date.now, forKey: sinceKey)
        } else {
            defaults.removeObject(forKey: sinceKey)
            defaults.set(true, forKey: clearPendingKey)
        }
    }

    /// Cella da mandare con una carta, o `nil` se non va condivisa.
    static func cell(latitude: Double?, longitude: Double?, capturedAt: Date,
                     defaults: UserDefaults = .standard) -> SpotCoordinate? {
        guard isEnabled(defaults), let latitude, let longitude,
              let since = defaults.object(forKey: sinceKey) as? Date,
              capturedAt >= since else { return nil }
        return CommunityCell.center(latitude: latitude, longitude: longitude)
    }

    static func needsServerClear(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: clearPendingKey)
    }

    static func serverCleared(_ defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: clearPendingKey)
    }
}
