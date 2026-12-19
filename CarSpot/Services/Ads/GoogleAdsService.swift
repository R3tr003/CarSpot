import UIKit
import Observation
import AppTrackingTransparency
import GoogleMobileAds
import RevenueCatAdMob
import UserMessagingPlatform
import os

private let adsLog = Logger(subsystem: "com.carspot.andrea.app", category: "ads")

/// AdMob: consenso Google (UMP) → tracciamento Apple solo ai maggiorenni → SDK. Età sconosciuta
/// = trattata da minore. Posizione mai raccolta dall'SDK (`coarseLocationCollectionEnabled`).
@MainActor @Observable
final class GoogleAdsService: AdService {
    private(set) var privacyOptionsRequired = false
    private var policy = AdPolicy.load()
    private var interstitial: InterstitialAd?
    private var rewarded: RewardedAd?
    /// Account per cui il consenso è stato chiesto (il guscio richiama `start` dopo un nuovo accesso).
    @ObservationIgnored private var startedFor: String?
    /// Account + anno per cui sono stati caricati gli annunci.
    @ObservationIgnored private var loadedAudience = ""
    @ObservationIgnored private var sdkStarted = false
    @ObservationIgnored private var loadingInterstitial = false
    @ObservationIgnored private var loadingRewarded = false
    /// Delegati vivi finché l'annuncio è a schermo (l'SDK li tiene `weak`).
    @ObservationIgnored private var presenting: FullScreenDelegate?

    var canOfferAdFreePass: Bool { !AppServices.pro.isPro && rewarded != nil && policy.nextShotHasAd }

    func start() async {
        let userId = AppServices.auth.state.userId ?? ""
        guard startedFor != userId else { return }
        startedFor = userId
        dropStaleAds()
        let adult = AgeGate.isAdult(birthYear: AgeGate.storedBirthYear)
        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = !adult
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: parameters)
            try await ConsentForm.loadAndPresentIfRequired(from: Self.topController())
        } catch {
            // Senza risposta si usa il consenso già salvato (`canRequestAds`).
            adsLog.error("Consenso annunci non aggiornato: \(error.localizedDescription, privacy: .public)")
        }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        if adult, ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }
        let consent = ConsentInformation.shared
        // Per le prove sul telefono: senza messaggio GDPR configurato in AdMob `canRequestAds` resta false.
        adsLog.info("Annunci: consenso \(consent.consentStatus.rawValue, privacy: .public), canRequestAds \(consent.canRequestAds, privacy: .public), maggiorenne \(adult, privacy: .public)")
        AppServices.analytics.track(.adsConsentResolved(canRequestAds: consent.canRequestAds,
                                                        tracking: Self.trackingName(adult: adult)))
        startSDKIfAllowed()
    }

    func shotTaken() {
        // Pro: niente annunci (e il contatore non avanza).
        guard !AppServices.pro.isPro else { return }
        // Ricarica ciò che manca o era per un altro account/età (senza effetto se è pronto).
        dropStaleAds()
        loadInterstitial()
        loadRewarded()
        guard policy.registerShot() else { return policy.save() }
        if let ad = interstitial, let controller = Self.topController() {
            interstitial = nil
            ad.setTrackingFullScreenContentDelegate(closeDelegate(format: "interstitial") { [weak self] shown in
                // Non mostrato: resta dovuto allo scatto dopo.
                if !shown { self?.policy.adSkipped(); self?.policy.save() }
                self?.loadInterstitial()
            })
            ad.present(from: controller)
        } else {
            // Solo a SDK avviato: senza consenso non è un problema di disponibilità.
            if sdkStarted { AppServices.analytics.track(.adUnavailable(format: "interstitial")) }
            policy.adSkipped()
            loadInterstitial()
        }
        policy.save()
    }

    func watchForAdFreePass() async -> Bool {
        dropStaleAds()
        guard let ad = rewarded, let controller = Self.topController() else {
            loadRewarded()
            return false
        }
        rewarded = nil
        var earned = false
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            ad.setTrackingFullScreenContentDelegate(closeDelegate(format: "rewarded") { _ in done.resume() })
            ad.present(from: controller) { earned = true }
        }
        AppServices.analytics.track(.adFreePassResult(earned: earned))
        if earned {
            policy.grantPass()
            policy.save()
        }
        loadRewarded()
        return earned
    }

    func showPrivacyOptions() async {
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: Self.topController())
        } catch {
            adsLog.error("Privacy annunci non mostrata: \(error.localizedDescription, privacy: .public)")
        }
        startSDKIfAllowed()
    }

    // MARK: - SDK

    private func startSDKIfAllowed() {
        guard ConsentInformation.shared.canRequestAds else { return }
        if !sdkStarted {
            sdkStarted = true
            MobileAds.shared.requestConfiguration.coarseLocationCollectionEnabled = false
            MobileAds.shared.start(completionHandler: nil)
        }
        loadInterstitial()
        loadRewarded()
    }

    private var audience: String { "\(AppServices.auth.state.userId ?? ""):\(AgeGate.storedBirthYear)" }

    /// Annunci caricati per un altro account o un'altra età: non si mostrano.
    private func dropStaleAds() {
        guard loadedAudience != audience else { return }
        loadedAudience = audience
        interstitial = nil
        rewarded = nil
    }

    /// Età rilette a ogni richiesta: l'anno si può cambiare nelle Impostazioni. Il tetto di
    /// classificazione vale per richiesta: su AdMob resta aperto (MA) per gli adulti.
    private func applyAgeSettings() {
        dropStaleAds()
        let configuration = MobileAds.shared.requestConfiguration
        let age = AgeGate.age(birthYear: AgeGate.storedBirthYear)
        switch age {
        case .some(let age) where age >= AgeGate.adultAge:
            configuration.ageRestrictedTreatment = .unspecified
            configuration.publisherPrivacyPersonalizationState = .default
            configuration.maxAdContentRating = nil
        case .some(let age) where age >= 13:
            configuration.ageRestrictedTreatment = .teen
            configuration.publisherPrivacyPersonalizationState = .disabled
            configuration.maxAdContentRating = .teen
        default:
            configuration.ageRestrictedTreatment = .child
            configuration.publisherPrivacyPersonalizationState = .disabled
            configuration.maxAdContentRating = .general
        }
    }

    private func loadInterstitial() {
        guard sdkStarted, interstitial == nil, !loadingInterstitial else { return }
        loadingInterstitial = true
        applyAgeSettings()
        let requested = audience
        Task {
            do {
                // loadAndTrack: stesso annuncio, eventi anche a RevenueCat (caricato, mostrato, ricavo, tocco).
                let ad = try await InterstitialAd.loadAndTrack(
                    withAdUnitID: AppConfig.adMobInterstitialUnit, request: Request(), placement: "capture_interstitial")
                loadingInterstitial = false
                // Account o età cambiati durante il caricamento: se ne chiede un altro.
                if requested == audience { interstitial = ad } else { loadInterstitial() }
            } catch {
                loadingInterstitial = false
                adsLog.error("Interstitial non caricato: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func loadRewarded() {
        guard sdkStarted, rewarded == nil, !loadingRewarded else { return }
        loadingRewarded = true
        applyAgeSettings()
        let requested = audience
        Task {
            do {
                let ad = try await RewardedAd.loadAndTrack(
                    withAdUnitID: AppConfig.adMobRewardedUnit, request: Request(), placement: "ad_free_pass_rewarded")
                loadingRewarded = false
                // Account o età cambiati durante il caricamento: se ne chiede un altro.
                if requested == audience { rewarded = ad } else { loadRewarded() }
            } catch {
                loadingRewarded = false
                adsLog.error("Video con premio non caricato: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Delegato di chiusura, tenuto vivo qui (RevenueCat e l'SDK lo tengono `weak`). Si assegna con
    /// `setTrackingFullScreenContentDelegate`, mai con `fullScreenContentDelegate =`: toglierebbe il
    /// tracciamento di RevenueCat. `onClose(shown)`: `false` se l'annuncio non è riuscito ad aprirsi.
    private func closeDelegate(format: String, onClose: @escaping @MainActor (Bool) -> Void) -> FullScreenDelegate {
        let delegate = FullScreenDelegate(format: format) { [weak self] shown in
            self?.presenting = nil
            onClose(shown)
        }
        presenting = delegate
        return delegate
    }

    private static func trackingName(adult: Bool) -> String {
        guard adult else { return "not_asked" }
        return switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized: "authorized"
        case .restricted: "restricted"
        case .denied: "denied"
        default: "not_asked"
        }
    }

    /// Il controller più in alto (pannello, Cattura a tutto schermo…): da lì parte l'annuncio.
    private static func topController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// Chiusura (o mancata apertura) di un annuncio a schermo intero.
@MainActor
private final class FullScreenDelegate: NSObject, FullScreenContentDelegate {
    private let format: String
    private var onClose: ((Bool) -> Void)?

    init(format: String, onClose: @escaping (Bool) -> Void) {
        self.format = format
        self.onClose = onClose
    }

    /// `ad_shown` all'impressione registrata: un annuncio che non si apre non conta.
    func adDidRecordImpression(_ ad: any FullScreenPresentingAd) {
        AppServices.analytics.track(.adShown(format: format))
    }

    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) { close(shown: true) }

    func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) {
        adsLog.error("Annuncio non mostrato: \(error.localizedDescription, privacy: .public)")
        close(shown: false)
    }

    /// Una volta sola: dopo un errore di presentazione non arriva anche la chiusura, ma per sicurezza.
    private func close(shown: Bool) {
        onClose?(shown)
        onClose = nil
    }
}
