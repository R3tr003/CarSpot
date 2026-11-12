# Google Analytics 4 (Firebase)

GA4 riceve **gli stessi eventi e le stesse proprietà** di Mixpanel (nomi in
[tracking-plan.md](tracking-plan.md)), in parallelo: `FanOutAnalytics` manda ogni chiamata a
entrambi. Codice: `CarSpot/Services/Analytics/GoogleAnalyticsService.swift`. Mixpanel resta
la fonte per funnel/retention "fini"; GA4 serve per i report gratuiti senza tetto di report
salvati.

## Come funziona nell'app

- SDK `firebase-ios-sdk`, prodotto **`FirebaseAnalyticsCore`** (niente IDFA, niente
  AdSupport). Config da `Secrets.swift` (`firebaseAppID`, `firebaseSenderID`,
  `firebaseAPIKey`, `firebaseProjectID`), niente `GoogleService-Info.plist`. Valori vuoti o
  `YOUR-…` → GA spento (`AppConfig.isFirebaseConfigured`).
- **Consenso:** Firebase viene configurato solo quando il consenso è `granted`. Prima non
  esiste: nessun evento, neanche quelli automatici (`first_open`, `session_start`). Revoca →
  `setAnalyticsCollectionEnabled(false)` (persistito). Consent Mode v2: `analytics_storage`
  concesso, `ad_storage` / `ad_user_data` / `ad_personalization` sempre negati.
- `identify` → `setUserID` (id Clerk). `reset` → `setUserID(nil)` + `resetAnalyticsData()`.
- Super properties → `setDefaultEventParameters`: `build`, `app_language`, `environment`,
  `recognition_engine`, `recognition_version` (`app_version`, modello telefono, OS e paese li
  raccoglie GA da sé).
- Profilo → user properties (stringhe ≤ 36 caratteri). Stesse chiavi di Mixpanel tranne
  `app_language` (già parametro evento). `first_capture_at` = `yyyy-MM-dd`.
- Booleani → `"true"` / `"false"` (GA4 non ha il tipo bool).
- Interi usati come dimensioni (`rank`, `top1_confidence`, `level`, `step`) → testo: come
  numeri GA4 li mostra `(not set)` (verificato col Data API il 2026-11-06). Solo su GA: Mixpanel
  continua a riceverli come numeri.

### Differenze rispetto a Mixpanel

| Mixpanel | GA4 |
|---|---|
| `flush` prima dell'opt-out: `analytics_disabled` arriva sempre | niente flush: `analytics_disabled` può non arrivare (contarlo su Mixpanel) |
| `people.setOnce` | `setUserProperty` normale (i due valori "once" sono comunque stabili) |
| geolocalizzazione da IP spenta nell'SDK | va spenta nell'Admin (sotto): GA deriva la città dall'IP |
| residenza dati EU | GA4 non ha residenza EU: aggiornare la privacy policy (`site/privacy.html`, `site/en/privacy.html`) e le Privacy Nutrition Label |

## Setup (una volta)

1. **Progetto Firebase + app iOS** (bundle `com.carspot.andrea.app`), poi in console:
   Impostazioni progetto → Integrazioni → **Google Analytics → Attiva** (crea account e
   proprietà, accetta i termini). Copiare `GOOGLE_APP_ID`, `GCM_SENDER_ID`, `API_KEY`,
   `PROJECT_ID` da `GoogleService-Info.plist` in `CarSpot/Services/Secrets.swift`.
2. **Privacy nell'Admin GA4** (Amministrazione → Raccolta dati):
   - *Raccolta dati granulari su posizione e dispositivo* → **disattivata per tutte le
     regioni** (regola "mai città/zona").
   - *Google Signals* → **disattivato**.
   - *Ads personalization* → disattivata per tutte le regioni.
3. **Dimensioni, metriche, key event, conservazione 14 mesi** (idempotente):
   ```bash
   python3 tools/ga4/setup_ga4.py car-spot-512819 562207279
   ```
   Il login gcloud con scope Analytics è bloccato da Google ("This app is blocked"): lo
   script usa il service account `ga4-setup@car-spot-512819.iam.gserviceaccount.com`
   (Editor sulla proprietà GA4, impersonato dal tuo utente gcloud). Come crearlo è nel
   docstring dello script.
   Crea 44 dimensioni evento, 17 metriche (3 in millisecondi), 16 dimensioni utente
   (prefisso `user_`), key event `signed_in`, `profile_setup_completed`, `card_saved`.
   Evento o proprietà nuovi: aggiungerli agli elenchi dello script e rilanciarlo.
4. **Verifica:** in Xcode, schema → Run → Arguments → `-FIRDebugEnabled`, poi GA4 →
   Amministrazione → **DebugView**. Nei report filtrare `environment = production`.

> Le dimensioni custom valgono solo dai dati ricevuti **dopo** la creazione: lanciare lo
> script prima della prima build con GA attivo.

## Dashboard (report e esplorazioni)

GA4 non ha API per creare report o esplorazioni: si fanno a mano una volta, partendo da
queste ricette (stesse definizioni del tracking plan). Filtro su tutte:
`environment` = `production`.

### Raccolta "CarSpot" (Report → Libreria → Crea raccolta)

Report dettagliati personalizzati, ognuno = "Eventi" con filtro sul nome evento:

| Report | Evento | Dimensione principale | Metriche |
|---|---|---|---|
| Crescita | — (Panoramica utenti) | Data | Utenti attivi, Nuovi utenti, DAU/MAU |
| Catture | `capture_completed` | `outcome`, poi `source` | Conteggio eventi, Media `duration_ms` |
| Carte salvate | `card_saved` | `rarity` | Conteggio eventi, Somma `xp_gained`, Utenti |
| Marche | `card_saved` | `make` | Conteggio eventi; secondaria `is_new_make` |
| Riconoscimento | `recognition_completed` | `confidence_level` | Conteggio; secondaria `recognition_version` |
| Scelta candidato | `candidate_selected` | `rank` | Conteggio, Media `chosen_confidence` |
| Accesso | `signed_in` / `sign_in_failed` | `method` / `reason` | Conteggio, Utenti |
| Sfide e livelli | `challenge_claimed` / `level_up` | `id` / `level` | Conteggio, Somma `reward` |
| Navigazione | `tab_viewed` | `name` | Conteggio, Utenti |
| Reveal | `reveal_viewed` | `skipped` | Conteggio, Media `watched_ms` |

### Esplorazioni (Esplora → Vuota)

**Funnel** (tecnica "Esplorazione della canalizzazione", canalizzazione chiusa):

1. **Attivazione** (7 giorni): `app_opened` → `signed_in` → `profile_setup_completed` →
   `capture_completed` con `outcome = success` → `card_saved`. Scomposizione: `method`.
2. **Accesso:** `sign_in_started` → `signed_in`; scomposizione `method`.
3. **Setup profilo:** `setup_step_completed` con `step` = `welcome` → `real_name` →
   `username` → `permissions` → `photo` → `profile_setup_completed`.
4. **Cattura:** `capture_started` → `capture_completed (success)` → `card_saved`;
   scomposizione `source`.
5. **Riconoscimento:** `capture_started` → `recognition_completed` → `candidate_selected`;
   scomposizione `confidence_level`.
6. **Scelta manuale:** `none_of_these_tapped` → `manual_model_selected` →
   `manual_confirm (confirmed = true)` → `review_submitted` → `review_resolved (approved)`.
7. **Reveal:** `reveal_viewed` → `reveal_action`; scomposizione `action`.

**Formato libero:**

- **Abbandoni cattura:** righe `phase`, valori Conteggio eventi, filtro
  `capture_abandoned`.
- **Calibrazione:** righe `top1_confidence`, colonne `rank`, valori Conteggio eventi, filtro
  `candidate_selected` (quota di `rank = 1` per fascia di confidenza).
- **Precisione per marca:** righe `top_make`, filtro `recognition_completed`, metrica
  Conteggio; confrontare con `none_of_these_tapped`.
- **Motore vicino?** filtro `manual_model_selected`, righe `make` e `in_engine_top50`,
  valori `rank_in_engine` (somma) e Conteggio eventi: media = somma / conteggio.

**Coorte** (tecnica "Esplorazione delle coorti"): inclusione `card_saved`, ritorno
`app_opened`, granularità giornaliera e settimanale (retention 1/7/30). Scomposizione
`user_first_capture_result`.

### Segmenti di pubblico (Amministrazione → Segmenti di pubblico)

| Pubblico | Condizione |
|---|---|
| Attivati | evento `card_saved` almeno 1 volta |
| Collezionisti | `card_saved` ≥ 5 nella finestra di 7 giorni |
| A rischio | `card_saved` in passato **e** esclusione: `app_opened` negli ultimi 7 giorni |
| Leggendari | `user_legendary_count` ≠ `0` |
| Registrati non attivati | `profile_setup_completed` e non `card_saved` entro 3 giorni (sequenza) |
| Nuovi utenti | `signed_in` con `is_new_user = true` |

## Limiti GA4 da ricordare

- Nomi evento ≤ 40 caratteri, parametri ≤ 25 per evento, valori stringa ≤ 100 (l'app tronca),
  user property ≤ 36. Prefissi vietati: `firebase_`, `google_`, `ga_`.
- Piano gratuito: 50 dimensioni evento (usate 44), 25 utente (16), 50 metriche (17).
- I dati arrivano nei report standard dopo 24–48 h; in tempo reale solo "Tempo reale" e
  DebugView.
