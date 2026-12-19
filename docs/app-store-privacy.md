# Etichette privacy di App Store Connect

Risposte per **App Store Connect → Privacy dell'app**, verificate sul codice il 2026-12-16. Devono restare
coerenti con `site/privacy.html` e `CarSpot/PrivacyInfo.xcprivacy`: se cambia un SDK o un dato inviato, si
aggiornano tutti e tre.

- **URL informativa:** `https://carspot-eu.com/privacy.html` (inglese: `https://carspot-eu.com/en/privacy.html`)
- **L'app raccoglie dati?** Sì
- **Dati usati per tracciare l'utente?** Sì, solo **ID dispositivo** (AdMob, maggiorenni che accettano la
  richiesta di Apple)
- **Collegati all'identità?** Sì per tutte le righe: c'è sempre l'id dell'account o del dispositivo

| Dato (nome in App Store Connect) | Finalità da spuntare | Da dove viene |
|---|---|---|
| Nome | Funzionalità dell'app | Clerk |
| Indirizzo email | Funzionalità dell'app | Clerk |
| Numero di telefono | Funzionalità dell'app | Clerk |
| Posizione precisa | Funzionalità dell'app | Cella Community di ~50 m, facoltativa |
| Posizione approssimativa | Funzionalità, Analisi, Pubblicità di terzi, Pubblicità dello sviluppatore | Quartiere della carta; località da IP (Google) |
| Foto o video | Funzionalità, Analisi | Foto già sfocate, avatar, impronta numerica (col consenso) |
| Contenuti di gioco | Funzionalità, Analisi | Carte, punti, missioni, badge |
| ID utente | Funzionalità, Analisi | Id Clerk, nome utente |
| ID dispositivo (**tracciamento: sì**) | Funzionalità, Analisi, Pubblicità di terzi, Pubblicità dello sviluppatore | IDFA/AdMob, IDFV/RevenueCat, id di Mixpanel e Firebase |
| Cronologia acquisti | Funzionalità, Analisi | RevenueCat, Supabase |
| Interazione con il prodotto | Funzionalità, Analisi, Pubblicità di terzi, Pubblicità dello sviluppatore | Mixpanel, Google Analytics, AdMob, modulo di consenso Google |
| Dati pubblicitari | Analisi, Pubblicità di terzi, Pubblicità dello sviluppatore | AdMob, RevenueCat |
| Dati sui crash | Funzionalità, Analisi | Sentry, AdMob |
| Dati sulle prestazioni | Funzionalità, Analisi, Pubblicità di terzi, Pubblicità dello sviluppatore | Sentry, AdMob |
| Altri dati diagnostici | Funzionalità, Analisi, Pubblicità di terzi, Pubblicità dello sviluppatore | Sentry, AdMob |

**Da non dichiarare:** informazioni di pagamento (le gestisce Apple), anno di nascita e coordinate esatte
(restano sul telefono), cronologia delle ricerche (agli analytics va solo la lunghezza del testo), dati raccolti
da Apple con Mappe, riquadro della mappa per quartieri e Community (arrotondato a ~5 km e non
salvato: per Apple non è "raccolto").

## Perché alcune risposte

- **Posizione precisa.** Per Apple è precisa una posizione con almeno tre decimali di latitudine e longitudine
  (~111 m). La cella da 50 m è più fine, anche se nell'app la chiamiamo approssimata.
- **Anche i dati col consenso vanno dichiarati.** Statistiche ed errori sono facoltativi ma collegati all'id
  dell'account, quindi non rientrano nell'esenzione di Apple.
- **Le etichette sono più ampie del manifest dell'app.** Le finalità pubblicitarie e il tracciamento li
  dichiara il manifest di GoogleMobileAds; nelle etichette si sommano app e SDK.
- **`NSPrivacyTracking` assente nel manifest dell'app.** `true` richiede almeno un dominio di tracciamento
  ([TN3181](https://developer.apple.com/documentation/technotes/tn3181-debugging-invalid-privacy-manifest)).
  Google non ne pubblica e iOS blocca i domini elencati a chi non dà il permesso, quindi potrebbe fermare anche
  gli annunci non personalizzati. Da ricontrollare al primo caricamento su App Store Connect.

Fonti: [Apple, dettagli sulla privacy](https://developer.apple.com/app-store/app-privacy-details/) ·
[AdMob](https://developers.google.com/admob/ios/privacy/data-disclosure) ·
[RevenueCat](https://www.revenuecat.com/docs/platform-resources/apple-platform-resources/apple-app-privacy)
