import Foundation

/// Central switchboard for swappable backends. The app stays fully functional
/// offline (mock recognition, local persistence) and connects to Supabase for
/// data/storage once real keys are present in `Secrets.swift`.
enum AppConfig {

    enum RecognitionMode { case mock, onDevice, remote }

    /// True once `Secrets.swift` contains real Supabase values (not placeholders).
    static var isSupabaseConfigured: Bool {
        !Secrets.supabaseKey.isEmpty
            && !Secrets.supabaseKey.hasPrefix("YOUR-")
            && !Secrets.supabaseURL.contains("YOUR-PROJECT")
    }

    /// Clerk attivo quando c'è una publishable key vera (`pk_test_…`/`pk_live_…`).
    /// Senza, l'app resta in modalità locale (ospite) e il login è simulato.
    static var isClerkConfigured: Bool {
        Secrets.clerkPublishableKey.hasPrefix("pk_")
    }

    /// Sign in with Apple richiede l'Apple Developer Program a pagamento (il Personal Team
    /// non lo supporta). Metterlo a `true` quando la capability è attiva.
    static let isAppleSignInEnabled = false

    /// Mixpanel attivo solo con un token vero; parte comunque spento finché
    /// l'utente non dà il consenso (vedi `Analytics`).
    static var isMixpanelConfigured: Bool {
        !Secrets.mixpanelToken.isEmpty && !Secrets.mixpanelToken.hasPrefix("YOUR-")
    }

    /// Google Analytics (Firebase) attivo solo con la config vera; Firebase si avvia solo
    /// col consenso (vedi `GoogleAnalyticsService`).
    static var isFirebaseConfigured: Bool {
        Secrets.firebaseAppID.hasPrefix("1:") && !Secrets.firebaseAPIKey.hasPrefix("YOUR-")
    }

    // MARK: AdMob (gli ID non sono segreti). App ID: build setting `ADMOB_APP_ID`.

    #if DEBUG
    /// In Debug sempre le unità di prova di Google: annunci veri su un telefono di sviluppo
    /// possono far bloccare l'account AdMob.
    static let adMobInterstitialUnit = "ca-app-pub-3940256099942544/4411468910"
    static let adMobRewardedUnit = "ca-app-pub-3940256099942544/1712485313"
    #else
    static let adMobInterstitialUnit = "ca-app-pub-4832693655369608/9328080620"  // "Cattura ogni 2 scatti"
    static let adMobRewardedUnit = "ca-app-pub-4832693655369608/3513627106"      // "Pass senza annunci"
    #endif

    /// Annunci attivi solo con le unità impostate (vuote = nessun annuncio, `NoopAds`).
    static var isAdMobConfigured: Bool { !adMobInterstitialUnit.isEmpty && !adMobRewardedUnit.isEmpty }

    // MARK: CarSpot Pro (RevenueCat). Chiave SDK pubblica (`appl_…`): non è un segreto.

    #if DEBUG
    /// Test Store di RevenueCat: acquisti finti con il foglio di RevenueCat. Solo Debug: in una
    /// build Release l'SDK si blocca apposta con questa chiave.
    static let revenueCatAPIKey = "test_NnHWzgvfNWszaeeKHyZwQytxnYS"
    #else
    /// App "CarSpot iOS" (App Store) del progetto RevenueCat: per TestFlight e App Store.
    static let revenueCatAPIKey = "appl_xZnASMjomIyXztxIjOjTiKxMVVY"
    #endif
    static let proEntitlement = "car_spot_pro"
    /// Pagine legali (anche nel paywall RevenueCat): richieste da Apple accanto a ogni acquisto.
    static let termsURL = URL(string: "https://carspot-eu.com/termini.html")!
    static let privacyURL = URL(string: "https://carspot-eu.com/privacy.html")!
    /// Abbonamenti Pro (stesso gruppo): uguali in App Store Connect, RevenueCat e `Config/CarSpot.storekit`.
    static let proYearlyID = "com.carspot.andrea.app.pro.yearly"
    static let proMonthlyID = "com.carspot.andrea.app.pro.monthly"
    static var proProductIDs: Set<String> { [proYearlyID, proMonthlyID] }
    /// Senza chiave gli acquisti vanno diretti a StoreKit (prove in Xcode), senza ricavi né webhook.
    static var isRevenueCatConfigured: Bool {
        revenueCatAPIKey.hasPrefix("appl_") || revenueCatAPIKey.hasPrefix("test_")
    }

    /// Sentry attivo solo con un DSN vero; come Mixpanel parte solo col consenso.
    static var isSentryConfigured: Bool {
        Secrets.sentryDSN.hasPrefix("https://") && Secrets.sentryDSN.contains("@")
    }

    /// Il progetto Mixpanel ha residenza dati EU: i dati verso il server US
    /// verrebbero scartati.
    static let mixpanelServerURL = "https://api-eu.mixpanel.com"

    /// Il riconoscimento gira sul telefono (`OnDeviceRecognitionService`). La Edge Function
    /// `recognize` resta per un eventuale controllo lato server; `true` la usa per tutte le foto.
    static let useRemoteRecognition = false

    /// Motore attivo con i nomi stabili delle statistiche.
    static var recognitionEngine: RecognitionResult.Engine {
        switch recognitionMode {
        case .mock: .mock
        case .onDevice: .onDevice
        case .remote: .remote
        }
    }

    /// Remoto se forzato, altrimenti on-device; il mock solo se manca l'encoder nel bundle.
    static var recognitionMode: RecognitionMode {
        if useRemoteRecognition && isSupabaseConfigured { return .remote }
        return OnDeviceRecognitionService.isAvailable ? .onDevice : .mock
    }

    /// Supabase base URL, normalised from whatever was pasted (strips any path
    /// like `/rest/v1/` so endpoints are built correctly).
    static let supabaseURL: URL = {
        let raw = Secrets.supabaseURL
        if let comps = URLComponents(string: raw), let scheme = comps.scheme, let host = comps.host {
            return URL(string: "\(scheme)://\(host)")!
        }
        return URL(string: raw)!
    }()

    /// Publishable key (`sb_publishable_…`) — letto da `Secrets.swift` (gitignored).
    static let supabaseKey = Secrets.supabaseKey

    /// Edge Function `recognize`: verifica il JWT Clerk dell'utente (header `Authorization`,
    /// non la publishable key), applica il rate limit giornaliero e chiama il provider.
    /// L'anonimizzazione di volti/targhe avviene prima, on-device.
    static var recognitionEndpoint: URL {
        supabaseURL.appendingPathComponent("functions/v1/recognize")
    }

    /// Builds the active recognition service from configuration.
    static func makeRecognitionService() -> any RecognitionService {
        switch recognitionMode {
        case .mock:     return MockRecognitionService()
        case .onDevice: return OnDeviceRecognitionService()
        case .remote:   return RemoteRecognitionService()
        }
    }

    /// Verifica delle carte scelte a mano: serve il backend (ospite → locale, che rifiuta l'invio).
    @MainActor
    static func makeReviewService() -> any CardReviewService {
        guard let backend = SupabaseBackend.shared else { return LocalCardReviewService() }
        return SupabaseCardReviewService(store: SupabaseCloudStore(client: backend.client))
    }
}
