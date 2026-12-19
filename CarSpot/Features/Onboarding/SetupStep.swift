import AVFoundation
import CoreLocation

/// Passi della configurazione iniziale (`rawValue` = nome stabile nelle statistiche).
enum SetupStep: String {
    case welcome, realName = "real_name", birthYear = "birth_year", username
    case camera, location, community, statistics
    case photo, done

    /// Passi nell'ordine in cui si mostrano. `full`: primo setup dell'account; altrimenti solo
    /// le domande ancora senza risposta (account già pronto su un telefono nuovo).
    static func sequence(full: Bool, pending: SetupPending, canJoinCommunity: Bool) -> [SetupStep] {
        var questions: [SetupStep] = []
        if pending.camera { questions.append(.camera) }
        if pending.location { questions.append(.location) }
        // Nel setup completo l'anno di nascita c'è già, prima del nome.
        if pending.birthYear && !full { questions.append(.birthYear) }
        if pending.community && canJoinCommunity { questions.append(.community) }
        if pending.statistics { questions.append(.statistics) }
        return full ? [.welcome, .realName, .birthYear, .username] + questions + [.photo, .done] : questions
    }
}

/// Domande ancora senza risposta su questo telefono, per questo account.
struct SetupPending: Equatable {
    var birthYear = false
    var camera = false
    var location = false
    var community = false
    var statistics = false

    var isEmpty: Bool { !(birthYear || camera || location || community || statistics) }

    @MainActor static func current(userId: String?) -> SetupPending {
        let year = UserDefaults.standard.integer(forKey: AgeGate.birthYearKey(for: userId))
        // Community solo con un account e il server; sotto i 14 anni non si chiede nemmeno.
        let community = userId != nil && SupabaseBackend.shared != nil
            && !CommunitySharing.hasAnswered(userId: userId)
            && (year == 0 || AgeGate.canJoinCommunity(birthYear: year))
        return SetupPending(
            // Senza anno si è trattati da minori: si chiede a tutti, anche per gli annunci.
            birthYear: year == 0,
            camera: AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined,
            location: CLLocationManager().authorizationStatus == .notDetermined,
            community: community,
            statistics: AnalyticsConsentStore.load() == .unknown
        )
    }
}
