import Foundation

/// Anno di nascita: resta solo sul telefono (mai al cloud, agli analytics o agli annunci) e
/// decide come trattare gli annunci. Sconosciuto = minore: annunci non personalizzati e
/// niente richiesta di tracciamento (fail-closed).
enum AgeGate {
    /// Chiave senza account delle versioni precedenti.
    static let legacyKey = "birthYear"
    /// Chiave di `@AppStorage` dell'account (Int; 0 = non indicato).
    static func birthYearKey(for userId: String?) -> String { UserDefaults.accountKey(legacyKey, userId) }
    /// Maggiore età per annunci personalizzati e tracciamento.
    static let adultAge = 18
    /// Età minima per Community e classifiche (ADR 0003).
    static let communityAge = 14

    /// Anni proposti nel selettore: dal più recente (5 anni fa) a 100 anni fa.
    static func selectableYears(now: Date = .now, calendar: Calendar = .current) -> [Int] {
        let year = calendar.component(.year, from: now)
        return Array((year - 100...year - 5).reversed())
    }

    /// Età sicura (col compleanno a fine anno, dato che abbiamo solo l'anno); `nil` = non indicata.
    static func age(birthYear: Int, now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard birthYear > 0 else { return nil }
        return calendar.component(.year, from: now) - birthYear - 1
    }

    static func isAdult(birthYear: Int, now: Date = .now, calendar: Calendar = .current) -> Bool {
        (age(birthYear: birthYear, now: now, calendar: calendar) ?? 0) >= adultAge
    }

    static func canJoinCommunity(birthYear: Int, now: Date = .now, calendar: Calendar = .current) -> Bool {
        (age(birthYear: birthYear, now: now, calendar: calendar) ?? 0) >= communityAge
    }

    /// Anno dell'account attuale: chi non l'ha indicato parte da 0 (minore).
    @MainActor static var storedBirthYear: Int {
        UserDefaults.standard.integer(forKey: birthYearKey(for: AppServices.auth.state.userId))
    }
}
