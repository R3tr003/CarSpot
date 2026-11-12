# Brief: schede dei modelli del catalogo CarSpot

Leggi `in_NN.json` (lista di modelli di auto). Per OGNI modello della lista scrivi un oggetto in
`out_NN.json` (stesso NN, stessa cartella), un array JSON valido, stesso ordine, stesso `id`.
Non toccare altri file. Niente commenti nel JSON.

Ogni oggetto in ingresso ha: `id`, `make`, `model` (nome nel catalogo), `body` (carrozzeria del
catalogo), `years` [inizio, fine], `aliases`, `wikidata_description`, `wikidata_items` (etichette
degli item Wikidata collegati: spesso sono le generazioni), `wikidata_facts` (numeri già di fonte).

## Formato di uscita (per modello)

```json
{
  "id": "volkswagen-golf",
  "skip": false,
  "segment": "C",
  "powertrains": ["petrol", "diesel", "hybrid", "plug_in_hybrid", "electric"],
  "estimates": {"power_kw_min": 81, "power_kw_max": 245, "top_speed_kmh": 250, "acceleration_s": 4.7,
                "seats": 5, "price_eur_from": 30000, "length_mm": 4284, "weight_kg": 1300,
                "built_in": ["DE"]},
  "generations": [{"name": "Golf I", "code": "17", "yearStart": 1974, "yearEnd": 1983}],
  "description_it": "…", "description_en": "…",
  "fun_fact_it": "…", "fun_fact_en": "…",
  "visual_cues_en": "…"
}
```

- `skip: true` (e tutto il resto omesso) SOLO se la voce non è un vero modello di auto riconoscibile
  (es. una categoria generica tipo "sport utility vehicle" o "coupe" di una marca, un nome senza senso).
  Una voce che raggruppa più modelli storici (es. "full-size Ford") NON è da saltare se si può
  descrivere onestamente; in dubbio, salta.
- `segment`: segmento europeo, uno fra A (citycar), B (utilitaria), C (compatta), D (media),
  E (grande/executive), F (lusso), J (SUV/crossover/fuoristrada), M (monovolume/MPV),
  S (sportiva/coupé/cabrio/supercar). `null` se non applicabile (es. pick-up, furgone).
- `powertrains`: sottoinsieme di petrol, diesel, hybrid, plug_in_hybrid, electric, hydrogen, lpg, cng
  (tutte le alimentazioni vendute nella storia del modello). Usa `wikidata_facts.powertrains` come
  indizio, ma correggilo/completalo se sai che è incompleto.
- `estimates`: SOLO i campi che MANCANO in `wikidata_facts` e SOLO se ne sei sicuro (valori tipici
  della generazione più recente/nota; potenza = intervallo min-max in kW su tutte le versioni;
  `acceleration_s` = 0-100 km/h della versione più veloce; `price_eur_from` = listino da nuova in
  Europa in euro dell'epoca, solo per auto vendute in Europa dopo il 2000; `built_in` = paesi
  ISO 3166-1 alpha-2). Meglio ometterlo che tirare a indovinare. Mai ripetere un campo già in
  `wikidata_facts`. Numeri interi, tranne `acceleration_s` (un decimale).
- `generations`: in ordine cronologico, nomi come li chiamano gli appassionati ("Golf I",
  "Mk8", "Panda II"), `code` = codice di progetto se noto ("169", "W204", "8Y") altrimenti null.
  Se `wikidata_facts.generations` esiste, TIENI i suoi anni e migliora solo nomi/codici (puoi
  aggiungere generazioni mancanti). `[]` per modelli con una sola serie o se non sei sicuro.
- `description_it` / `description_en`: 2-3 frasi tue (max 500 caratteri), cosa è l'auto,
  quando e perché conta. Stessi fatti nelle due lingue, italiano naturale (non tradotto parola per
  parola). NON copiare né parafrasare da vicino Wikipedia. Niente superlativi pubblicitari, niente
  fatti di cui non sei sicuro, niente numeri che contraddicono `wikidata_facts`.
- `fun_fact_it` / `fun_fact_en`: UNA curiosità vera e verificabile (max 250 caratteri). Se non ne
  conosci una con certezza, `null` in entrambe. Meglio nessuna che inventata.
- `visual_cues_en`: in inglese, max 280 caratteri, SOLO aspetto visibile in una foto, per un modello
  di riconoscimento immagini: tipo di carrozzeria e porte, dimensioni (small/compact/large),
  proporzioni, tratti distintivi (fari, griglia, linea del tetto, montanti, cofano, luci posteriori),
  e "electric" se è solo elettrica. Descrivi l'aspetto più noto/recente; se le generazioni sono
  molto diverse, i tratti comuni. Niente marca/modello ripetuti, niente colori, niente prestazioni.
  Esempio: "compact electric SUV with a coupe-like sloping roof, frameless doors, slim LED light bar
  across the front, flush door handles and a panoramic glass roof".

Alla fine controlla che il file sia JSON valido (`python3 -c "import json;json.load(open('out_NN.json'))"`)
e che contenga tutti gli `id` dell'ingresso. Rispondi con una riga: quanti modelli, quanti skip.
