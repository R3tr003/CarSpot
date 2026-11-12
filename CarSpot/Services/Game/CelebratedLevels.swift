import Foundation

/// Ultimo livello già festeggiato, per utente: la celebrazione scatta una sola volta per livello.
/// Livello e PE li decide il server; qui si guarda solo l'aumento osservato.
struct CelebratedLevels {
    var defaults: UserDefaults = .standard

    static func key(owner: String) -> String { "celebratedLevel.\(owner)" }

    /// Livello da festeggiare (il più alto raggiunto, anche se ne sono saliti più insieme), o nil.
    /// - Durante il ripristino non fa niente: il profilo vale ancora 0 PE.
    /// - Primo sguardo su questo utente, o ripristino appena finito: il livello diventa la base, senza festa.
    /// - Il livello salvato non scende mai: se il server toglie PE, riprenderli non rifà la festa.
    func observe(level: Int, owner: String, restoring: Bool, justRestored: Bool) -> Int? {
        guard !restoring else { return nil }
        let key = Self.key(owner: owner)
        let last = defaults.object(forKey: key) as? Int
        defaults.set(max(level, last ?? level), forKey: key)
        guard let last, !justRestored, level > last else { return nil }
        return level
    }
}
