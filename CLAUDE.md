# CLAUDE.md — CarSpot

App iOS nativa (SwiftUI · iOS 26 · Swift 6) che trasforma il car spotting reale in un gioco
di carte collezionabili. Concept e roadmap: [PROGETTO.md](PROGETTO.md). Stato e storico:
[docs/agents/status.md](docs/agents/status.md).

## Verifica

```bash
# Unica verifica permessa: compila app + test, senza simulatore né installazione
xcodebuild -project CarSpot.xcodeproj -scheme CarSpot -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build \
  -clonedSourcePackagesDirPath .spm-cache \
  build-for-testing 2>&1 | grep -E "error:|TEST BUILD SUCCEEDED|BUILD FAILED"
```

- **L'utente installa e prova sul suo iPhone da Xcode.** I simulatori restano spenti (anche
  per `xcodebuild test`: accenderli blocca il suo Xcode) e non si fa install/launch. Finito un
  lavoro: build verde → riepilogo di cosa provare sul telefono.
- Synchronized root group: i file in `CarSpot/` e `CarSpotTests/` entrano da soli nei target;
  `project.pbxproj` non si edita per aggiungere o spostare file.
- Xcode bloccato, firma, bundle id, icona, modello di riconoscimento, launch argument di
  debug: [docs/agents/xcode.md](docs/agents/xcode.md).

## Sessioni parallele e subagent

- Stessa cartella, niente worktree, ognuna sui suoi file; i commit li fa la sessione principale.
- **Le sessioni secondarie non compilano** (decisione utente 2026-12-19: rallentavano tutto).
  Scrivono il codice, chiudono con file toccati, dubbi e chiavi nuove di `Localizable.xcstrings`.
  La build la fa solo la sessione principale, una volta, quando tutte hanno finito; poi
  rimanda a ciascuna le correzioni.
- Lavoro a lotti (es. dati del catalogo): prima uno script deterministico; LLM solo dove serve,
  2–3 subagent alla volta, Haiku dove basta. Il 2026-11-09 tredici agenti Sonnet in parallelo
  hanno esaurito in minuti il limite di 5 ore dell'account.
- Skill da chiamare per situazione: [docs/agents/skills.md](docs/agents/skills.md).

## Regole di progetto

- **Privacy:** volti e targhe sfocati **on-device** (Vision) PRIMA di qualsiasi invio o
  salvataggio, fail-closed. Al cloud vanno solo l'area/quartiere e una cella fissa di ~50 m
  calcolata sul dispositivo (griglia deterministica, mai jitter casuale; solo con la
  condivisione Community attivata dall'utente, opt-in; decisione 2026-11-09). La posizione
  esatta resta solo sul dispositivo (SwiftData, esclusa da `CloudCard`) e la vede solo il
  proprietario sulla sua mappa. Analytics e log: nessuna coordinata, neanche la cella.
  Annunci (AdMob): mai posizione (`coarseLocationCollectionEnabled = false`), mai età o anno di
  nascita (restano sul telefono); età sconosciuta = trattata da minore.
  Profilo pubblico e classifiche ([ADR 0003](docs/adr/0003-profilo-pubblico-classifiche-conquista.md)):
  solo con "Partecipa alle classifiche" (opt-in, 14+ verificato sul telefono); pubblici nome
  utente, avatar, livello, PE, carte per rarità e quartieri. Mai il nome accanto a uno spot o a un orario.
- **Chiavi API solo sul server:** il riconoscimento passa sempre dalla Edge Function
  `recognize` (cartella `supabase/`), che riceve solo l'immagine già anonimizzata.
- **Dipendenze esterne dietro protocollo:** implementazione Mock/locale (default, offline) e
  remota (Supabase) scelta in `AppConfig`; endpoint e chiavi fuori dalle view.
- **Stringhe:** chiavi italiane in `Localizable.xcstrings` (`sourceLanguage` = `it`,
  `developmentRegion` = `en` come ripiego) con traduzione `en`. Le aggiunge la sessione
  principale a fine lavoro e toglie quelle non più nel codice.
- **Commenti** in italiano, brevi.
- Regole per area, caricate da sole quando si toccano quei file: `.claude/rules/swift.md`,
  `design.md` (UI e design system), `supabase.md`.
