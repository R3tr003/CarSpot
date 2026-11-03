import Foundation

extension AppServices {
    static func makeAnalyticsService() -> any AnalyticsService {
        var services: [any AnalyticsService] = []
        if AppConfig.isMixpanelConfigured { services.append(MixpanelAnalytics()) }
        if AppConfig.isFirebaseConfigured { services.append(GoogleAnalyticsService()) }
        switch services.count {
        case 0: return NoopAnalytics()
        case 1: return services[0]
        default: return FanOutAnalytics(services)
        }
    }
}

/// Persistenza del consenso (condivisa da Mixpanel e No-op, così la UI si comporta uguale).
enum AnalyticsConsentStore {
    static let key = "analyticsConsent"

    static func load() -> AnalyticsConsent {
        UserDefaults.standard.string(forKey: key).flatMap(AnalyticsConsent.init(rawValue:)) ?? .unknown
    }

    /// Lo stesso consenso vale per il report errori/crash (Sentry): un punto solo.
    @MainActor static func save(_ consent: AnalyticsConsent) {
        UserDefaults.standard.set(consent.rawValue, forKey: key)
        AppServices.errors.apply(consent: consent)
    }
}

/// Mixpanel e Google Analytics insieme: stesso consenso, stessi eventi a entrambi.
/// Ognuno salva il consenso da sé (`AnalyticsConsentStore.save` è idempotente).
@MainActor
final class FanOutAnalytics: AnalyticsService {
    private let services: [any AnalyticsService]

    init(_ services: [any AnalyticsService]) { self.services = services }

    var consent: AnalyticsConsent { services[0].consent }
    func setConsent(_ consent: AnalyticsConsent) { services.forEach { $0.setConsent(consent) } }
    func identify(userId: String) { services.forEach { $0.identify(userId: userId) } }
    func reset() { services.forEach { $0.reset() } }
    func track(_ event: AnalyticsEvent) { services.forEach { $0.track(event) } }
    func updateProfile(_ snapshot: AnalyticsProfile) { services.forEach { $0.updateProfile(snapshot) } }
}

/// Analytics spenta (nessun servizio configurato): registra solo il consenso.
@MainActor
final class NoopAnalytics: AnalyticsService {
    private(set) var consent: AnalyticsConsent = AnalyticsConsentStore.load()
    func setConsent(_ consent: AnalyticsConsent) {
        self.consent = consent
        AnalyticsConsentStore.save(consent)
    }
    func identify(userId: String) {}
    func reset() {}
    func track(_ event: AnalyticsEvent) {}
    func updateProfile(_ snapshot: AnalyticsProfile) {}
}
