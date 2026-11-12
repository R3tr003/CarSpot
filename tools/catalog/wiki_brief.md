# Brief: numeri veri dalle voci Wikipedia per le schede CarSpot

Leggi `in_NN.json` (un array di modelli di auto) e scrivi `out_NN.json` nella stessa cartella: un array
JSON valido, un oggetto per OGNI modello, stesso ordine e stesso `id`. Non toccare altri file, niente
commenti nel JSON.

Ogni modello in ingresso ha: `id`, `make`, `model`, `body`, `years` (anni attuali del catalogo, spesso
incompleti), `aliases`, `current` (numeri già noti da Wikidata, possono essere sbagliati),
`needs_texts` (true se mancano descrizione e curiosità), `evidence`: righe tratte dalle voci Wikipedia
(de, it, en) del modello e delle sue generazioni, ognuna con una sigla `S1`, `S2`…

## Cosa scrivere per ogni modello

```json
{
  "id": "mercedes-benz-classe-g",
  "year_start":     {"value": 1979, "src": "S1", "quote": "von = 1979"},
  "year_end":       {"value": null, "src": "S1", "quote": "bis ="},
  "power_kw_min":   {"value": 53,  "src": "S1", "quote": "(53–243 kW)"},
  "power_kw_max":   {"value": 463, "src": "S1", "quote": "(66–463 kW)"},
  "top_speed_kmh":  {"value": 240, "src": "S2", "quote": "240 km/h"},
  "acceleration_s": {"value": 4.4, "src": "S2", "quote": "4,4 s"},
  "price_eur_from": {"value": 128000, "estimate": true},
  "units_built":    {"value": 600000, "src": "S1", "quote": "insgesamt über 600.000 Fahrzeuge"},
  "segment": "J",
  "powertrains": ["petrol", "diesel", "electric"],
  "body_type": "suv",
  "name_eu": null
}
```

Se `needs_texts` è true aggiungi anche `description_it`, `description_en`, `fun_fact_it`, `fun_fact_en`,
`visual_cues_en`, `generations` con le regole di `details_brief.md` (stessa cartella degli script:
`tools/catalog/details_brief.md`), che vanno lette prima di iniziare.

### Numeri (le regole più importanti)

- Un numero "da fonte" ha `src` (la sigla della riga di evidenza) e `quote`: un pezzo COPIATO
  ESATTAMENTE dal testo di quella riga (5-80 caratteri) che contiene il numero. Uno script controlla
  che la citazione esista davvero e contenga il numero: se no il numero diventa una stima.
- Il numero può essere nell'unità della fonte e convertito da te: kW da PS/CV/hp, km/h da mph, euro da
  DM (÷ 1,95583) o lire (÷ 1936,27). Altre valute (sterline, dollari…) = stima.
- Se nelle righe non c'è, metti la tua stima migliore con `"estimate": true` (senza `src`/`quote`).
  Mai inventare una citazione. Mai copiare un numero da un'altra auto citata nel testo (preparatori
  come Brabus, versioni da corsa, concept, record, auto concorrenti).
- `year_start`: primo anno di produzione in serie del modello (prima generazione). `year_end`: ultimo
  anno, `null` se è ancora in produzione nel 2026 (in quel caso `src`/`quote` facoltativi).
- `power_kw_min` / `power_kw_max`: la versione meno e più potente di TUTTE le generazioni, in kW.
- `top_speed_kmh`: velocità massima della versione più veloce (di serie, non preparata), in km/h.
- `acceleration_s`: 0-100 km/h della versione più veloce, un decimale. Un 0-60 mph vale come 0-100
  solo come stima.
- `price_eur_from`: prezzo di listino da nuova della versione base, in euro, dell'ultima generazione
  venduta in Europa. Per le auto d'epoca il listino originale convertito (nominale, senza inflazione).
  Quasi sempre è una stima: va bene, purché sensata.
- `units_built`: esemplari prodotti in totale, solo se la fonte lo dice; altrimenti `null` (niente
  stima). Per le serie limitate (Ferrari F40…) è importante.
- Interi, tranne `acceleration_s`. Numeri plausibili: velocità 50-500, 0-100 tra 1,5 e 40 s.

### Altri campi

- `segment`: A, B, C, D, E, F, J, M, S oppure null (vedi `details_brief.md`).
- `powertrains`: sottoinsieme di petrol, diesel, hybrid, plug_in_hybrid, electric, hydrogen, lpg, cng.
  "hybrid" solo per ibridi veri (full/mild dichiarati), non per un semplice start&stop.
- `body_type`: la carrozzeria più tipica, una fra utilitaria, berlina, station_wagon, suv, monovolume,
  coupe, cabrio, sportiva, pickup, furgone. `sportiva` per supercar/sportive pure; una Classe G è `suv`,
  una Panda `utilitaria`, una Golf `berlina`.
- `name_eu`: solo se il nome del catalogo NON è quello usato in Italia/Europa (es. "Fit" → "Jazz",
  "morning" → "Picanto", "ONE" → "One"), altrimenti `null`. Senza la marca.

Alla fine controlla che il file sia JSON valido
(`python3 -c "import json;json.load(open('out_NN.json'))"`) e che ci siano tutti gli `id`. Rispondi
con una riga: quanti modelli, quanti numeri da fonte e quante stime.
