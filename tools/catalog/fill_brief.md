# Brief: stime e testi per le schede CarSpot (passo "fill")

Leggi `fill_in_NN.json` e scrivi `fill_out_NN.json` nella stessa cartella: un array JSON valido, un oggetto
per OGNI modello, stesso ordine e stesso `id`. Non toccare altri file.

Ogni modello ha `id`, `make`, `model`, `body` (carrozzeria attuale del catalogo), `known` (numeri GIÀ
verificati da fonte: non ripeterli e non contraddirli), `missing` (campi da stimare), `needs_texts`.

Per ogni modello scrivi:

```json
{"id": "…", "price_eur_from": 23500, "acceleration_s": 9.8,
 "segment": "B", "powertrains": ["petrol", "diesel"], "body_type": "utilitaria", "name_eu": null}
```

- Per ogni campo in `missing` la tua stima migliore, come numero semplice (sarà marcata come stima):
  `price_eur_from` = listino da nuova della versione base in euro (auto d'epoca: listino originale
  convertito, nominale); `top_speed_kmh` e `acceleration_s` (0-100, un decimale) della versione più
  veloce di serie; `power_kw_min`/`power_kw_max` in kW su tutte le versioni; `year_start` primo anno
  di produzione. Coerenti con `known` (es. 0-100 compatibile con potenza e velocità note). Se un
  valore non ha senso (auto che non arriva a 100 km/h) metti null.
- `segment`: A citycar, B utilitaria, C compatta, D media, E grande, F lusso, J SUV/fuoristrada,
  M monovolume, S sportiva/coupé/cabrio; null per furgoni e pick-up.
- `powertrains`: sottoinsieme di petrol, diesel, hybrid, plug_in_hybrid, electric, hydrogen, lpg, cng.
- `body_type`: utilitaria, berlina, station_wagon, suv, monovolume, coupe, cabrio, sportiva, pickup, furgone.
- `name_eu`: solo se il nome del catalogo non è quello usato in Italia/Europa, altrimenti null.
- Se `needs_texts` è true aggiungi `description_it`, `description_en` (2-3 frasi tue, max 500
  caratteri, stessi fatti nelle due lingue, niente superlativi, niente fatti incerti),
  `fun_fact_it`, `fun_fact_en` (una curiosità vera e verificabile, max 250 caratteri, oppure null in
  entrambe se non sei sicuro), `visual_cues_en` (inglese, max 280 caratteri, solo aspetto visibile in
  foto: carrozzeria, proporzioni, fari, griglia, linea del tetto; niente marca, colori, prestazioni),
  `generations` (array `{"name", "code", "yearStart", "yearEnd"}` in ordine, `[]` se non sei sicuro).

Alla fine controlla con python3 che il JSON sia valido e contenga tutti gli id. Rispondi con una riga.
