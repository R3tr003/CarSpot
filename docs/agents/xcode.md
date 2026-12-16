# Xcode, firma e strumenti — gotcha verificati

Letto da CLAUDE.md quando Xcode si blocca, la firma o il bundle id danno problemi, si tocca
l'icona o il modello di riconoscimento, o servono i launch argument per le prove sul telefono.

- **Bundle id = `com.carspot.andrea.app`** (Personal Team). `com.carspot.app` è di un altro
  team Apple: cambiarlo va chiesto (va aggiornato anche nei Native applications di Clerk).
  Leggilo da `PRODUCT_BUNDLE_IDENTIFIER`; per "riparare" mai `uninstall`/`erase`.
- **Run da Xcode che compila ma non avvia:** il target deve avere `productReference` →
  `CarSpot.app` e lo schema condiviso un `BuildableProductRunnable` con
  `BuildableName = "CarSpot.app"` (sistemato il 2026-10-20).
- **Personal Team gratuito:** niente Sign in with Apple, Push/APNs, Associated Domains.
  Aggiungerle rompe il provisioning: fino all'Apple Developer Program nessun
  `CODE_SIGN_ENTITLEMENTS` con quelle capability.
- **Xcode fermo su "Preparing Editor Functionality"** o `simctl` che non risponde:
  CoreSimulator appeso → `killall -9 com.apple.CoreSimulator.CoreSimulatorService`, poi
  `xcrun simctl shutdown all`. Non cancella nulla; mai `erase`.
- **Info.plist:** generato da Xcode (`INFOPLIST_KEY_…`) + `Config/CarSpot-Info.plist` (fuori da
  `CarSpot/` apposta: nel gruppo sincronizzato verrebbe copiato come risorsa) per le chiavi che i
  build setting non sanno scrivere: `GADApplicationIdentifier = $(ADMOB_APP_ID)` (senza, l'SDK
  annunci si ferma all'avvio) e `SKAdNetworkItems`. `ADMOB_APP_ID` = App ID vero di CarSpot anche in
  Debug (va bene con le unità di prova di `AppConfig`). Controllo: `plutil -p build/Build/Products/Debug-iphonesimulator/CarSpot.app/Info.plist`.
- **Pacchetti Swift:** le build da riga di comando li prendono da `.spm-cache/` (uno solo,
  ~5 GB, condiviso). Pacchetto aggiunto via pbxproj → in Xcode serve Reset Package Caches.
- **Icona app (`AppIcon.icon`):** i livelli si rigenerano con `design/icon/build_icon_layers.py`;
  anteprime con `"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
  <file.icon> --export-image --rendition Default|Dark|TintedDark|ClearLight …`. Chiaro/scuro
  si fa con `fill-specializations` dello sfondo: le specializzazioni per livello
  (immagine o fill) il renderer non le applica.
- **Riconoscimento on-device:** `CarSpot/Services/Recognition/Resources/CarEncoder.mlpackage`
  (93 MB) è gitignorato. Si rigenera con `tools/recognition-trial`: `convert_coreml.py`, poi
  `catalog_embeddings.py build` + `export-app` (anche quando cambia il catalogo). Se manca,
  `AppConfig` usa il mock senza errori.
- **Launch arguments di debug:** `-skipAuth YES` (salta onboarding+login, ospite),
  `-showLogin YES`, `-resetAuth YES`, `-startTab today|collection|capture|map|profile`,
  `-autoCapture YES` (+ `-autoSave YES`) per la pipeline con immagine sintetica,
  `-sampleDetails YES` (schede auto d'esempio sui modelli senza `CatalogModelDetails`),
  `-sentryReplay YES` (Session Replay in debug, spento di default: falsa le prove di fluidità),
  `-celebrateLevel N` (mostra la celebrazione del livello N all'avvio, non tocca il livello salvato).
  `-pro YES` (finge CarSpot Pro: niente annunci né paywall), `-noQuota YES` (catture senza limite).
- **Acquisti in prova:** `Config/CarSpot.storekit` è collegato allo schema (Run → Options →
  StoreKit Configuration): prodotti Pro finti, gestibili da Debug → StoreKit → Manage Transactions.
  Fuori da una run di Xcode i prodotti non esistono finché non ci sono su App Store Connect.
