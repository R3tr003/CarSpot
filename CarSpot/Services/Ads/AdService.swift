import Foundation

/// Annunci (AdMob). Default no-op: l'SDK vero solo con un App ID (vedi `AppConfig.isAdMobConfigured`).
/// Regole: ogni 2 scatti un annuncio a schermo intero, subito dopo lo scatto; un video con
/// premio facoltativo regala 2 scatti senza annunci. Mai la posizione agli annunci.
@MainActor
protocol AdService: AnyObject {
    /// Consenso Google (UMP, Europa), tracciamento Apple solo ai maggiorenni, poi avvio SDK.
    /// Si chiama a ogni ingresso nell'app; le chiamate ripetute non rifanno nulla.
    func start() async
    /// A ogni scatto: mostra l'annuncio a schermo intero se tocca (`AdPolicy`).
    func shotTaken()
    /// Il video con premio è pronto e il prossimo scatto avrebbe un annuncio.
    var canOfferAdFreePass: Bool { get }
    /// Mostra il video con premio; `true` se l'utente l'ha guardato e ha avuto i 2 scatti.
    func watchForAdFreePass() async -> Bool
    /// Il consenso Google chiede una voce "Privacy annunci" nelle Impostazioni (utenti UE).
    var privacyOptionsRequired: Bool { get }
    func showPrivacyOptions() async
}

/// Senza AdMob configurato: nessun annuncio, nessun video.
@MainActor
final class NoopAds: AdService {
    func start() async {}
    func shotTaken() {}
    var canOfferAdFreePass: Bool { false }
    func watchForAdFreePass() async -> Bool { false }
    var privacyOptionsRequired: Bool { false }
    func showPrivacyOptions() async {}
}
