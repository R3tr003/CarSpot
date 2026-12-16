import Foundation
import os
@preconcurrency import Mixpanel

private let log = Logger(subsystem: "com.carspot.andrea.app", category: "analytics")

/// Nome e proprietà (solo non personali) di ogni evento, in snake_case.
/// I nomi esistenti non si cambiano mai: i dati storici restano confrontabili.
extension AnalyticsEvent {
    var name: String {
        switch self {
        case .appOpened: "app_opened"
        case .onboardingStepViewed: "onboarding_step_viewed"
        case .consentGiven: "consent_given"
        case .onboardingCompleted: "onboarding_completed"
        case .signInStarted: "sign_in_started"
        case .signInFailed: "sign_in_failed"
        case .signedIn: "signed_in"
        case .signedOut: "signed_out"
        case .accountDeleted: "account_deleted"
        case .setupStepCompleted: "setup_step_completed"
        case .profileSetupCompleted: "profile_setup_completed"
        case .permissionAnswered: "permission_answered"
        case .tabViewed: "tab_viewed"
        case .panelDetentChanged: "panel_detent_changed"
        case .profileOpened: "profile_opened"
        case .settingsOpened: "settings_opened"
        case .captureStarted: "capture_started"
        case .captureCompleted: "capture_completed"
        case .cardSaved: "card_saved"
        case .cardViewed: "card_viewed"
        case .collectionFiltered: "collection_filtered"
        case .modelDetailOpened: "model_detail_opened"
        case .mapPinTapped: "map_pin_tapped"
        case .recognitionCompleted: "recognition_completed"
        case .candidateSelected: "candidate_selected"
        case .noneOfTheseTapped: "none_of_these_tapped"
        case .manualPickerOpened: "manual_picker_opened"
        case .manualModelSelected: "manual_model_selected"
        case .manualConfirm: "manual_confirm"
        case .reviewSubmitted: "review_submitted"
        case .reviewResolved: "review_resolved"
        case .captureAbandoned: "capture_abandoned"
        case .captureRetried: "capture_retried"
        case .revealViewed: "reveal_viewed"
        case .revealAction: "reveal_action"
        case .challengeClaimed: "challenge_claimed"
        case .levelUp: "level_up"
        case .realNameUpdated: "real_name_updated"
        case .avatarUpdated: "avatar_updated"
        case .analyticsDisabled: "analytics_disabled"
        case .settingChanged: "setting_changed"
        case .mapModeChanged: "map_mode_changed"
        case .mapRarityFiltered: "map_rarity_filtered"
        case .missionPeriodChanged: "mission_period_changed"
        case .errorShown: "error_shown"
        case .captureLimitReached: "capture_limit_reached"
        case .paywallShown: "paywall_shown"
        case .paywallClosed: "paywall_closed"
        case .purchaseResult: "purchase_result"
        case .adShown: "ad_shown"
        case .adUnavailable: "ad_unavailable"
        case .adFreePassResult: "ad_free_pass_result"
        case .adsConsentResolved: "ads_consent_resolved"
        }
    }

    var properties: [String: AnalyticsValue] {
        switch self {
        case .onboardingCompleted, .profileSetupCompleted, .signedOut, .accountDeleted,
             .profileOpened, .settingsOpened, .analyticsDisabled, .manualPickerOpened:
            [:]
        case .appOpened(let kind): ["kind": .string(kind.rawValue)]
        case .onboardingStepViewed(let step): ["step": .int(step)]
        case .consentGiven(let granted, let origin): ["granted": .bool(granted), "origin": .string(origin)]
        case .signInStarted(let method): ["method": .string(method)]
        case .signInFailed(let method, let reason):
            ["method": .string(method), "reason": .string(reason.rawValue)]
        case .signedIn(let method, let isNewUser):
            if let isNewUser {
                ["method": .string(method), "is_new_user": .bool(isNewUser)]
            } else {
                ["method": .string(method)]
            }
        case .setupStepCompleted(let step): ["step": .string(step.rawValue)]
        case .permissionAnswered(let permission, let granted):
            ["permission": .string(permission.rawValue), "granted": .bool(granted)]
        case .tabViewed(let name): ["name": .string(name)]
        case .panelDetentChanged(let detent): ["detent": .string(detent)]
        case .captureStarted(let source): ["source": .string(source)]
        case .captureCompleted(let outcome, let source, let durationMs, let candidates):
            ["outcome": .string(outcome.rawValue), "source": .string(source),
             "duration_ms": .int(durationMs), "candidates": .int(candidates)]
        case .cardSaved(let rarity, let make, let isFirstCard, let isNewMake, let xpGained):
            ["rarity": .string(rarity), "make": .string(make), "is_first_card": .bool(isFirstCard),
             "is_new_make": .bool(isNewMake), "xp_gained": .int(xpGained)]
        case .cardViewed(let rarity, let source): ["rarity": .string(rarity), "source": .string(source)]
        case .collectionFiltered(let filter): ["filter": .string(filter)]
        case .modelDetailOpened(let make, let isFound, let versionsCount):
            ["make": .string(make), "is_found": .bool(isFound), "versions_count": .int(versionsCount)]
        case .mapPinTapped(let clusterSize): ["cluster_size": .int(clusterSize)]
        case .recognitionCompleted(let engine, let source, let top1, let level, let margin, let topMake,
                                   let color, let isLow, let candidates):
            ["engine": .string(engine), "source": .string(source), "top1_confidence": .int(top1),
             "confidence_level": .string(level), "margin": .int(margin), "top_make": .string(topMake),
             "color": .string(color ?? "unknown"), "is_low_confidence": .bool(isLow), "candidates": .int(candidates)]
        case .candidateSelected(let rank, let wasPreselected, let changed, let chosen, let top1, let sameMake):
            ["rank": .int(rank), "was_preselected": .bool(wasPreselected), "changed_selection": .bool(changed),
             "chosen_confidence": .int(chosen), "top1_confidence": .int(top1), "same_make_as_top1": .bool(sameMake)]
        case .noneOfTheseTapped(let top1, let shown):
            ["top1_confidence": .int(top1), "candidates_shown": .int(shown)]
        case .manualModelSelected(let make, let rank, let queryLength, let searches, let results, let ms):
            ["make": .string(make), "rank_in_engine": .int(rank ?? 0), "in_engine_top50": .bool(rank != nil),
             "query_length": .int(queryLength), "query_edits": .int(searches), "results_count": .int(results),
             "time_to_pick_ms": .int(ms)]
        case .manualConfirm(let confirmed): ["confirmed": .bool(confirmed)]
        case .reviewSubmitted(let make, let rarity, let top1, let status):
            ["make": .string(make), "rarity": .string(rarity), "top1_confidence": .int(top1),
             "initial_status": .string(status)]
        case .reviewResolved(let status, let resolvedBy, let hours):
            ["status": .string(status), "resolved_by": .string(resolvedBy ?? "unknown"),
             "hours_to_resolution": .int(hours)]
        case .captureAbandoned(let phase): ["phase": .string(phase)]
        case .captureRetried(let reason): ["reason": .string(reason)]
        case .revealViewed(let rarity, let skipped, let watchedMs, let isRepeat, let copyNumber, let isNewMake):
            ["rarity": .string(rarity), "skipped": .bool(skipped), "watched_ms": .int(watchedMs),
             "is_repeat": .bool(isRepeat), "copy_number": .int(copyNumber), "is_new_make": .bool(isNewMake)]
        case .revealAction(let action): ["action": .string(action)]
        case .challengeClaimed(let id, let reward): ["id": .string(id), "reward": .int(reward)]
        case .levelUp(let level): ["level": .int(level)]
        case .realNameUpdated(let origin): ["origin": .string(origin)]
        case .avatarUpdated(let action): ["action": .string(action)]
        case .settingChanged(let setting, let value, let origin):
            ["setting": .string(setting), "value": .string(value), "origin": .string(origin)]
        case .mapModeChanged(let mode): ["mode": .string(mode)]
        case .mapRarityFiltered(let rarity, let mode): ["rarity": .string(rarity), "mode": .string(mode)]
        case .missionPeriodChanged(let period): ["period": .string(period)]
        case .errorShown(let kind): ["kind": .string(kind)]
        case .captureLimitReached(let period, let isPro): ["period": .string(period), "is_pro": .bool(isPro)]
        case .paywallShown(let source): ["source": .string(source)]
        case .paywallClosed(let source, let purchased): ["source": .string(source), "purchased": .bool(purchased)]
        case .purchaseResult(let product, let result): ["product": .string(product), "result": .string(result)]
        case .adShown(let format), .adUnavailable(let format): ["format": .string(format)]
        case .adFreePassResult(let earned): ["earned": .bool(earned)]
        case .adsConsentResolved(let canRequest, let tracking):
            ["can_request_ads": .bool(canRequest), "tracking": .string(tracking)]
        }
    }
}

private extension AnalyticsValue {
    var mixpanelValue: MixpanelType {
        switch self {
        case .string(let value): value
        case .int(let value): value
        case .bool(let value): value
        }
    }
}

/// Mixpanel (data residency EU) con opt-in GDPR: parte spento e non invia nulla
/// finché l'utente non accetta. Mai posizione, foto, nomi o email.
@MainActor
final class MixpanelAnalytics: AnalyticsService {
    private let mixpanel: MixpanelInstance
    private(set) var consent: AnalyticsConsent
    /// Id utente arrivato prima del consenso: applicato solo se poi viene concesso.
    private var pendingUserId: String?
    /// Ultimo snapshot ricevuto (anche prima di consenso/identify) e ultimo inviato.
    private var pendingProfile: AnalyticsProfile?
    private var sentProfile: AnalyticsProfile?
    /// Metodo con cui l'utente si è registrato (solo se visto: `is_new_user == true`).
    private var signupMethod: String?

    private static let signupMethodKey = "analyticsSignupMethod"

    init() {
        mixpanel = Mixpanel.initialize(options: MixpanelOptions(
            token: Secrets.mixpanelToken,
            trackAutomaticEvents: false,
            optOutTrackingByDefault: true,
            serverURL: AppConfig.mixpanelServerURL
        ))
        // Non usiamo mai la posizione: niente geolocalizzazione da IP.
        mixpanel.useIPAddressForGeoLocation = false

        consent = AnalyticsConsentStore.load()
        signupMethod = UserDefaults.standard.string(forKey: Self.signupMethodKey)
        // Mixpanel ricorda l'opt-in tra i lanci: si agisce solo se lo stato diverge
        // (evita di rimandare "$opt_in" a ogni avvio).
        switch consent {
        case .granted where mixpanel.hasOptedOutTracking(): mixpanel.optInTracking()
        case .denied where !mixpanel.hasOptedOutTracking(): mixpanel.optOutTracking()
        default: break
        }
        registerSuperProperties()
    }

    /// Proprietà comuni a ogni evento. Solo versione, lingua e ambiente: nulla di personale.
    /// Si riregistrano a ogni avvio (la lingua può cambiare) e dopo `reset()`, che le azzera.
    private func registerSuperProperties() {
        let info = Bundle.main.infoDictionary
        #if DEBUG
        let environment = "development"
        #else
        let environment = "production"
        #endif
        mixpanel.registerSuperProperties([
            "app_version": info?["CFBundleShortVersionString"] as? String ?? "unknown",
            "build": info?["CFBundleVersion"] as? String ?? "unknown",
            "app_language": Locale.app.language.languageCode?.identifier ?? "it",
            "environment": environment,
            // Motore e versione del riconoscimento: per confrontare la precisione fra versioni.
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
            mixpanel.optInTracking()
            if let id = pendingUserId { mixpanel.identify(distinctId: id) }
            sendProfileIfPossible()
        case .denied:
            // Prima si svuota la coda (compreso `analytics_disabled`), poi si spegne:
            // `optOutTracking` cancella tutto ciò che non è ancora partito.
            mixpanel.flush { [weak self] in
                guard let self, self.consent == .denied else { return }
                self.mixpanel.optOutTracking()
            }
        case .unknown:
            break
        }
        log.info("Consenso analytics: \(newValue.rawValue, privacy: .public)")
    }

    func identify(userId: String) {
        pendingUserId = userId
        guard consent == .granted else { return }
        mixpanel.identify(distinctId: userId)
        sendProfileIfPossible()
    }

    func reset() {
        pendingUserId = nil
        pendingProfile = nil
        sentProfile = nil
        signupMethod = nil
        UserDefaults.standard.removeObject(forKey: Self.signupMethodKey)
        mixpanel.reset()
        registerSuperProperties()
    }

    func track(_ event: AnalyticsEvent) {
        guard consent == .granted else { return }
        if case .signedIn(let method, .some(true)) = event, signupMethod != method {
            signupMethod = method
            UserDefaults.standard.set(method, forKey: Self.signupMethodKey)
        }
        mixpanel.track(event: event.name, properties: event.properties.mapValues(\.mixpanelValue))
    }

    func updateProfile(_ snapshot: AnalyticsProfile) {
        pendingProfile = snapshot
        sendProfileIfPossible()
    }

    /// `people.set` richiede consenso e utente identificato; altrimenti lo snapshot
    /// aspetta in `pendingProfile` e parte dopo `identify`/`setConsent`.
    private func sendProfileIfPossible() {
        guard consent == .granted, pendingUserId != nil, var snapshot = pendingProfile else { return }
        snapshot.signupMethod = signupMethod
        guard snapshot != sentProfile else { return }
        sentProfile = snapshot

        var props: [String: MixpanelType] = [
            "level": snapshot.level,
            "xp": snapshot.xp,
            "cards_count": snapshot.cardsCount,
            "legendary_count": snapshot.legendaryCount,
            "epic_count": snapshot.epicCount,
            "streak_days": snapshot.streakDays,
            "has_real_name": snapshot.hasRealName,
            "app_language": Locale.app.language.languageCode?.identifier ?? "it",
        ]
        if let method = snapshot.signupMethod { props["signup_method"] = method }
        props["captures_count"] = snapshot.capturesCount
        props["manual_corrections_count"] = snapshot.manualCorrections
        props["reviews_approved_count"] = snapshot.reviewsApproved
        props["reviews_rejected_count"] = snapshot.reviewsRejected
        if let rate = snapshot.top1AcceptRate { props["top1_accept_rate"] = rate }
        if let make = snapshot.favoriteMake { props["favorite_make"] = make }
        mixpanel.people.set(properties: props)
        var once: [String: MixpanelType] = [:]
        if let first = snapshot.firstCaptureAt { once["first_capture_at"] = first }
        if let result = snapshot.firstCaptureResult { once["first_capture_result"] = result }
        if !once.isEmpty { mixpanel.people.setOnce(properties: once) }
    }
}
