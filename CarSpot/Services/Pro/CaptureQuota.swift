import Foundation

/// Limite di catture al giorno e alla settimana (giorno e settimana di calendario).
/// Contano le catture arrivate al riconoscimento, con o senza auto; gli errori tecnici no.
// shortcut: conteggio solo sul telefono (reinstallando si azzera), da spostare su Supabase
// quando il riconoscimento passerà dal server.
struct CaptureQuota: Codable, Equatable {
    static let storageKey = "captureQuota"
    static let freeDaily = 5
    static let freeWeekly = 25
    /// Pro: limiti 5× più alti.
    static let proMultiplier = 5

    /// Istanti delle catture contate negli ultimi 8 giorni (il resto si scarta).
    private(set) var shots: [Date] = []

    struct Usage: Equatable {
        let usedToday: Int
        let dailyLimit: Int
        let usedThisWeek: Int
        let weeklyLimit: Int
        /// Quando si libera di nuovo una cattura (inizio del giorno o della settimana dopo).
        let resetsAt: Date?

        var dailyFraction: Double { min(1, Double(usedToday) / Double(dailyLimit)) }
        var weeklyFraction: Double { min(1, Double(usedThisWeek) / Double(weeklyLimit)) }
        var canCapture: Bool { usedToday < dailyLimit && usedThisWeek < weeklyLimit }
        var remaining: Int { max(0, min(dailyLimit - usedToday, weeklyLimit - usedThisWeek)) }
    }

    func usage(isPro: Bool, now: Date = .now, calendar: Calendar = .current) -> Usage {
        let multiplier = isPro ? Self.proMultiplier : 1
        let daily = Self.freeDaily * multiplier
        let weekly = Self.freeWeekly * multiplier
        let today = shots.filter { calendar.isDate($0, inSameDayAs: now) }.count
        let week = shots.filter { calendar.isDate($0, equalTo: now, toGranularity: .weekOfYear) }.count
        var resetsAt: Date?
        if week >= weekly {
            resetsAt = calendar.dateInterval(of: .weekOfYear, for: now)?.end
        } else if today >= daily {
            resetsAt = calendar.dateInterval(of: .day, for: now)?.end
        }
        return Usage(usedToday: today, dailyLimit: daily, usedThisWeek: week, weeklyLimit: weekly,
                     resetsAt: resetsAt)
    }

    mutating func record(at now: Date = .now) {
        let cutoff = now.addingTimeInterval(-8 * 24 * 3600)
        shots = shots.filter { $0 > cutoff } + [now]
    }

    static func load() -> CaptureQuota {
        UserDefaults.standard.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode(CaptureQuota.self, from: $0) } ?? CaptureQuota()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
    }
}

/// Il contatore condiviso, osservabile: Cattura e cronologia si aggiornano insieme.
@MainActor @Observable
final class CaptureQuotaStore {
    static let shared = CaptureQuotaStore()

    private(set) var quota = CaptureQuota.load()

    /// Uso corrente con il piano dell'utente (Pro o gratuito).
    var usage: CaptureQuota.Usage {
        #if DEBUG
        // `-noQuota YES`: prove senza consumare le catture del giorno.
        if UserDefaults.standard.bool(forKey: "noQuota") { return CaptureQuota().usage(isPro: AppServices.pro.isPro) }
        #endif
        return quota.usage(isPro: AppServices.pro.isPro)
    }

    func record() {
        quota.record()
        quota.save()
    }
}
