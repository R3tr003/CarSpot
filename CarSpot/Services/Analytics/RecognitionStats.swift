import Foundation

/// Contatori del riconoscimento per il profilo Mixpanel: quante catture, quante volte il primo
/// suggerimento era giusto, correzioni a mano, verifiche. Solo numeri, sul dispositivo
/// (UserDefaults); si azzerano al logout come il profilo analytics.
@MainActor
enum RecognitionStats {
    /// Come l'utente ha trovato l'auto giusta.
    enum Choice: String, Sendable { case top1, top3, manual }

    struct Snapshot: Equatable {
        var captures = 0
        var top1 = 0
        var manual = 0
        var reviewsApproved = 0
        var reviewsRejected = 0
        var firstResult: String?

        /// Percentuale di primo suggerimento giusto; nil senza catture.
        var top1AcceptRate: Int? {
            captures > 0 ? Int((Double(top1) / Double(captures) * 100).rounded()) : nil
        }
    }

    private static let prefix = "recognitionStats."
    private static var defaults: UserDefaults { .standard }

    static func record(_ choice: Choice) {
        increment("captures")
        increment(choice.rawValue)
        if defaults.string(forKey: prefix + "first") == nil {
            defaults.set(choice.rawValue, forKey: prefix + "first")
        }
    }

    /// Esito di una verifica, contato una volta sola per id. True se è nuovo (da tracciare).
    static func recordResolution(id: UUID, approved: Bool) -> Bool {
        var seen = defaults.stringArray(forKey: prefix + "resolved") ?? []
        guard !seen.contains(id.uuidString) else { return false }
        seen.append(id.uuidString)
        // Le ultime 200 bastano: il server restituisce al massimo 50 verifiche.
        defaults.set(Array(seen.suffix(200)), forKey: prefix + "resolved")
        increment(approved ? "approved" : "rejected")
        return true
    }

    static var snapshot: Snapshot {
        Snapshot(captures: value("captures"), top1: value("top1"), manual: value("manual"),
                 reviewsApproved: value("approved"), reviewsRejected: value("rejected"),
                 firstResult: defaults.string(forKey: prefix + "first"))
    }

    static func reset() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }

    private static func value(_ key: String) -> Int { defaults.integer(forKey: prefix + key) }
    private static func increment(_ key: String) { defaults.set(value(key) + 1, forKey: prefix + key) }
}
