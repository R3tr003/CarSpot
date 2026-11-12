import Foundation
import os
import FirebaseCore
import FirebaseAnalytics

private let log = Logger(subsystem: "com.carspot.andrea.app", category: "analytics")

private extension AnalyticsValue {
    /// GA4 accetta solo stringhe (max 100 caratteri) e numeri: i booleani diventano "true"/"false".
    var firebaseValue: Any {
        switch self {
        case .string(let value): String(value.prefix(100))
        case .int(let value): value
        case .bool(let value): value ? "true" : "false"
        }
    }
}

/// Google Analytics 4 (via Firebase, prodotto `FirebaseAnalyticsCore`: niente IDFA) con
/// gli stessi eventi e proprietà di Mixpanel (`AnalyticsEvent.name` / `properties`).
/// Firebase si configura **solo** col consenso: prima non esiste e non raccoglie nulla,
/// neanche gli eventi automatici (`first_open`, `session_start`). Pubblicità sempre negata.
@MainActor
final class GoogleAnalyticsService: AnalyticsService {
    private(set) var consent: AnalyticsConsent
    private var userId: String?
    private var pendingProfile: AnalyticsProfile?
    private var sentProfile: AnalyticsProfile?

    init() {
        consent = AnalyticsConsentStore.load()
        if consent == .granted { start() }
    }

    /// Flag nostro: `FirebaseApp.app()` prima di `configure` stampa un avviso in console.
    private var isStarted = false

    private func start() {
        if !isStarted {
            let options = FirebaseOptions(googleAppID: Secrets.firebaseAppID, gcmSenderID: Secrets.firebaseSenderID)
            options.apiKey = Secrets.firebaseAPIKey
            options.projectID = Secrets.firebaseProjectID
            FirebaseApp.configure(options: options)
            isStarted = true
        }
        Analytics.setConsent([
            .analyticsStorage: .granted,
            .adStorage: .denied, .adUserData: .denied, .adPersonalization: .denied,
        ])
        // Persistito da Firebase: va riacceso se l'utente aveva revocato in passato.
        Analytics.setAnalyticsCollectionEnabled(true)
        setDefaultParameters()
    }

    /// Come le super properties di Mixpanel. `app_version` e lingua del telefono GA li
    /// raccoglie da sé; `app_language` resta perché è la lingua dell'app.
    private func setDefaultParameters() {
        #if DEBUG
        let environment = "development"
        #else
        let environment = "production"
        #endif
        Analytics.setDefaultEventParameters([
            "build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown",
            "app_language": Locale.app.language.languageCode?.identifier ?? "it",
            "environment": environment,
            "recognition_engine": AppConfig.recognitionEngine.rawValue,
            "recognition_version": OnDeviceRecognitionService.encoderVersion,
        ])
    }

    func setConsent(_ newValue: AnalyticsConsent) {
        guard newValue != consent else { return }
        consent = newValue
        AnalyticsConsentStore.save(newValue)
        switch newValue {
        case .granted:
            start()
            if let userId { Analytics.setUserID(userId) }
            sendProfileIfPossible()
        case .denied:
            // shortcut: Firebase non ha un flush, `analytics_disabled` può non arrivare a GA (su Mixpanel sì).
            guard isStarted else { return }
            Analytics.setConsent([.analyticsStorage: .denied])
            Analytics.setAnalyticsCollectionEnabled(false)
        case .unknown:
            break
        }
        log.info("Consenso Google Analytics: \(newValue.rawValue, privacy: .public)")
    }

    func identify(userId: String) {
        self.userId = userId
        guard consent == .granted else { return }
        Analytics.setUserID(userId)
        sendProfileIfPossible()
    }

    func reset() {
        userId = nil
        pendingProfile = nil
        sentProfile = nil
        guard isStarted else { return }
        Analytics.setUserID(nil)
        // Nuovo app instance id e user properties azzerate, come il reset di Mixpanel.
        Analytics.resetAnalyticsData()
        setDefaultParameters()
    }

    func track(_ event: AnalyticsEvent) {
        guard consent == .granted else { return }
        if case .signedIn(let method, .some(true)) = event {
            Analytics.setUserProperty(method, forName: "signup_method")
        }
        Analytics.logEvent(event.name, parameters: Self.parameters(for: event))
    }

    /// Interi registrati come dimensioni in `tools/ga4/setup_ga4.py`: GA4 li lascia `(not set)`
    /// se arrivano come numeri (verificato col Data API), quindi vanno inviati come testo.
    private static let numericDimensions = ["rank", "top1_confidence", "level", "step"]

    static func parameters(for event: AnalyticsEvent) -> [String: Any] {
        var parameters = event.properties.mapValues(\.firebaseValue)
        for name in numericDimensions {
            if case .int(let value)? = event.properties[name] { parameters[name] = String(value) }
        }
        return parameters
    }

    func updateProfile(_ snapshot: AnalyticsProfile) {
        pendingProfile = snapshot
        sendProfileIfPossible()
    }

    /// User properties GA4: solo stringhe (max 36 caratteri), nomi max 24. Stesse chiavi
    /// del profilo Mixpanel; `signup_method` lo scrive `track`. Serve l'utente identificato,
    /// come su Mixpanel.
    private func sendProfileIfPossible() {
        guard consent == .granted, userId != nil, let snapshot = pendingProfile, snapshot != sentProfile else { return }
        sentProfile = snapshot

        var props: [String: String] = [
            "level": String(snapshot.level),
            "xp": String(snapshot.xp),
            "cards_count": String(snapshot.cardsCount),
            "legendary_count": String(snapshot.legendaryCount),
            "epic_count": String(snapshot.epicCount),
            "streak_days": String(snapshot.streakDays),
            "has_real_name": snapshot.hasRealName ? "true" : "false",
            "captures_count": String(snapshot.capturesCount),
            "manual_corrections_count": String(snapshot.manualCorrections),
            "reviews_approved_count": String(snapshot.reviewsApproved),
            "reviews_rejected_count": String(snapshot.reviewsRejected),
        ]
        if let rate = snapshot.top1AcceptRate { props["top1_accept_rate"] = String(rate) }
        if let make = snapshot.favoriteMake { props["favorite_make"] = String(make.prefix(36)) }
        // GA non ha `setOnce`: entrambi sono stabili (prima carta, primo esito salvato).
        if let first = snapshot.firstCaptureAt { props["first_capture_at"] = first.formatted(.iso8601.year().month().day()) }
        if let result = snapshot.firstCaptureResult { props["first_capture_result"] = result }
        for (name, value) in props { Analytics.setUserProperty(value, forName: name) }
    }
}
