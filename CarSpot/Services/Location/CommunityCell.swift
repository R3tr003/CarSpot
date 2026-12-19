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

/// Impostazione "Mostra i miei spot nella Community": spenta finché l'utente non la attiva, e
/// vale solo per l'account che l'ha attivata (chiavi separate per id). Vale solo per le carte
/// scattate DOPO l'attivazione (niente invio retroattivo); spegnendola le celle già condivise si
/// cancellano dal server al prossimo sync di quell'account.
enum CommunitySharing {
    private static let enabledBase = "communitySharing"
    private static let sinceBase = "communitySharingSince"
    /// Spegnimento da propagare al server (riprovato a ogni sync finché non riesce).
    private static let clearPendingBase = "communitySharingClearPending"
    /// Chiavi senza account delle versioni precedenti (stessi nomi delle basi).
    static let legacyKeys = [enabledBase, sinceBase, clearPendingBase]

    static func enabledKey(for userId: String?) -> String { UserDefaults.accountKey(enabledBase, userId) }

    static func isEnabled(userId: String?, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledKey(for: userId))
    }

    /// Falso finché l'utente non ha mai scelto Sì o No.
    static func hasAnswered(userId: String?, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey(for: userId)) != nil
    }

    /// Risposta data nella configurazione iniziale: un "No" di chi non condivideva qui non
    /// cancella dal server quanto condiviso da un altro telefono.
    static func answer(_ share: Bool, userId: String?, defaults: UserDefaults = .standard) {
        if share || isEnabled(userId: userId, defaults: defaults) {
            setEnabled(share, userId: userId, defaults: defaults)
        } else {
            defaults.set(false, forKey: enabledKey(for: userId))
        }
    }

    static func setEnabled(_ on: Bool, userId: String?, defaults: UserDefaults = .standard) {
        let sinceKey = UserDefaults.accountKey(sinceBase, userId)
        defaults.set(on, forKey: enabledKey(for: userId))
        if on {
            defaults.set(Date.now, forKey: sinceKey)
        } else {
            defaults.removeObject(forKey: sinceKey)
            defaults.set(true, forKey: UserDefaults.accountKey(clearPendingBase, userId))
        }
    }

    /// Cella da mandare con una carta, o `nil` se non va condivisa.
    static func cell(latitude: Double?, longitude: Double?, capturedAt: Date,
                     userId: String?, defaults: UserDefaults = .standard) -> SpotCoordinate? {
        guard isEnabled(userId: userId, defaults: defaults), let latitude, let longitude,
              let since = defaults.object(forKey: UserDefaults.accountKey(sinceBase, userId)) as? Date,
              capturedAt >= since else { return nil }
        return CommunityCell.center(latitude: latitude, longitude: longitude)
    }

    static func needsServerClear(userId: String?, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: UserDefaults.accountKey(clearPendingBase, userId))
    }

    static func serverCleared(userId: String?, defaults: UserDefaults = .standard) {
        defaults.set(false, forKey: UserDefaults.accountKey(clearPendingBase, userId))
    }
}

extension UserDefaults {
    /// Chiave di un'impostazione personale, separata per account. Niente punti: con un "."
    /// `@AppStorage` (KVO) non vede i cambi.
    static func accountKey(_ base: String, _ userId: String?) -> String {
        "\(base):\((userId ?? "").replacingOccurrences(of: ".", with: "_"))"
    }

    /// Valore salvato senza account dalle versioni precedenti: passa a `owner` (il
    /// proprietario dei dati locali, se c'è), poi la chiave vecchia sparisce.
    func adoptLegacyValue(_ key: String, owner: String) {
        guard let value = object(forKey: key) else { return }
        let scoped = Self.accountKey(key, owner)
        if !owner.isEmpty, object(forKey: scoped) == nil { set(value, forKey: scoped) }
        removeObject(forKey: key)
    }
}
