import Foundation

/// CarSpot Pro: niente annunci e limiti di cattura 5× più alti. `StorePro` (RevenueCat + StoreKit);
/// `LocalPro` resta per anteprime e test. In DEBUG `-pro YES` forza Pro.
@MainActor
protocol ProService: AnyObject {
    /// Abbonamento attivo (entitlement `car_spot_pro`). Osservabile dalle view.
    var isPro: Bool { get }
    /// Una volta all'avvio dell'app; torna con lo stato Pro già letto.
    func start() async
    /// Paywall nativo a foglio, dal controller più in alto. `source` per le statistiche:
    /// "launch" | "capture_limit" | "capture_gauge" | "settings".
    func presentPaywall(source: String)
    /// Utente Clerk ("user_…") per RevenueCat e il webhook; `nil` = uscito o ospite.
    func identify(userId: String?)
}

/// Per anteprime e test: nessun acquisto, il paywall non si apre.
@MainActor @Observable
final class LocalPro: ProService {
    private(set) var isPro: Bool

    init() {
        #if DEBUG
        isPro = UserDefaults.standard.bool(forKey: "pro")
        #else
        isPro = false
        #endif
    }

    func start() async {}
    func presentPaywall(source: String) {}
    func identify(userId: String?) {}
}
