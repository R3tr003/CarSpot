import SwiftUI
import SwiftData
import os

private let rootLog = Logger(subsystem: "com.carspot.andrea.app", category: "root")

/// Decide cosa mostrare all'avvio: (attesa sessione) → onboarding → login → setup profilo →
/// domande senza risposta su questo telefono → app.
/// Il login vive in `AppServices.auth` (Clerk o locale); `hasOnboarded` è in `@AppStorage`.
/// Argomenti di debug per gli screenshot: `-skipAuth YES` salta tutto e va all'app
/// (come ospite, con le carte demo); `-showLogin YES` salta l'onboarding e mostra il login; `-resetAuth YES`
/// riparte dall'onboarding; `-sentryTest YES` (solo DEBUG, serve il consenso) invia un
/// errore di prova al report errori.
struct RootGate: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.dark
    @Environment(SyncService.self) private var sync: SyncService?
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @State private var identifiedUserId: String?
    @State private var debugFlagsApplied = false
    /// Domande iniziali già a posto per questo accesso: non si ricontrollano.
    @State private var consentsDone = false
    /// Nome da spotter e primo setup (`onboarded_at`) dell'utente Clerk.
    @State private var account = ProfileAccount()

    private var auth: any AuthService { AppServices.auth }

    private enum Phase {
        case loading, resolving, onboarding, login, profileSetup, consents, app

        /// Schermate già usabili per `app.first_screen` (attesa e guscio bloccato no).
        var firstScreenName: StaticString? {
            switch self {
            case .loading, .resolving: nil
            case .onboarding: "onboarding"
            case .login: "login"
            case .profileSetup, .consents: "setup"
            case .app: "app"
            }
        }
    }

    /// Permessi o consensi mai chiesti qui (anche con un account già configurato altrove).
    private var needsConsents: Bool {
        !consentsDone && !UserDefaults.standard.bool(forKey: "skipAuth")
            && !SetupPending.current(userId: auth.state.userId).isEmpty
    }

    private var phase: Phase {
        // Con una sessione salvata Clerk è pronto subito: qui si arriva solo senza cache.
        if !auth.isReady { return hasOnboarded ? .resolving : .loading }
        if !hasOnboarded { return .onboarding }
        switch auth.state {
        case .signedOut:
            return .login
        case .guest:
            return needsConsents ? .consents : .app
        case .signedIn(let id):
            // Senza Supabase (auth locale) il setup non esiste: mai bloccare.
            guard SupabaseBackend.shared != nil else { return needsConsents ? .consents : .app }
            // Profilo ancora in caricamento: stesso sfondo neutro dell'attesa sessione.
            guard account.userId == id, let needsSetup = account.needsSetup else {
                // Il guscio solo a chi di sicuro resta nell'app: a un account nuovo la mappa
                // comparirebbe bloccata e verrebbe smontata per il setup.
                return ProfileAccount.isCachedOnboarded(id) && !needsConsents ? .loading : .resolving
            }
            if needsSetup { return .profileSetup }
            return needsConsents ? .consents : .app
        }
    }

    var body: some View {
        Group {
            switch phase {
            case .loading where !hasOnboarded:
                CSColor.base.ignoresSafeArea()
            // Stesso ramo per caricamento e app: il guscio non si ricrea quando il profilo arriva.
            // Chi torna vede subito mappa e pannello (con gli skeleton), non uno schermo vuoto.
            case .loading, .app:
                RootShellView(isLocked: phase == .loading)
            case .resolving:
                ZStack {
                    CSColor.base.ignoresSafeArea()
                    ProgressView().tint(CSColor.accent)
                }
                .transition(.opacity)
                .task(id: auth.state) {
                    guard auth.state.userId != nil else { return }
                    // Prima lascia comparire questa schermata: la creazione blocca il main thread.
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled else { return }
                    MapHost.prewarm()
                }
            case .login:
                LoginView()
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            case .profileSetup:
                ProfileSetupFlow(account: account) { consentsDone = true }
                    .transition(.opacity)
            case .consents:
                ProfileSetupFlow(account: account, full: false) { consentsDone = true }
                    .transition(.opacity)
            case .onboarding:
                OnboardingFlow { hasOnboarded = true }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: phase)
        // Schema e accento anche sulle finestre: lo sheet del pannello e i controlli UIKit
        // (avvisi) seguono subito il cambio. In una view: il body osserva `AccentStore`.
        .task(id: "\(appearance.rawValue)-\(AccentStore.shared.key)") {
            appearance.applyToWindows()
        }
        .onChange(of: phase, initial: true) { _, phase in
            if let screen = phase.firstScreenName { AppTelemetry.shared.reportFirstScreen(screen) }
            if phase == .app { consentsDone = true }
        }
        // Nome da spotter e iniziale dell'avatar per header, Oggi e Profilo.
        .environment(account)
        .task(id: auth.isReady) {
            guard auth.isReady else { return }
            await applyDebugFlags()
            handle(auth.state, from: nil)
            #if DEBUG
            // Dopo `handle`: l'evento di prova porta già l'id utente.
            sendSentryTestIfRequested()
            #endif
        }
        .onChange(of: auth.state) { old, new in
            handle(new, from: old)
        }
        .onChange(of: scenePhase) { _, phase in
            // Ritorno in primo piano: reinvio code + pull (con throttle).
            if phase == .active {
                Task { await sync?.syncNow() }
                AnalyticsProfileSync.refresh(in: context)
            }
        }
    }

    /// Analytics e profilo cloud reagiscono ai cambi di stato in un punto solo.
    private func handle(_ new: AuthState, from old: AuthState?) {
        switch new {
        case .signedIn(let id):
            guard identifiedUserId != id else { return }
            identifiedUserId = id
            AppServices.analytics.identify(userId: id)
            AnalyticsProfileSync.refresh(in: context)
            // Al report errori solo l'id Clerk: mai email, telefono o nome.
            AppServices.errors.setUser(id: id)
            // RevenueCat: l'abbonamento arriva al webhook con questo id (stato Pro sul server).
            AppServices.pro.identify(userId: id)
            if let backend = SupabaseBackend.shared {
                // Se l'utente ha già finito il setup (cache locale) l'app si apre subito.
                account.prepare(userId: id)
                // Profilo e sync in parallelo: il sync non aspetta più il profilo (~3 s all'avvio).
                // La FK delle carte non è un problema: un account nuovo non ha carte finché il setup
                // non è finito, e una carta rifiutata dal server resta in coda e si riprova.
                Task {
                    await AppServices.errors.measure("profile.load", operation: "profile") {
                        // Chi ha già finito il setup ha la riga: una richiesta in meno all'avvio.
                        if !ProfileAccount.isCachedOnboarded(id) {
                            do {
                                try await AppServices.errors.measure("profile.ensure", operation: "profile") {
                                    try await backend.ensureProfile(userId: id)
                                }
                            } catch {
                                AppServices.errors.record(error, area: .profile, step: "ensure_profile")
                            }
                        }
                        await account.load(userId: id)
                    }
                }
                Task {
                    await sync?.signedIn(userId: id)
                    // Le carte ripristinate dal cloud cambiano i contatori del profilo.
                    AnalyticsProfileSync.refresh(in: context)
                }
            }
        case .signedOut:
            identifiedUserId = nil
            consentsDone = false
            AppServices.errors.setUser(id: nil)
            AppServices.pro.identify(userId: nil)
            if let old, old != .signedOut {
                // Anche quando il server rifiuta la sessione salvata: via l'istantanea del profilo.
                ProfileSnapshot.clear()
                AppServices.analytics.track(.signedOut)
                AppServices.analytics.reset()
                RecognitionStats.reset()
            }
        case .guest:
            identifiedUserId = nil
            AppServices.errors.setUser(id: nil)
            AppServices.pro.identify(userId: nil)
        }
    }

    private func applyDebugFlags() async {
        guard !debugFlagsApplied else { return }
        debugFlagsApplied = true
        let d = UserDefaults.standard
        if d.bool(forKey: "resetAuth") {
            hasOnboarded = false
            try? await auth.signOut()
        }
        if d.bool(forKey: "skipAuth") {
            hasOnboarded = true
            if auth.state == .signedOut {
                auth.continueAsGuest()
                // Le carte demo esistono solo in questo percorso di debug.
                CardSeeder.seedIfNeeded(context)
            }
        }
        if d.bool(forKey: "showLogin") {
            hasOnboarded = true
            try? await auth.signOut()
        }
    }
}

#if DEBUG
extension RootGate {
    /// `-sentryTest YES`: un errore di prova al report errori (una volta per avvio).
    fileprivate func sendSentryTestIfRequested() {
        guard UserDefaults.standard.bool(forKey: "sentryTest") else { return }
        guard AnalyticsConsentStore.load() == .granted else {
            rootLog.notice("sentryTest: consenso statistiche non dato, Sentry è spento")
            return
        }
        AppServices.errors.breadcrumb("Prova report errori da launch argument", area: .debug)
        AppServices.errors.record(DebugTestError.sentryTest, area: .debug, step: "sentry_test")
        rootLog.notice("sentryTest: errore di prova inviato")
    }
}

/// Errore finto per `-sentryTest`: tipo e codice fissi, così l'issue si raggruppa.
private enum DebugTestError: Error { case sentryTest }
#endif

#Preview {
    RootGate()
        .modelContainer(for: [StoredCard.self, PlayerProfile.self], inMemory: true)
}
