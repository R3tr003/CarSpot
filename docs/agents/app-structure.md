# Struttura dell'app (dettagli)

Letto da CLAUDE.md quando si lavora su auth/onboarding, servizi esterni o guscio a tab.

## Gate iniziale (auth)
`RootGate` decide cosa mostrare: **onboarding → login → setup profilo → app** in base a
`@AppStorage("hasOnboarded")`, `AppServices.auth.state` (`signedOut`/`guest`/
`signedIn(userId:)`) e `ProfileAccount.needsSetup` (`profiles.onboarded_at` null).
`OnboardingFlow` = carosello Flighty (pag.0 statica con la macchina, le altre animate) +
**ultima pagina consenso statistiche** (GDPR, non saltabile).
`LoginView` = sfondo animato `DottedBackdrop` + Apple + Google + **email** e **telefono** con
codice OTP (`CodeSignInView`, niente password: accesso o registrazione nello stesso flusso).
Niente modalità ospite in UI (`.guest` solo per il debug `-skipAuth`).
**Clerk (`legal_consent_enabled`):** la frase "Continuando accetti…" di `LoginView` è il
consenso legale che `ClerkAuthService` invia alla registrazione (`legalAccepted`), anche
dopo OAuth (`finish`: senza, la registrazione resta `missing_requirements`, nessuna
sessione). Il telefono funziona solo con l'email non obbligatoria nel dashboard. Impostazioni
dell'istanza: `GET https://<frontend-api>/v1/environment?_is_native=true` (`user_settings`).
`ProfileSetupFlow` (solo la prima volta, dopo il login): nome da spotter univoco
(`^[a-z0-9_.]{3,20}$`, controllo disponibilità) → fotocamera → posizione → Community (solo 14+) →
statistiche (se mai chieste) → foto → "Pronto" (scrive `onboarded_at`). Con l'account già pronto
`RootGate` mostra solo le domande senza risposta su questo telefono (`SetupPending`). Offline o senza Supabase non blocca mai l'accesso.

**Servizi esterni dietro protocollo** (`CarSpot/Services/AppServices.swift`):
- `AppServices.auth: AuthService` → `ClerkAuthService` (ClerkKit) se `Secrets.clerkPublishableKey`
  è una `pk_…`, altrimenti `LocalAuthService` (login simulato, offline). Il token Clerk
  (TTL 1 min) va chiesto a ogni richiesta con `sessionToken()`, mai salvato.
- `SupabaseBackend` (supabase-swift) usa il token Clerk via `accessToken`: **mai usare
  `client.auth`**. Profilo creato lazy al primo login (`ensureProfile`) e anche dal
  webhook Clerk (`supabase/functions/clerk-webhook`, firma Svix, `verify_jwt=false`):
  `user.created` → profilo, `user.deleted` → cancella foto + profilo (cascade). Gli utenti
  con email/telefono stanno in **Clerk**; in Supabase solo `public.profiles` (niente PII).
- `AppServices.analytics: AnalyticsService` → `MixpanelAnalytics` (progetto **EU**,
  `api-eu.mixpanel.com`, niente geolocalizzazione IP) se c'è il token, altrimenti no-op.
  **Nulla parte senza consenso** (`.granted`). Eventi solo tipizzati (`AnalyticsEvent`),
  identify solo con l'id Clerk: mai email, nomi, foto, targhe, coordinate.
- Pacchetti SPM: ClerkKit 1.6.x, Supabase 2.55.x, Mixpanel 7.0.x (`Package.resolved` è
  committato). Sign in with Apple **non ancora attivo**: serve l'Apple Developer Program
  (vedi Gotcha "Personal Team"); fino ad allora il bottone Apple con Clerk dà errore inline.
- NON aggiungere chiavi/endpoint nelle view.

## Shell (stile Flighty)
`RootShellView` = **`TabView` nativa di iOS 26** (la barra è Liquid Glass autentico —
NON sostituirla con una barra custom, l'utente la vuole nativa). **3 tab + camera**
come Flighty: Oggi/Collezione/Mappa + Cattura come `role: .search` (cerchio camera a
destra). Niente tab Profilo: il **profilo si apre toccando l'avatar** nello
`SheetHeader` (env `\.openProfile`), presentato come `.sheet` annidato. **Struttura
(2026-10-21):** alla radice UNA sola `MKMapView` (`MapHost`/`MapSlot` in
`MapBackground.swift`, configurata una volta, non si ricarica) e sopra un **pannello di
sistema** (`.sheet` sempre presentato, `interactiveDismissDisabled`) che CONTIENE la
`TabView`: detent piccola (`.height(200)`: titolo + tab bar), media (`.fraction(0.5)`),
`.large`; `presentationBackgroundInteraction(.enabled)` (mappa sempre toccabile),
`presentationContentInteraction(.resizes)`, sfondo `CSColor.panel` (ripetuto sotto ogni tab: la `TabView` dipinge bianco di sistema). Il tema (`AppAppearance`) va dichiarato con `.preferredColorScheme` dentro ogni sheet e applicato anche ai controller presentati: quello della radice non ci arriva. NON tornare a un
pannello fatto a mano (il vecchio `SheetCard` si trascinava solo dalla cima e non era
fluido). La Cattura è il tab `role: .search` ma apre `CaptureView` in
`.fullScreenCover` (con X per chiudere); la tab resta selezionata e mostra la cronologia
(`CaptureHistoryView`, dal 2026-10-25).
Niente polilinee, solo marker. Le schermate sono **contenuto incorporabile**: niente
sfondo/NavigationStack proprio (tranne Collection, che spinge al dettaglio), header via
`SheetHeader` (titolo + share + avatar a destra).

## Annunci (AdMob, dal 2026-11-12)
`AppServices.ads: AdService` → `GoogleAdsService` se `AppConfig.isAdMobConfigured` (Debug: unità di
prova Google; Release: unità vere "Cattura ogni 2 scatti" e "Pass senza annunci"), altrimenti `NoopAds`. Avvio in `RootShellView` a
guscio sbloccato: consenso Google (UMP) → tracciamento Apple solo ai maggiorenni → SDK. Età da
`AgeGate` (anno di nascita solo sul telefono, passo del setup + Impostazioni; sconosciuta = minore).
`AdPolicy`: interstitial ogni 2 scatti, subito dopo lo scatto (`CaptureViewModel.runPipeline`);
video con premio facoltativo in Cattura = 2 scatti senza annunci.
Eventi annunci anche a RevenueCat (pagina Ads): adattatore `RevenueCatAdMob` (`loadAndTrack`, placement
`capture_interstitial` / `ad_free_pass_rewarded`); il delegato si mette solo con
`setTrackingFullScreenContentDelegate`. `purchases-ios-spm` e `purchases-ios-admob` alla stessa versione esatta.
Tetto di classificazione per età (adulti: quello di AdMob, aperto; 13–17: T; sotto 13 o
sconosciuta: G); le categorie bloccate su AdMob valgono per tutti. Raccolta posizione dell'SDK spenta.

## CarSpot Pro e limiti (dal 2026-11-13; RevenueCat, Superwall scartato dall'utente lo stesso giorno)
Paywall: uno solo, **nativo** (`Features/Pro/ProPaywallView`, decisione utente 2026-12-16: confronto
Gratis/Pro; quello ospitato da RevenueCat non si usa più). Foglio dal controller più in alto, X a
sinistra, a ogni apertura a chi non è Pro e da Cattura/Impostazioni. Piani (`ProPlan`), prezzi e prova
vengono dall'offering corrente `default`; si compra il `Package`, così il ricavo resta legato
all'offering, e `trackCustomPaywallImpression` ("pro_compare") conta le aperture su RevenueCat.
Prezzi decisi: 2,99 €/mese, 19,99 €/anno con 7 giorni gratis solo sull'annuale (Test Store solo in USD).
"Gestisci abbonamento" = Customer Center. `AppServices.pro: ProService` → `StorePro` (RevenueCat;
StoreKit diretto solo senza chiave).
Per vendere davvero mancano: Apple Developer Program, i due prodotti su App Store Connect con la prova
sull'annuale, e in RevenueCat → CarSpot iOS la chiave App Store Connect API e la In-App Purchase key.
Pro = entitlement `car_spot_pro` di RevenueCat oppure abbonamento StoreKit attivo (`AppConfig.proProductIDs`).
Prove: in Debug la chiave Test Store di RevenueCat (progetto `proj171d640d`, prodotti `monthly`/`yearly`, offering `default`); `Config/CarSpot.storekit` serve solo senza RevenueCat; `-pro YES` (DEBUG). Pro = niente annunci e limiti
×5. Limiti in `Services/Pro/CaptureQuota` (5/giorno, 25/settimana di calendario; contano le catture
arrivate al riconoscimento, anche senza auto), indicatore nella tab Cattura, blocco sulla fotocamera.
Server: `Purchases.logIn` con l'id Clerk (`ProService.identify`, da `RootGate`); il webhook di
RevenueCat chiama l'Edge Function `revenuecat-webhook` (header Authorization =
`REVENUECAT_WEBHOOK_AUTH`) → `public.apply_pro_subscription` / `transfer_pro_subscriptions` →
`private.pro_subscriptions` + `profiles.is_pro` (leggibile dai loggati, scritto solo dal server;
migration 0021–0022).
