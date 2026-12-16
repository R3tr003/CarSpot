import Foundation

/// Quando mostrare l'annuncio a schermo intero. Valori puri (testabili), salvati in `UserDefaults`.
struct AdPolicy: Codable, Equatable {
    /// Ogni quanti scatti parte un annuncio.
    static let shotsPerAd = 2
    /// Scatti senza annunci regalati dal video con premio.
    static let passShots = 2
    static let storageKey = "adPolicy"

    /// Scatti fatti dall'ultimo annuncio.
    var shotsSinceAd = 0
    /// Scatti senza annunci ancora da usare.
    var freeShots = 0

    /// Il prossimo scatto porterà un annuncio.
    var nextShotHasAd: Bool { freeShots == 0 && shotsSinceAd + 1 >= Self.shotsPerAd }

    /// Registra uno scatto; `true` = mostra l'annuncio adesso. Se l'annuncio poi non è
    /// pronto si chiama `adSkipped()`, così ci si riprova allo scatto dopo.
    mutating func registerShot() -> Bool {
        if freeShots > 0 {
            freeShots -= 1
            return false
        }
        shotsSinceAd += 1
        guard shotsSinceAd >= Self.shotsPerAd else { return false }
        shotsSinceAd = 0
        return true
    }

    /// Annuncio dovuto ma non disponibile: resta dovuto per lo scatto successivo.
    mutating func adSkipped() { shotsSinceAd = Self.shotsPerAd - 1 }

    mutating func grantPass() { freeShots += Self.passShots }

    static func load() -> AdPolicy {
        UserDefaults.standard.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode(AdPolicy.self, from: $0) } ?? AdPolicy()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }
}
