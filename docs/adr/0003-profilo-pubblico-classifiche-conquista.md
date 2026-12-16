---
status: accepted
---

# Profilo pubblico, classifiche e conquista dei quartieri (opt-in, 14+)

Decisione utente 2026-11-13. La Community era anonima: niente nomi utente né foto, solo spot in celle
di ~50 m. Per dare al gioco una sfida fra persone, chi attiva **"Partecipa alle classifiche"** rende
pubblici nome utente, avatar (qualsiasi foto scelta dall'utente), livello, PE (totali e della
settimana), carte per rarità e i **quartieri** in cui è in classifica o che ha conquistato. Le
classifiche sono settimanali (principale), di sempre e per quartiere; a fine settimana chi è primo in
un quartiere lo **conquista** e riceve PE.

Regole fisse:

- **Opt-in (GDPR):** un solo interruttore, spento di default, chiesto in onboarding con un'anteprima;
  vale anche per gli spot sulla mappa Community. Spegnerlo toglie subito il profilo dalle classifiche.
- **Minori:** si partecipa solo con anno di nascita indicato e almeno 14 anni (età sconosciuta =
  minore). Il controllo è sul telefono: al server va solo l'opt-in, mai età o anno di nascita.
- **Mai il nome accanto a un punto:** gli spot sulla mappa restano anonimi; il nome compare solo in
  aggregati per quartiere e per settimana, senza orari. Posizione esatta e foto delle carte restano private.
- **Quartieri precisi:** confini veri (poligoni in `public.neighborhoods`) e assegnazione sul server
  dalla cella di ~50 m, non il nome restituito dal reverse geocoding del telefono.
- **Punteggi dal server:** classifiche e conquiste si calcolano solo da carte verificate e PE decisi
  dai trigger; il telefono non manda punteggi.
- **Moderazione (App Store 1.2):** filtro sui nomi utente, controllo automatico dell'avatar al caricamento,
  "Segnala", "Blocca" e "Nascondimi dalle classifiche".

## Considered Options

- **Community anonima per sempre** (regola 2026-11-09): massima privacy, ma niente sfida fra persone,
  che l'utente considera centrale per la retention. Superata.
- **Pubblico di default (opt-out):** più giocatori in classifica, ma per il GDPR il profilo pubblico
  richiede un consenso esplicito. Scartata.
- **Nome utente sugli spot della mappa:** più "social", ma rivela abitudini e casa di una persona.
  Scartata.
- **Quartiere dal reverse geocoding:** gratis e già presente, ma impreciso e diverso fra telefoni;
  una conquista contesa su nomi sbagliati non regge. Scartata.

## Consequences

- Cambia la promessa "niente nomi utente né foto" della Community: vanno aggiornati testi in app,
  informativa privacy, etichette privacy dell'App Store e la regola di privacy in CLAUDE.md.
- Servono i confini dei quartieri per ogni città giocata (import da dati aperti) e uno storico dei PE
  per la classifica settimanale (oggi c'è solo il totale).
- La conquista è un quarto momento celebrativo, oltre ai tre di `design.md`.
- Sulla mappa (decisione utente 2026-11-13): quartiere non conquistato = area grigio chiaro;
  conquistato = colore del giocatore che lo tiene, preso da una **palette fissa nostra** (abbinata
  all'avatar, uguale per tutti i telefoni), mai un colore libero né l'accento dell'utente.
- Il GPS falsificato resta possibile: limiti di punti per giorno e per quartiere, e una carta per
  modello per settimana, ne riducono l'effetto.
